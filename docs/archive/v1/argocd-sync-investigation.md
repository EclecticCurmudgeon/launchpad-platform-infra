# The October 2026 ArgoCD sync investigation

> History, moved from the handoff doc (§9) on 2026-11-23. Resolved 2026-10-28;
> the ApplicationSet it describes was replaced by App-of-Apps in v0.12.0.


**Symptom (user's words: "still fucked"):** after `scaffold_service`, the
ApplicationSet produces Applications for `orders-service`/`catalog-service`
but they never become Synced/Healthy and no pods exist in those namespaces.
User explicitly tabled it; they will want it solved once docs/handoff are
done.

**Already fixed on the way (don't redo):** ArgoCD git credential (now
CSI-from-KV); OCI Helm credential bug (workaround: anonymous ACR pull);
CSI SPC shape/param bugs; missing placeholder KV secrets; Terraform
provider/variable bugs.

### Diagnosis (2026-10-28, from a live run of the sequence below)

**Root cause (verified):** the chart source's `repoURL` was
`oci://<acr>/helm`. ArgoCD is **v2.12.6**, which only uses OCI mode when
the repo has `enableOCI` or the repoURL has **no scheme**
(`reposerver/repository/repository.go`:
`repo.EnableOCI || helm.IsHelmOciRepo(repo.Repo)`). So repo-server ran
`helm pull --repo oci://… launchpad-app-chart` (classic mode) and Helm
failed with "not a valid chart repository … object required". The
hand-made `launchpad-acr-helm` secret (url = bare domain) never matched,
because `repository` secrets match exactly; only `repo-creds` match by
prefix. The earlier "upstream ArgoCD credentials bug" conclusion was a
misdiagnosis.

Hypothesis results: **H1 confirmed** (anon pull off; anonymous pull → 401).
**H2 ruled out** (git generator works, `GetGitDirectories OK`). **H3
confirmed** (ACR has only `*-src` image repos). H4/H5 untestable until the
pull works. H6 fine. Also found: a third app `my-service`, and the stale
`launchpad-acr-helm` secret that `launchpad-gitops/docs/bootstrap.md` said
was removed.

**Fix (local, uncommitted at time of writing):**
`cluster/argocd.tf` now owns the ApplicationSet (`extraObjects` on the ArgoCD
Helm release, scheme-less `repoURL: <acr>/helm` + `chart:`, new var
`app_chart_version`); `cluster/main.tf` sets `anonymous_pull_enabled = true`;
`apply-cluster.yml` deletes the old hand-applied `launchpad-apps` once
(only if not labelled `managed-by=Helm`) before stage 2. `launchpad-gitops`'s
`applicationset.yaml` became a reference copy (removed 2026-11-20) and `docs/bootstrap.md`
documents the real cause. H3 still needs its own fix (§10 P0.3).

**Result (verified live after the apply, same day):** the migration step
deleted the old object, Helm recreated it, repo-server switched to
`helm pull oci://…/helm/launchpad-app-chart` (succeeds), and all three
Applications went **Synced**. Pods then exposed two app-level bugs:

* **H3 confirmed:** `catalog-service` `ImagePullBackOff` on
  `<acr>/catalog-service:<sha>`. Every tag the values ask for exists under
  `<app>-src`. **Fix:** the platform side now pulls `<app>-src`. A new
  `sourceRepoName()` in `launchpad-platform-api/src/gitops/renderer.ts` names
  both the source repo and the image, with a unit test
  (`renderer.test.ts`). The three `launchpad-gitops/manifests/*/values.yaml`
  were corrected. The template contract (`build-push.yml`) is unchanged.
* **H7 (new):** `orders-service`/`my-service` stuck `ContainerCreating`,
  `FailedMount` → `SecretNotFound` for `db-connection-string`. The vault
  answered 404, not 403, so workload identity + RBAC work. The renderer
  always mounts that one secret (MVP), but nothing created it. **Fix:**
  `modules/keyvault` (tag **v0.1.1**) creates a placeholder with
  `ignore_changes = [value]`, after granting the deploying identity
  (`launchpad-app-workflows`) Key Vault Secrets Officer on that vault plus
  a 30 s `time_sleep`. `launchpad-app-infra-template` pins v0.1.1 and
  declares the `time` provider. Existing `orders-service-infra` and
  `my-service-infra` need the same bump and a `plan-apply` re-run
  (`apply=true`, same inputs as their last run).

**Final state (verified live, 2026-10-28):** both infra repos bumped to
v0.1.1 and re-applied (`3 added, 0 changed, 0 destroyed` each). All three
Applications are **Synced / Healthy**, with pods Running/ready on
`<app>-src` images, and `db-connection-string` mounted in the keyvault apps.
**§9 is closed.** Still to do: scaffold a new service to prove the fixed
scaffold path end to end, and remove the unused hand-made
`launchpad-acr-helm` secret.

### Re-scaffold verification (2026-10-29)

A brand-new `inventory-service` (storage + keyvault) was scaffolded through
MCP to prove the fixed path. It took four attempts. Each failure was a new,
real bug, fixed before the next attempt; leftovers were torn down each time
(repos, RG, federated credentials, state blob):

1. **Key Vault name `inventory--kv-…` → `VaultNameNotValid`.** The template
   built `${substr(app_name, 0, 10)}-kv`, and a hyphen at position 10 gives
   `--`. Fixed with `trimsuffix(…, "-")` in
   `launchpad-app-infra-template/main.tf` (existing apps' names unchanged).
2. **First build's Azure login failed `AADSTS700213`** although the
   credential's subject matched exactly: created 15 s before the login, not
   yet propagated. Fixed: `ensureFederatedCredentialForRepo` waits 60 s
   after creating/updating a credential
   (`launchpad-platform-api/src/azure/federatedCredentials.ts`).
3. **Module download failed: "Invalid username or token".** The
   `PLATFORM_INFRA_READ_TOKEN` fine-grained PAT expired mid-session (it
   worked at 00:17 UTC, 401 at 00:31). Regenerated; updated in `.env`, the
   platform Key Vault, and the Actions secret of every existing
   `<app>-infra` repo (each holds its own copy).
4. **Success** in ~8 min: `inventory-service` Synced/Healthy, pod Running on
   `inventory-service-src:<sha>`, vault `inventory-kv-<suffix>`,
   `db-connection-string` mounted.

Also found and fixed during this work:

* **ArgoCD's live gitops credential was the old hand-made Secret**
  (`launchpad-gitops-repo`, created 2026-09-29, has a `type` key and no CSI
  owner reference). The vault still held placeholders, so a CSI resync
  after that Secret was deleted would have broken git access. The vault is
  now seeded with the same working values.
* **The vault was never seeded** (`github-token`, `platform-infra-read-token`
  missing). Now seeded from the working `.env` values, via a temporary
  Key Vault Secrets Officer grant that was removed afterwards.
* **Two Entra apps both named `launchpad-orchestrator`.** The hand-made one
  (`3b6cbf1a…`, in `.env`) had admin consent; the Terraform-managed one
  (`1fc6dd62…`, in the vault) did not. Consent is now granted for the
  Terraform one too. Both own `launchpad-app-workflows`. The hand-made one
  should be deleted once platform-api runs in Key Vault mode.
* `npm install` done; `package-lock.json` now includes
  `@azure/keyvault-secrets`.
* Afterwards: platform-api switched to **Key Vault mode** (`AZURE_KEY_VAULT_URI`
  set, secret fields blank) and starts cleanly; the old orchestrator app and the
  stale `launchpad-acr-helm` secret were deleted. Gotcha: `.env` had **no**
  `AZURE_KEY_VAULT_URI=` line at all, so a `sed` replace silently did nothing;
  append the line if it's missing.

### Hypotheses (original list, kept for reference)

* **H1 — ACR anonymous pull not enabled.** `cluster/main.tf` still has
  `anonymous_pull_enabled = false` (step 1 of 2). Fix: set `true`, commit,
  push, run *Apply Cluster Infrastructure*. Verify:
  `az acr show -n $ACR_NAME --query "{sku:sku.name,anon:anonymousPullEnabled}"`.
* **H2 — ArgoCD git credential still the placeholder.** The seed script
  needs real values for `argocd-gitops-repo-username/password`. Verify:
  `kubectl describe applicationset launchpad-apps -n argocd` → `Status.Conditions`
  contains `authentication required`? Or
  `kubectl logs -n argocd deploy/argocd-repo-server | tail`.
* **H3 — Image name mismatch (certain, but a later failure).** Workflow
  `IMAGE_NAME = github.event.repository.name` → `orders-service-src`;
  `buildChartValues` uses `<ACR>/<app>` → `orders-service`. Pods will
  `ImagePullBackOff`. Verify: `az acr repository list -n $ACR_NAME -o tsv`.
  Fix proposal: make `build-push.yml` strip the `-src` suffix (or use an
  `APP_NAME` repo variable set by `setRepoVariable`), then re-scaffold. Needs
  user approval since it changes the template contract and invalidates
  existing generated repos.
* **H4 — Chart version/location.** ApplicationSet `targetRevision` must
  equal a pushed chart tag; `repoURL` shape `oci://<login-server>/helm` with
  `chart: launchpad-app-chart` (not `path:`). Verify:
  `helm pull oci://$ACR_LOGIN_SERVER/helm/launchpad-app-chart --version 0.1.0`
  works **after** `helm registry logout`.
* **H5 — Chart template errors with the rendered values** (e.g. missing
  ServiceAccount annotation values, SPC `objects`). Verify:
  `helm template x oci://… -f <values.yaml from gitops>` locally.
* **H6 — ApplicationSet/`goTemplate` issues** (`missingkey=error`): verify
  `kubectl get applicationset launchpad-apps -n argocd -o yaml` events.

### Diagnostic sequence (fish-safe)

```fish
kubectl get applicationset,applications -n argocd
kubectl describe applicationset launchpad-apps -n argocd | tail -40
kubectl describe application orders-service -n argocd | tail -60
kubectl logs -n argocd deploy/argocd-repo-server --tail=100
kubectl logs -n argocd deploy/argocd-applicationset-controller --tail=100
kubectl get secret launchpad-gitops-repo -n argocd -o jsonpath='{.data.url}' | base64 -d; echo
kubectl get pods -n orders-service
kubectl get events -n orders-service --sort-by=.lastTimestamp | tail -20
```

Interpretation: `authentication required` / `repository not found` → H2.
`failed to pull chart` / `unauthorized` / `not found` → H1/H4. Application
`Synced` but pod `ImagePullBackOff` / `ErrImagePull` → H3. Pod
`ContainerCreating` with a CSI mount error → app identity / Key Vault RBAC
(see `launchpad-app-infra-template/docs/identity.md` debugging checklist).

---

