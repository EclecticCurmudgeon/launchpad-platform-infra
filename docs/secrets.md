# Platform secrets: how they get created, stored, and consumed

This is the map of every secret the platform itself needs (not a
generated app's own secrets — those are per-app, see
`launchpad-app-infra-template/docs/identity.md`), what creates its value,
where it lives at rest, and how the thing that needs it gets it. The goal
this follows: a human should type a secret value in at most once, ever,
for values that genuinely can't be machine-generated — everything else is
Terraform-managed end to end.

## The platform Key Vault

`cluster/keyvault.tf` provisions one Key Vault in the same resource group
as AKS/ACR (`launchpad-platform-kv...`), reusing `modules/keyvault` (the
same module `launchpad-app-infra-template` uses per generated app — this
is just a platform-level instance of it, not a new pattern).

Three identities touch it:

- **A human operator's own Entra object id** (`platform_keyvault_reader_object_id`),
  for running `launchpad-platform-api` locally via `az login` +
  `DefaultAzureCredential`. Get yours with:
  ```bash
  az ad signed-in-user show --query id -o tsv
  ```
  There's no safe default for this variable — it's required. Once
  platform-api is containerized and deployed into this cluster, swap this
  for its pod's own workload identity instead.
- **The AKS cluster's kubelet identity**, granted read access in
  `keyvault.tf` so ArgoCD's repo-server can pull its own git credential
  via the Secrets Store CSI Driver (see `argocd.tf` and below). This
  deliberately does NOT reuse the per-app workload-identity pattern —
  ArgoCD is shared cluster infrastructure, not a tenant app, so the
  per-app isolation `docs/architecture/05-identity-and-security.md`
  insists on doesn't apply to it.
- **The identity actually running this Terraform** (`launchpad-cluster-apply`,
  logged in via OIDC -- see `docs/cluster.md`), granted "Key Vault Secrets
  Officer" (write, not just read) in `keyvault.tf`. This is what lets
  `identity.tf` create the orchestrator's secrets and the ArgoCD
  bootstrap-placeholder secrets below in the first place. A `time_sleep`
  right after that role assignment gives Azure RBAC a few seconds to
  actually propagate before anything tries to use it -- both of these
  were missing on the very first real apply, and both failed loudly and
  specifically (a 403 naming the exact missing action) rather than
  quietly.

## What's fully automated now

| Secret | Created by | Stored at | Consumed by |
|---|---|---|---|
| `orchestrator-azure-client-id` / `-client-secret` | `identity.tf` (`azuread_application` + `azuread_application_password`) | Platform Key Vault | `launchpad-platform-api` at startup (`hydrateSecretsFromKeyVault`) |
| ArgoCD's `launchpad-gitops` git credential (`launchpad-gitops-repo` Secret, `argocd.argoproj.io/secret-type: repository`) | Secrets Store CSI Driver, syncing three Key Vault secrets (`argocd-gitops-repo-url`/`-username`/`-password`) via `secretObjects` in `argocd.tf` | Platform Key Vault → materialized into the `argocd` namespace | `argocd-repo-server` |
| ACR pull access | `azurerm_role_assignment.aks_acr_pull` (main.tf) + anonymous pull for the Helm chart registry | N/A — no credential exists at all | kubelet / ArgoCD |
| `agent-caller-client-id` / `-client-secret` | `identity.tf` (`azuread_application_password` on the existing, hand-made `launchpad-agent-caller` app, looked up by name) | Platform Key Vault | `scripts/get-caller-token.sh` → bearer token for an MCP client |
| `argocd-oidc-client-secret` | `identity.tf` (`azuread_application.argocd` + rotating password) | Platform Key Vault (inventory) and the `argocd-oidc` Secret in `argocd` | ArgoCD Entra sign-in (`oidc.config` → `$argocd-oidc:clientSecret`) |
| `gitops-writer-app-id` / `-private-key` | **you, once**: GitHub App `launchpad-gitops-writer` (Contents: Read & write on `launchpad-gitops` only) | Platform Key Vault (seed), and `GITOPS_WRITER_*` variable/secret on repos whose CI deploys | `launchpad-platform-api`'s `build-deploy.yml` (commits image tags); Phase 3 CD |
| `cloudflare-api-token` | **you, once**, in the Cloudflare dashboard → GitHub secret `CLOUDFLARE_API_TOKEN` | Platform Key Vault (inventory, written by `edge.tf`) and the `cloudflare-api-token` Secret in `cert-manager` | Terraform's Cloudflare provider (DNS record); cert-manager (DNS-01) |

