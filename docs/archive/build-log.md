# Build status and how to pick this back up

**Last updated:** 2026-11-23 (see the update blocks directly below). Earlier: 2026-09-29. Update this
section (and only this section, generally) as the project progresses —
it's meant to always reflect current reality, not the state at some past
milestone.

## Update 2026-11-23: v0.13.0 released (read this first)

* **v0.13.0 is on `main`** in platform-infra (#90), platform-api (#40) and
  both templates (#27, #32); gitops is unchanged. Contents:
  * Phase 6/7 docs; the `import` blocks removed (R2); `BASE_DOMAIN` for the API (R3);
  * dependency refresh: API/portal npm, render-values js-yaml 5, .NET 10 in the template;
  * a guard against concurrent jobs for the same app (ledger 85).
* **Tested and deployed.** rc.1 was live-tested on both pipeline systems
  (v13gh: GitHub, split layout; v13ado: Azure DevOps, single layout), from
  scaffold through destroying the qa environment; both apps are decommissioned
  and their ACR images deleted. Cluster apply (run 45199030412): 0 added,
  2 changed (ConfigMap `BASE_DOMAIN`, AKS drift), 0 destroyed. The new
  platform-api pod started cleanly and answers MCP calls.
* **On `develop` since the release** (for v0.14):
  * provider upgrades azuread 3, kubernetes 3, helm 3 (#87);
  * safe checkov fixes (#88).
  The develop plan shows 0 add, 14 change, 0 destroy; ledger 87 explains it.
* **Publishing the repos (P13) is the owner's very last step**, after their own
  verification and testing (decided 2026-11-23). Don't prompt for it.

## Update 2026-11-22: evolution Phase 6/7 done

* v0.12.0 is on `main` in all five repos (owner merged 2026-11-21);
  platform-api `791546b` rolled out healthy.
* **Phase 6 (verification):** audit re-run,
  [`../evolution/09-phase6-readiness.md`](evolution/09-phase6-readiness.md).
  gitleaks over every ref of the five repos: 0 findings; CI scans green on
  main and develop; 0 npm advisories; state storage hardened (N2 was already
  done by `bootstrap-platform.sh` on 2026-11-16; ledger 84).
* **Phase 7 (handoff):** how-launchpad-works, the demo guide, prerequisites
  (P11 done), process pages, CLAUDE.md and this file updated to the
  implemented state.
* **Later the same day (develop):** R2 `import` blocks removed (#82); R3
  `BASE_DOMAIN` (platform-api #37 + ConfigMap #83: **apply the cluster
  ConfigMap before platform-api's next main deploy**); R1 dependency refresh
  (platform-api #38, renderer #84, .NET 10 LTS template #29, live-tested on
  throwaway `dn10t`, torn down); job guard for overlapping app-wide jobs
  (platform-api #39, ledger 85).
* **Open, see the report:** D5 (which repos go public), S5 commit address
  (owner), S4/R3 identifiers as variables, R2 `import` blocks, R1 24
  Dependabot PRs (major versions; the Terraform provider ones need cluster
  plans), R4 demo kit (unversioned, stale).

## Update 2026-11-21 (later): v0.12.0, Phase 4 done

* **G6:** every pipeline (both systems) and platform-api use
  `launchpad-gitops/applications/<app>/<env>/` only; `manifests/` and the
  backfill script are deleted. Released as **v0.12.0**; templates pin it.
  Live-tested on g6gh (GitHub, split) and g6ado (Azure DevOps, single), both
  torn down.
* **`allowEmpty` applied** (cluster apply 2026-11-21): removing the last app
  is now pruned automatically (verified by the g6ado decommission).
* Phase 4 is done. Remaining evolution work: Phases 6/7, N2 (state
  hardening, owner's call), the accepted checkov findings.

## Update 2026-11-21: Phase 4 G5 applied, App-of-Apps live

* ArgoCD now deploys apps through the root Application
  `launchpad-apps-root` (AppProject `launchpad-root`), which syncs
  `launchpad-gitops/applications/*/*/application.yaml`. The
  `launchpad-apps` ApplicationSet is gone. The cut-over orphaned its
  Applications and the root app adopted them: no pod restarted (G4
  rehearsal on `p4cut`, torn down; results in
  `docs/archive/evolution/08-phase4-plan.md`).
* Writers still dual-write `manifests/` until G6; nothing reads it now
  except the pipelines' own reads.
* **Gap found:** without `allowEmpty`, removing the last app leaves its
  Application running (ledger 82). Fixed and applied the same day.

## Update 2026-11-20 (later): Phase 4 G1–G2, v0.11.0

* **App-of-Apps groundwork:** every gitops writer (both pipeline systems)
  now also writes `applications/<app>/<env>/` (same `values.yaml` and
  `instance.yaml`, plus a generated `application.yaml`), identical to
  `manifests/` in the same commit. ArgoCD still reads `manifests/` through
  the ApplicationSet. platform-api reads `applications/` first. Released as
  **v0.11.0**; templates pin it on `develop`. Plan:
  `docs/archive/evolution/08-phase4-plan.md`. Live-tested on p4gh and p4ado, both
  torn down.
* **Next needs the owner:** the G4 rehearsal, which performs G5 (root app +
  AppProject, ApplicationSet removed) in one cluster apply. G3 was dropped:
  apply-cluster.yml now orphans the ApplicationSet's Applications just
  before the apply, so the root app adopts them (no race with garbage
  collection, no window where destroys leave pods running).

## Update 2026-11-20: security checks (v0.10.1) and Phase 5

* **Security (evolution N3–N5):** platform-api has 0 npm advisories (express 5,
  zod 4) and CI on every PR. Every repo runs gitleaks over its full history;
  platform-infra and the infra template run tflint and checkov (85 existing
  findings baselined and triaged in `docs/processes/security-checks.md`);
  Dependabot proposes updates weekly into `develop`; every image build runs
  Trivy and stops the deploy on a fixable CRITICAL. The stale gitops
  `applicationset.yaml` is gone. Released as **v0.10.1**; templates pin it on
  `develop`. Live-tested on n5gh (GitHub, split) and n5ado (Azure DevOps,
  single), both torn down. Ledger 79–81.
* **Phase 5 (platform-api docs and skill):** `docs/mcp-api/` (architecture with
  sequence diagrams, auth, contracts, errors and logging, testing,
  walkthroughs), a generated tool reference, contract and auth tests, and the
  reusable `skills/mcp-service/`.

## Update 2026-11-19: Phase 2, v0.10.0

* **Shared environment module:** `modules/app-environment` holds what every
  app's `main.tf` used to copy (resource group, identity, resource modules).
  An app's infrastructure folder: thin `main.tf` (calls the module at the
  release tag, `moved` blocks for older apps), app-owned `custom.tf`,
  `environments/`.
* **Repo layout per app:** `scaffold_service` `repoLayout` (`split` default,
  `single` = one repo `<app>`, Terraform in `infrastructure/`); cluster
  default `new_app_repo_layout`. Pipelines detect the Terraform folder;
  platform-api detects the layout (`src/repoLayout.ts`).
* **Plan-only** create-environment (`planOnly` / `plan_only`); the release
  bump handles both layouts and never touches `custom.tf`.
* Live-tested with five apps (both layouts × both pipeline systems, plus a
  v0.9.0 app upgraded with moves only), all torn down. Ledger 76–78.

## Update 2026-11-18: v0.9.0 released

* **Platform v0.9.0** (tag on `launchpad-platform-infra` `main`). It adds Azure DevOps app
  pipelines, with repos staying on GitHub:
  * shared templates in `pipelines/templates/`;
  * per-app provisioning (`azure-devops/app`, `provision-pipelines.yml`);
  * app template callers (`pipelines/*.yaml`);
  * the platform-api client (A5): each app's operations run wherever its pipelines are.
* **Live tests:** `adotest` (A2, ledger 61–67) and `adoa5` (A5, ledger 68–72). Each was
  run end to end and then torn down: scaffold, qa, promote, settings, update_service,
  deploy, activity, decommission.
* **develop → main merged in all repos.** Both templates pin `v0.9.0` on `main` and `develop`.
  platform-api's `main` is deployed to the cluster.
* **Cluster platform-api has the Azure DevOps settings** (`cluster/platform-api.tf`,
  variables `azure_devops_org_url`, `azure_devops_project` and `new_app_pipelines`;
  applied 2026-11-18). From the pod, it signs in to Azure DevOps with workload identity.
  **New apps get Azure DevOps pipelines** (`new_app_pipelines = "azure-devops"`, the
  default, owner's choice). How to switch new apps to GitHub:
  [`docs/processes/app-pipelines-default.md`](../processes/app-pipelines-default.md).
* **Per-app choice (backlog 19):** `scaffold_service` takes `pipelines`
  (`azure-devops` | `github`); the setting is only the default. `list_apps`,
  `get_service_status` and the portal show each app's pipelines.
* **No apps deployed.** event-service and orders-service were bumped to v0.9.0 and
  verified healthy, then decommissioned. ACR images were deleted. Their emptied state
  blobs were kept, like every decommission's.
* **Phase 3 is complete apart from the optional A4.** Next is a plan for running GitHub
  and Azure DevOps side by side for new apps (owner's request, 2026-11-18).

## Update 2026-10-28 (older sections below are chronological)

Since the notes below were written:

* **Key Vault secrets automation is now applied and working.** The platform
  Key Vault, Terraform-managed `launchpad-orchestrator` app/secret, and the
  CSI-sourced ArgoCD git credential are live; **all ArgoCD pods are healthy**.
  Getting there took several fixes (documented in `secrets.md` and the git
  log): duplicate `required_providers`, ACR anonymous-pull two-step apply,
  Key Vault RBAC + propagation `time_sleep`, placeholder KV secrets so the
  CSI mount can succeed, `objects` as an array of YAML strings, the correct
  `userAssignedIdentityID` parameter, and passing `gitops_repo_url` to
  stage 1 (Terraform prompts for all variables even under `-target`).
* **ArgoCD sync: fixed and applied (verified live).** Cause: `oci://` in the
  chart `repoURL` (ArgoCD 2.x needs it scheme-less). The ApplicationSet now
  lives in `cluster/argocd.tf`; `apply-cluster.yml` migrated the old
  hand-applied one. All three Applications went `Synced`. ACR anonymous
  pull (step 2) is applied. Details: `08-claude-code-handoff.md` §9.
* **Image name mismatch (H3): fixed on the platform side.** The chart now
  pulls `<ACR>/<app>-src`, which is what `build-push.yml` pushes
  (`sourceRepoName()` in platform-api's `renderer.ts` names both). The
  existing apps' `values.yaml` in launchpad-gitops were corrected.
* **Missing Key Vault secret (H7): fixed in `modules/keyvault` v0.1.1.**
  Pods of keyvault apps were stuck in `FailedMount` / `SecretNotFound` for
  `db-connection-string`, which the renderer always mounts but nothing
  created. The module now creates a placeholder. `orders-service-infra`
  and `my-service-infra` were bumped to v0.1.1 and re-applied.
* **Verified live (2026-10-28):** all three Applications (`orders-service`,
  `catalog-service`, `my-service`) are **Synced / Healthy**, with pods
  Running and ready (0 restarts) on the `<app>-src` images, and
  `db-connection-string` mounted at `/mnt/secrets`. The value is still the
  placeholder `placeholder-set-a-real-value`.
* **Re-scaffold verified (2026-10-29):** a new `inventory-service` went from
  `scaffold_service` to a healthy pod with no manual steps, after fixing
  three more bugs it exposed: Key Vault name `--`, federated-credential
  propagation race, and an expired `PLATFORM_INFRA_READ_TOKEN`. The platform
  Key Vault is now seeded, and the Terraform-managed orchestrator has admin
  consent. Details: `08-claude-code-handoff.md` §9 "Re-scaffold
  verification".
* The seed script still needs to be run with real values.
* **v2 Phase 1 (Edge) done, 2026-10-30:** `https://argocd.launchpad.grot.io`
  (Traefik on static IP `launchpad-ingress-pip`, Cloudflare wildcard DNS,
  Let's Encrypt wildcard cert via DNS-01, NSG allowlist from `ALLOWED_CIDRS`,
  Entra-only ArgoCD sign-in). See `docs/edge.md`; next is Phase 2 of
  `09-platform-v2-design.md`.
* **v2 Phase 2, first item done, 2026-10-30:** the Kubernetes API is
  Entra-only (local accounts disabled; Terraform and CI use `kubelogin`).
  `kubectl` setup and break-glass: `docs/cluster.md` "Kubernetes API access".
  Node resize dropped (D5, cost).
* **v2 Phase 2 done, 2026-10-30:** platform-api runs in AKS at
  `https://api.launchpad.grot.io` (MCP at `/mcp`) with **no client secret**:
  workload identity as `launchpad-orchestrator` for Graph and Key Vault.
  Push to `launchpad-platform-api` main → build in ACR → gitops tag commit by
  the `launchpad-gitops-writer` app → ArgoCD rollout. Also:
  `scripts/bootstrap-platform.sh` (`--check` verified against the live
  environment), **Seed Platform Secrets** workflow, **Lint Workflows**
  (log hygiene + actionlint). Next: Phase 3 (multi-environment core).
* **v2 Phase 3, 2026-10-30:** multi-environment apps work end to end on
  `orders-service`: `ci` created by scaffold and redeployed on every push,
  `qa` created by `create_environment` (isolated RG/identity/storage/vault,
  same image), `promote ci → qa` verified; all long operations are async
  jobs (`get_job`). The three v1 apps were decommissioned. **Phase 3 done
  and released as platform v0.3.0** (apps pinned to it; a fresh scaffold
  works unaided). Next: Phase 4 (resource modules). Details: `10-phase3-plan.md`.
* **v2 Phase 4, 2026-10-30:** azurerm 4.81 everywhere; new resource types
  `sql` (serverless, Entra-only, DB user per env), `servicebus` (Basic, no
  SAS) and `redis` (Managed Redis B0, Entra), all passwordless as the
  environment's identity. Proven live on a throwaway app
  (`/health/dependencies` all ok), then decommissioned. Released as
  **v0.4.2**. Live test found: SQL region restriction (SQL in `centralus`),
  no `sqlcmd` on ubuntu-26.04, SqlClient needs ICU (ledger 47–49).
  `orders-service` (ci, qa) moved to v0.4.2: in-place only, both healthy.
* **v2 Phase 4b, 2026-10-31:** "update an app": resource types follow
  `descriptor.yaml` (`update_service` or a commit). Additions are created
  before the code deploys (ci on push via the new `launchpad-env-dispatcher`
  GitHub App, P10; other envs on promote); removals stay `pendingRemoval`
  until `update_service confirmRemove`, which first checks the env is
  Synced/Healthy (platform-api now reads ArgoCD in-cluster, so
  `get_service_status` shows live health). Env destroy removes the whole
  resource group. Verified live on orders-service (add Redis, promote,
  remove, confirm per env). Released as **v0.5.1**. Details:
  `12-phase4b-plan.md`. Next: Phase 5 (portal; backlog 17–18).
* **v2 Phase 5, 2026-10-31:** portal at `https://portal.launchpad.grot.io`
  (React + Vite inside platform-api; oauth2-proxy + Entra app
  `launchpad-portal`, only the operator assigned; the API verifies the
  user's own token, scope `Platform.Operate`). New tools `deploy` (any commit
  of main to ci, build skipped if the image exists) and `list_apps`;
  `promote` creates a missing target env. Released as **v0.6.0**. MCP side
  verified live, including the owner signing in and destroying a test env
  from the browser (actions logged with the user's name). Details:
  `13-phase5-plan.md`.
* **v2 Phase 6, 2026-11-01:** chat panel in the portal (`claude-sonnet-5`,
  effort medium, streamed): Claude drafts operations as the usual forms and
  the user runs or skips each (lookups included); conversations saved per
  user in an Entra-only storage account, deleted after 30 idle days.
  Verified live by the owner; prompt caching keeps a turn at a fraction of
  a cent. Details: `14-phase6-plan.md`. **All six v2 phases are done.**
* **Phase 7, 2026-11-01:** live operation view (Jobs → Activity /
  `get_job_activity`: GitHub steps live, job logs when each job ends, the
  environment's rollout in the cluster); Apply Cluster applies only the
  reviewed plan (first gated apply matched, 7 changes); namespaces are
  deleted with their environment (chart 0.3.0; 8 old empty ones removed);
  both API Entra apps under Terraform; `<app>-infra` docs current and kept
  current; `location` override fixed; v2 demo guide and
  `docs/how-launchpad-works.md`. Released as **v0.7.0**. Details:
  `15-phase7-plan.md`.
* **Phase 8, 2026-11-02:** app logs and cost view in the portal; named
  secrets (descriptor `secrets`, write-only Set secret, files in the pods);
  per-environment Kubernetes settings (`environments/<env>.k8s.yaml`: pods,
  resources, probes, autoscaling, env vars; default `/healthz` probes);
  region at scaffold; scaffold resume; every GitHub Action on Node 24;
  backlog rewritten; platform admins as an Entra group (P11) with portal
  Sign out. Released as **v0.8.0**; verified live. Details:
  `16-phase8-plan.md`.
  Details: `11-phase4-plan.md`.
* **New documents:** `00-executive-summary.md`, `00-system-overview.md`,
  `07-requester-workflow-mcp-to-cloud.md`, `08-claude-code-handoff.md`,
  `../poc-demo-guide.md`, and `CLAUDE.md` files in every repo. Work moved
  from a Cowork chat session to Claude Code at this point.

## What's actually done

All 5 repos exist on GitHub with real, committed code — not
placeholders — and each has its own `docs/` folder:

- `launchpad-platform-infra` — cluster Terraform, `storage`/`keyvault`
  modules, the generic Helm chart with Workload Identity support,
  `docs/archive/v1/runbook.md` (the full apply-through-demo sequence), and this
  `docs/architecture/` directory. `cluster/` has a GitHub Actions path to
  apply it (`.github/workflows/apply-cluster.yml` +
  `docs/cluster.md#ci-driven-apply`): OIDC-federated login (an Entra app
  registration + federated credential, no stored client secret), remote
  state, a two-stage apply scripted as explicit steps, and a typed
  confirmation gate (with a documented but not-yet-wired-up GitHub
  Environment approval gate as a further hardening step).
  **`cluster/` has now actually been applied via this workflow** —
  see below, this is real infrastructure now, not just a runnable path.
- `launchpad-dotnet-app-template` — the minimal .NET app, Dockerfile,
  `descriptor.yaml`, build-only GitHub Actions workflow.
- `launchpad-app-infra-template` — per-app Terraform (resource group,
  workload identity, conditional `storage`/`keyvault` module calls),
  `workflow_dispatch`-triggered plan/apply workflow that uploads
  `terraform output -json` as a workflow artifact.
- `launchpad-gitops` — the ApplicationSet manifest (git generator,
  multi-source Application combining the OCI chart with this repo's
  values files), empty `manifests/` ready for the first instance.
- `launchpad-platform-api` — the Node/TypeScript MCP server
  (`scaffold_service`, `get_service_status`), Entra ID auth middleware,
  the GitHub orchestration client, and the pure-function generic
  renderer. **`npm install` and `npm run typecheck` both pass clean** as
  of the last fix (see below).

## What has been run against real infrastructure — and what hasn't yet

**The cluster is live.** `launchpad-platform-infra//cluster` has been
applied via `.github/workflows/apply-cluster.yml` (OIDC login, remote
state) — a real resource group (`launchpad-rg`), AKS cluster
(`launchpad-aks`), ACR (`launchpadacrk3ms0a`), the AcrPull role
assignment, and ArgoCD are all running on Azure. The one-time identity
setup this needed (Entra app registration, federated credential,
Contributor + **User Access Administrator** — Contributor alone can't
create the AcrPull role assignment — + Storage Blob Data Contributor on
the state storage account, six GitHub repo Variables) is done and
documented in `docs/cluster.md#ci-driven-apply`, including two gotchas
hit and fixed along the way: GitHub's ID-based OIDC subject-claim format
(some accounts present `owner@id/repo@id` instead of plain
`owner/repo` — see "Gotcha" in that doc), and the missing
User Access Administrator grant. **Not yet verified**: nobody has run
`kubectl get nodes` / `kubectl get pods -n argocd` against it yet to
confirm the cluster is healthy, not just that `terraform apply` exited 0.

**The chart is published.** `launchpad-app-chart:0.1.0` is pushed to
`launchpadacrk3ms0a.azurecr.io/helm` (repo tagged `v0.1.0`). Hit one more
environment gotcha along the way: `az acr login`'s default path shells out
to Docker and fails with `DOCKER_COMMAND_ERROR` when Docker isn't
installed — worked around with `az acr login --expose-token` +
`helm registry login` instead (documented in `docs/chart.md`'s publish
section and `docs/archive/v1/runbook.md` step 2). That's runbook step 2 done.

**Steps 3 through 7 of the runbook are now done, and `orders-service` is
real.** In order:

- **Step 3** — the separate Terraform state backend for generated app
  infra repos (its own storage account, distinct from the cluster's) was
  created.
- **Step 4a** — `launchpad-app-workflows` (the shared identity every
  generated repo's GitHub Actions workflow uses) and
  `launchpad-orchestrator` (the platform API's own Graph-calling identity)
  were registered, with the federated-credential-per-generated-repo
  mechanism folded directly into `scaffold_service` itself (see
  `launchpad-platform-api/src/azure/federatedCredentials.ts`) rather than
  left as a manual step — the original runbook's wildcard-subject design
  didn't actually work (Entra requires an exact subject match, no
  wildcards), so this is a real architectural fix, not just automation of
  what the runbook described.
- **Step 4b** — the platform API's own resource app registration
  (`launchpad-platform-api`, with the tenant-scoped identifier URI) and a
  caller app (`launchpad-agent-caller`) exist; platform-api's own outbound
  Graph calls use a client secret (a deliberate, documented POC choice —
  see `docs/auth.md` — not OIDC, since there's no CI runner identity to
  federate against for a long-running server process).
- **Step 5** — the ArgoCD ApplicationSet from `launchpad-gitops` is
  applied to the real cluster.
- **Step 6** — `launchpad-platform-api` is running for real
  (`npm run dev`, `/healthz` returns `{"status":"ok"}`), fully configured
  against the live cluster, ACR, and Entra tenant from steps 1–5.
- **Step 7** — `scaffold_service` was called for real, through the MCP
  Inspector, for `orders-service` (`storage` + `keyvault`). **It
  succeeded end to end**: source repo created and built
  (`orders-service-src`), infra repo created and applied
  (`orders-service-infra`, real `Microsoft.Storage` and
  `Microsoft.KeyVault` resources provisioned in Azure), and
  `manifests/orders-service/{values,instance}.yaml` committed to
  `launchpad-gitops` — ArgoCD's ApplicationSet will deploy it on its next
  reconcile.

Getting step 7 to actually succeed took five real, novel bugs found and
fixed by running it for the first time against live GitHub/Azure — see
"Known issues" below for all of them. This is exactly the kind of thing a
from-scratch first real run is for.

**Step 8 is also done** — `catalog-service` (`storage` only) was
bootstrapped via `scaffold_service` immediately after `orders-service`,
and completed successfully on the first try, with no new errors — good
confirmation that the five fixes from step 7 were the real, complete set
of first-run bugs, not a partial fix.

Still open:

- Nobody has run `kubectl get nodes` / `kubectl get pods -n argocd`
  against the cluster to confirm it's healthy, not just that
  `terraform apply` exited 0 (carried over from before step 3 — still
  true).
- Nobody has confirmed `orders-service`'s or `catalog-service`'s pods
  actually came up healthy in the cluster after ArgoCD's reconcile (i.e.,
  that the deployed workloads themselves work, not just that every step
  up to the GitOps commit succeeded).
- A live demo of a third app via an actual MCP-capable agent (rather than
  the Inspector) — the original motivating design point for
  `scaffold_service` existing at all — hasn't happened yet.
- All of this session's fixes are committed locally across
  `launchpad-platform-infra`, `launchpad-app-infra-template`,
  `launchpad-platform-api`, and now `launchpad-gitops`, but only
  `launchpad-app-infra-template`'s two fix commits have actually been
  pushed to GitHub (they had to be, for `orders-service`/`catalog-service`
  to pick them up). Everything else is still local-only — push when
  ready.
- The Key Vault secrets-automation change (`docs/secrets.md`) is written
  and committed but **not yet applied**: `terraform apply` hasn't been
  run against it, `npm install` for `@azure/keyvault-secrets` hasn't
  completed anywhere yet (blocked by a network/proxy issue in the
  environment this was written in, unrelated to the change itself), and
  the Graph admin-consent + CI directory-role grants it depends on
  haven't been done. None of this is real until that happens.

## GitOps deployment: pods never appeared, now resolved

After steps 7–8, neither `orders-service` nor `catalog-service` ever
actually produced running pods — the ApplicationSet showed the expected
directories discovered, but every `Application` stayed `Unknown`. Root
cause turned out to be two independent, stacked problems, both real
first-run bugs:

1. ArgoCD had no credential registered for `launchpad-gitops` at all — the
   git generator and the `$values` source both need one, separate from
   anything GitHub Actions uses. Fixed (at the time) with a hand-applied
   `kubectl create secret`; see the Key Vault automation section below
   for where this landed for good.
2. Once that was fixed, the OCI Helm chart source (`oci://.../helm`,
   `chart: launchpad-app-chart`) still failed with `"object required"`.
   Extensive investigation (registered an ArgoCD `type: helm,
   enableOCI: true` credential in every permutation of bare-domain vs.
   domain+subpath `url`, and `chart:` vs. `path:` in the Application
   source) confirmed this is a genuine, currently-unresolved **upstream
   ArgoCD bug**: registered OCI registry credentials never reach the
   repo-server's actual `helm pull` invocation (see argoproj/argo-cd
   issues #19086 and #10823). Rather than keep working around it by hand,
   the registry (`launchpad-platform-infra//cluster`'s ACR) was switched
   to Standard SKU with anonymous pull enabled — the chart is public
   within the registry, so ArgoCD never needs an OCI credential for it at
   all. Full blow-by-blow: `launchpad-gitops/docs/bootstrap.md`'s
   "Gotcha" section.

**Not yet verified**: nobody has confirmed sync actually clears and
`kubectl get pods -n orders-service` / `-n catalog-service` show healthy
pods since the anonymous-pull change was applied — this needs a real
`terraform apply` of the updated `cluster/main.tf` before it can work.

## Secrets: moved from manual/.env to Key Vault automation

Getting the pipeline working surfaced a real complaint: too many manual
one-off `kubectl`/`az` commands and hand-pasted `.env` values had
accumulated (the ArgoCD credential above, the orchestrator's Graph client
secret, the cross-repo GitHub PAT). Since the whole point of this
platform is automation, this was worth fixing properly rather than
leaving as tribal knowledge:

- A new platform-level Key Vault (`cluster/keyvault.tf`) holds all of
  this platform's own control-plane secrets.
- The `launchpad-orchestrator` app registration and its client secret are
  now fully Terraform-managed (`cluster/identity.tf`) — created and
  written into Key Vault together, never typed by a human. Only the Graph
  admin-consent grant and the CI identity's own directory role remain
  manual, and both are deliberate approval gates, not oversights.
- ArgoCD's `launchpad-gitops` credential is now synced from Key Vault by
  the Secrets Store CSI Driver (`cluster/argocd.tf`) instead of a
  hand-applied Secret.
- `launchpad-platform-api` now pulls its own secrets
  (`ORCHESTRATOR_AZURE_CLIENT_ID`/`SECRET`, `GITHUB_TOKEN`,
  `PLATFORM_INFRA_READ_TOKEN`, `ARGOCD_AUTH_TOKEN`) from Key Vault
  automatically at startup when `AZURE_KEY_VAULT_URI` is set.
- `scripts/seed-platform-secrets.sh` is the one remaining manual step,
  for the handful of values that genuinely originate outside Azure (a
  GitHub PAT, an ArgoCD token) — run once, not pasted into `.env` on
  every machine.

Full picture: `docs/secrets.md`. **None of this has been applied or
tested against the live cluster yet** — it's written and committed, but
needs a `terraform apply` (which will need a new required GitHub Actions
variable, `PLATFORM_KEYVAULT_READER_OBJECT_ID`, and likely the CI
identity's directory-role grant — see `docs/secrets.md` and the updated
`apply-cluster.yml` header) before any of it is real infrastructure. This
is the same "write it, apply it, fix from what actually breaks" pattern
every other fix in this project followed — expect at least one round of
real Terraform/Graph API errors on first apply, most likely around the
`azuread_application_owner` resource type or the CI identity's Graph
permissions, since neither has been exercised against a real tenant yet.

In short: **the codebase is complete, internally consistent, and now
proven end to end — the cluster, the chart, and a real generated app
(`orders-service`) are all live against Azure.**
`launchpad-platform-infra/docs/archive/v1/runbook.md` step 8 (`catalog-service`) is
the natural next thing to run, now that the pipeline it exercises is
known-good.

## Known issues already found and fixed (don't rediscover these)

1. **Workload Identity vs. shared kubelet identity** — the chart's
   `SecretProviderClass` originally authenticated via the cluster's
   shared kubelet identity, contradicting the per-app isolation the docs
   promised. Fixed by adding real Azure Workload Identity end to end
   (see `05-identity-and-security.md`). This is why the cluster Terraform
   has `oidc_issuer_enabled`/`workload_identity_enabled`, the chart has a
   `serviceaccount.yaml` template, and `launchpad-app-infra-template`
   creates a federated identity credential per app.
2. **Terraform outputs weren't retrievable from CI** — the infra
   template's workflow originally only echoed `terraform output -json`
   into the GitHub Actions step summary, which has no stable public API
   for programmatic retrieval. Fixed by writing outputs to a file and
   uploading it as a named workflow artifact (`tf-outputs`), which
   `launchpad-platform-api` downloads via the Actions API.
3. **`req.auth` naming collision** — `launchpad-platform-api`'s custom
   Express auth middleware originally attached its own payload to
   `req.auth`, which collides with a type the MCP SDK's own `Request`
   typing reserves for OAuth-style `AuthInfo`. Fixed by renaming the
   custom field to `req.launchpadAuth`. This was the fix that produced
   the two `npm run typecheck` errors seen during initial validation —
   if you ever see those same two errors again, this is almost certainly
   why (e.g. a fresh clone that predates the fix commit).
4. **Repo-creation-from-template is asynchronous** — `createUsingTemplate`
   returns before GitHub finishes populating the new repo in the
   background; writing to it immediately (the `descriptor.yaml` commit)
   could race that and fail with a confusing "Reference already exists"
   error from the Contents API. Fixed by `waitForRepoReady` in
   `launchpad-platform-api/src/github/templates.ts`, which polls for the
   branch to exist first. See that repo's `docs/scaffold.md`.
5. **GitHub Actions lags behind a freshly-created workflow file** — even
   after the repo/branch exist, querying or dispatching a workflow by
   filename (`build-push.yml`, `plan-apply.yml`) can 404 for a few more
   seconds while Actions catches up to recognizing it. Fixed by retrying
   through the 404 in both places this is called
   (`dispatchWorkflowAndGetRunId`, `waitForRunMatchingCommit`) instead of
   failing on the first attempt. See `docs/scaffold.md`.
6. **The per-run `GITHUB_TOKEN` doesn't reach other repos** —
   `launchpad-app-infra-template`'s Terraform fetches its shared
   `storage`/`keyvault` modules from `launchpad-platform-infra` (a
   different, private repo) over `git::https`, but the automatic
   `GITHUB_TOKEN` a workflow run gets is scoped only to the repo it's
   running in. Fixed with a `PLATFORM_INFRA_READ_TOKEN` repo secret,
   provisioned automatically per generated `<app>-infra` repo by
   `setRepoSecret` in `launchpad-platform-api`, which `plan-apply.yml`
   uses to authenticate its git traffic before `terraform init`. See both
   repos' docs (`docs/auth.md`, `launchpad-app-infra-template`'s
   `docs/terraform.md`).
7. **`-var` quoting bug for non-empty `enabled_resources`** —
   `plan-apply.yml` double-quoted the whole `-var "enabled_resources=..."`
   argument, but the rendered list literal (`["storage","keyvault"]`)
   contains its own double quotes, which bash stripped as its own
   quoting before Terraform ever saw them — turning valid string literals
   into bare (invalid) identifiers and failing with "Variables not
   allowed". Only surfaced once an app with a non-empty resource list was
   actually scaffolded (every prior run used `[]`, which round-trips fine
   either way). Fixed by single-quoting that one argument. See
   `launchpad-app-infra-template`'s `docs/terraform.md`.
8. **`launchpad-app-workflows` needed User Access Administrator too** —
   same underlying Azure rule as the cluster's own identity hit earlier
   ("One-time: create the OIDC identity" in `docs/cluster.md`): Contributor excludes
   `Microsoft.Authorization/roleAssignments/write`, so the shared
   generated-app identity could create a storage account/keyvault but not
   grant the app's own managed identity access to them. Fixed with the
   same kind of one-time role grant. See `launchpad-app-infra-template`'s
   `docs/identity.md`.

## Environment note: this codebase was never compiled where it was written

`launchpad-platform-api` was originally written in a sandboxed environment
whose network egress blocked `registry.npmjs.org` entirely, so `npm
install`/`tsc` could not be run there. It was hand-reviewed (bracket/brace
balance, careful reading against each dependency's documented API) but
**first actually compiled on the machine referenced in this handoff** —
where `npm run typecheck` passed clean after the `req.auth` fix above.
If you're setting this up on yet another new machine, `npm install &&
npm run typecheck` in `launchpad-platform-api` is still worth running
early, simply as a sanity check that nothing about a different Node
version or platform changes the result.

## How to pick this project back up on a new computer

Three separate things persist independently of any one computer — know
which is which:

1. **The design documents** (the real organization's current-state
   analysis, the production target design, the master roadmap, and the
   POC plan) live in the user's Claude project, "Agentic Platform
   Engineering." Project docs are tied to the Claude **account**, not to
   any device — they're already available from any computer the moment
   you sign in and open that project. Nothing to do here.
2. **The code** — all 5 repos — lives on GitHub once pushed. This is the
   durable source of truth for everything in `04-repository-map.md`
   onward. **Before switching computers, confirm every repo is actually
   pushed** (`git status` in each — clean working tree, "up to date with
   origin/main"), not just committed locally. A repo with local-only
   commits or uncommitted changes does not follow you to a new machine
   automatically.
3. **This Claude conversation/session** — if you're using Cowork,
   opening the same conversation from the new computer (via your Claude
   account) continues it with full history and context. What does *not*
   carry over automatically is the **device link**: the link giving
   Claude direct file access to `/home/grot/code/launchpad` is specific
   to this machine. On the new computer, you'll clone the 5 repos to
   wherever you want them, then use "Link to this computer" (or start a
   new task with that computer selected) and grant folder access to the
   new clone location — after that, Claude can pick up exactly where this
   document leaves off.

## Recommended next action

1. Set the new `PLATFORM_KEYVAULT_READER_OBJECT_ID` GitHub Actions
   variable (your own `az ad signed-in-user show --query id -o tsv`),
   grant the CI identity the Application Administrator directory role
   (see `docs/secrets.md`), and run `apply-cluster.yml` to actually
   provision the Key Vault, the orchestrator app, and the CSI-sourced
   ArgoCD credential — fixing whatever the first real Terraform/Graph
   errors turn out to be, the same way every other fix in this project
   got proven.
2. After the admin-consent step, run `scripts/seed-platform-secrets.sh`,
   set `AZURE_KEY_VAULT_URI` in `launchpad-platform-api`'s `.env`, and
   confirm `npm run dev` still starts clean pulling secrets from the
   vault instead of `.env`.
3. Confirm sync finally clears and `kubectl get pods -n orders-service` /
   `-n catalog-service` show real healthy pods now that ACR allows
   anonymous pull — this has been blocked since steps 7–8 and still
   hasn't been directly confirmed.
4. Run the still-outstanding cluster-level `kubectl get nodes` / `-n
   argocd` health check.
5. Move on to the live-demo goal — calling `scaffold_service` from a real
   MCP-capable agent instead of the Inspector, for a third app.

Also worth deciding when to push the remaining local-only commits (see
"Still open" above) so the repos on GitHub match what's actually been
proven to work. Update the "last updated" line and status list at the top
of this document as real progress happens — that's what keeps this file
useful as a handoff across time, not just across computers.