No human ever generates or copies the orchestrator's client secret — Terraform
creates the app registration and the secret together and writes the secret
directly into Key Vault. Rotation is automatic every 180 days
(`time_rotating.orchestrator_secret`). The caller's secret works the same way
(`time_rotating.agent_caller_secret`): mint a token with
`set -x TOKEN (./scripts/get-caller-token.sh)` (fish) or
`export TOKEN="$(./scripts/get-caller-token.sh)"` (bash).

## Bootstrapping ArgoCD's credential before it can be seeded

There's a real chicken-and-egg here: ArgoCD's repo-server mounts its git
credential via a CSI volume pointed at three Key Vault secrets
(`argocd-gitops-repo-url`/`-username`/`-password`), but on a from-scratch
apply, nobody can have run `scripts/seed-platform-secrets.sh` yet -- the
vault it seeds doesn't exist until this same apply creates it. A CSI
volume that references a secret which doesn't exist fails to mount at
all, which stops the pod from starting, which is why the very first
`helm_release.argocd` apply times out ("context deadline exceeded")
waiting on a repo-server that can never come up.

`identity.tf` breaks this by creating those three secrets itself with
placeholder values -- the URL is real (`var.gitops_repo_url`, not
secret), username/password are deliberately non-functional strings.
That's enough for the CSI mount, and therefore the pod, and therefore the
Helm release, to succeed. `lifecycle { ignore_changes = [value] }` on all
three is what makes this safe: without it, the next `terraform apply`
would see the seed script's real values as drift from the placeholder
and overwrite them right back -- the ACR `admin_enabled`
drift-correction earlier in this project was exactly this mechanism used
on purpose; here it would be actively harmful, so it's turned off for
just these three.

## What still needs one human action, and why

A few values genuinely originate outside Azure, or are a deliberate
security gate — these can't be Terraform-generated, but they only need to
be typed in **once**, into the vault, rather than copy-pasted into a
`.env` file on every machine that ever runs the platform:

1. **Graph API admin consent for the orchestrator app.** `identity.tf`
   *declares* that the orchestrator app wants
   `Application.ReadWrite.OwnedBy`, but declaring a permission never
   grants it — someone with Entra permission-grant rights has to run this
   once, after the first apply:
   ```bash
   az ad app permission admin-consent --id "$(terraform output -raw orchestrator_client_id)"
   ```
   This is deliberately left manual: a directory-wide Graph permission
   grant is a real approval gate, not something we want a CI identity able
   to self-approve.

2. **`launchpad-cluster-apply`'s own directory role.** This is the app
   registration `apply-cluster.yml` logs into Azure as (see
   `docs/cluster.md#one-time-create-the-oidc-identity`) — NOT
   `launchpad-app-workflows` (that one's for generated app repos' own CI,
   unrelated to this). `identity.tf`'s `azuread_*` resources are Microsoft
   Graph operations; the Azure RBAC roles this identity already has
   (Contributor, User Access Administrator) don't cover Graph at all — it
   separately needs an Entra **directory role** (Application
   Administrator or Cloud Application Administrator), granted once. Run
   this on the machine/account you used to set up the OIDC identity in
   the first place (it needs Privileged Role Administrator or Global
   Administrator rights itself, in `launchpad-platform-infra`'s tenant —
   this isn't a repo-scoped action):
   ```bash
   CI_APP_ID=$(az ad app list --display-name "launchpad-cluster-apply" --query "[0].appId" -o tsv)
   CI_SP_ID=$(az ad sp show --id "$CI_APP_ID" --query id -o tsv)

   ROLE_TEMPLATE_ID="9b895d92-2cd3-44c7-9d02-a6ac2d5ea5c3"  # Application Administrator

   # Built-in directory roles must be "activated" in a tenant before you
   # can assign members to them — this looks up whether that's already
   # happened, and activates it if not (a no-op if it's already active).
   ROLE_ID=$(az rest --method GET \
     --uri "https://graph.microsoft.com/v1.0/directoryRoles?\$filter=roleTemplateId eq '$ROLE_TEMPLATE_ID'" \
     --query "value[0].id" -o tsv)

   if [ -z "$ROLE_ID" ]; then
     ROLE_ID=$(az rest --method POST \
       --uri "https://graph.microsoft.com/v1.0/directoryRoles" \
       --body "{\"roleTemplateId\": \"$ROLE_TEMPLATE_ID\"}" \
       --query id -o tsv)
   fi

   az rest --method POST \
     --uri "https://graph.microsoft.com/v1.0/directoryRoles/$ROLE_ID/members/\$ref" \
     --body "{\"@odata.id\": \"https://graph.microsoft.com/v1.0/servicePrincipals/$CI_SP_ID\"}"
   ```
   Expect an "Insufficient privileges to complete the operation" error
   from the azuread provider on first apply if this grant is missing.

3. **Values that originate on GitHub or ArgoCD, not Azure**: the
   `launchpad-module-reader` GitHub App's id and private key
   (`module-reader-app-id` / `module-reader-private-key`; replaced the
   expiring cross-repo read PAT on 2026-10-29), the GitHub token
   `launchpad-platform-api` itself uses, and the ArgoCD API auth token.
   These still require a human to generate the value once (GitHub/ArgoCD
   have no Terraform-manageable "create me a token" primitive here), but
   from there they're seeded into the vault, not `.env`:
   ```bash
   ./scripts/seed-platform-secrets.sh
   ```
   See that script's own comments for exactly which values it asks for
   and where each one comes from.

## Seeding: two equivalent paths

Both write the same secret names; pick either per value.

* **Workflow:** set `SEED_<NAME>` as a GitHub Actions secret on
  `launchpad-platform-infra` (e.g. `gh secret set SEED_GITOPS_WRITER_PRIVATE_KEY -R … < key.pem`),
  then run **Seed Platform Secrets** (`seed-platform-secrets.yml`). Unset
  `SEED_*` secrets are skipped. Values go to `az` over stdin and GitHub masks
  them, so nothing appears in the log.
* **Script:** `scripts/seed-platform-secrets.sh <vault>` prompts with hidden
  input (or a file path for PEM keys). Needs Key Vault Secrets Officer on the
  vault, which the operator doesn't hold by default; grant it temporarily.

## Gotchas found in practice (2026-10-29)

* **Fine-grained PATs expire** (why the module-read PAT was replaced by
  the `launchpad-module-reader` GitHub App on 2026-10-29). `PLATFORM_INFRA_READ_TOKEN` stopped working
  mid-session (401 / "Invalid username or token" from `terraform init`'s
  module clone). On regeneration, update it in **three** places: the
  platform Key Vault (`platform-infra-read-token`), `.env` if
  platform-api runs in direct mode, and the `PLATFORM_INFRA_READ_TOKEN`
  Actions secret of **every existing** `<app>-infra` repo, because each
  holds its own copy. Pick a long expiry for demo periods.
* **A pre-existing ArgoCD repo Secret masks an unseeded vault.** The CSI
  driver did not overwrite the old hand-made `launchpad-gitops-repo`
  Secret, so git access kept working while the vault still held
  placeholders. Seed the vault before ever deleting that Secret.
* **Seeding needs Key Vault Secrets Officer**, which the operator doesn't
  hold by default (only Secrets User). Grant it temporarily on the
  platform vault, seed, then remove the assignment.

## Verifying it worked

```bash
az keyvault secret list --vault-name <platform-kv-name> -o table
kubectl get secret launchpad-gitops-repo -n argocd -o jsonpath='{.metadata.labels}'
# expect: {"argocd.argoproj.io/secret-type":"repository", ...}
kubectl get pods -n argocd -l app.kubernetes.io/name=argocd-repo-server
kubectl describe pod -n argocd -l app.kubernetes.io/name=argocd-repo-server | grep -A3 gitops-repo-creds
```
