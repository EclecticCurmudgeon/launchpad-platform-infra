# 4. Migration and compatibility analysis

Rules from the brief that every step below follows: never destroy or
overwrite state, never create competing ownership, no resource replacement,
validate with a plan, document rollback, and get explicit approval before
anything that could replace or delete a resource.

## 1. Terraform root to shared module

### 1.1 State inventory

| Item | Value |
|---|---|
| Backend | `azurerm`, storage account in `launchpad-tfstate-rg`, Entra auth (`use_azuread_auth = true`) |
| Keys | `<app>/<env>.tfstate` per app environment; `cluster.tfstate` for the platform |
| Owner | `launchpad-app-workflows` (apps), `launchpad-cluster-apply` (platform) |
| Live app states | `orders-service/ci`, `event-service/ci` (+ any created before migration) |

None of this changes: same backend, same key, same identity, same providers.

### 1.2 Address map

Moving the code into `module "environment"` changes every resource address.
The new template ships these `moved` blocks in `infrastructure/main.tf`, so
the next normal apply re-keys state without touching Azure:

| From (today) | To |
|---|---|
| `azurerm_resource_group.app` | `module.environment.azurerm_resource_group.app` |
| `azurerm_user_assigned_identity.app` | `module.environment.azurerm_user_assigned_identity.app` |
| `azurerm_federated_identity_credential.app` | `module.environment.azurerm_federated_identity_credential.app` |
| `module.storage` | `module.environment.module.storage` |
| `module.keyvault` | `module.environment.module.keyvault` |
| `module.sql` | `module.environment.module.sql` |
| `module.servicebus` | `module.environment.module.servicebus` |
| `module.redis` | `module.environment.module.redis` |

Moving a whole module call carries every instance (`[0]`) and everything
inside it (random suffixes, `time_sleep`, role assignments, secrets), so no
per-resource entries are needed below the module level. Cross-module `moved`
blocks declared in the calling module are supported by the pinned Terraform
1.9.8. Data sources need no moves.

### 1.3 Compatibility

| Area | Impact |
|---|---|
| Outputs consumed by the values renderer | unchanged names (root re-exports the module's outputs) |
| Variables passed by `wf-create-environment` | unchanged (root keeps the same 14 inputs) |
| Provider versions | unchanged pins; the module declares compatible `required_providers` only |
| Workflows | only `working-directory` changes when the root moves under `infrastructure/` (Phase 3; Phase 2 keeps it at the repo root) |
| Resource names | unchanged (same locals, moved verbatim) |

### 1.4 Validation (per app environment)

1. Prerequisite: state storage versioning and soft delete on (decision D2).
2. Run the create-environment workflow in a new **plan-only** mode with the
   new release; the plan must read `N to move, 0 to add, 0 to change, 0 to
   destroy`. Any add/change/destroy stops the migration for that app.
3. Apply with the same inputs; re-run plan-only: `No changes`.
4. Check the app is healthy (portal health, `get_service_status`).

Order: a throwaway test app first, then `event-service`, then
`orders-service`. Each app moves independently through its own PR (the
release bump), so apps can stay on the old release until migrated.

### 1.5 Rollback

* **Before apply:** close the PR; nothing changed.
* **After apply:** state is now keyed under `module.environment`. Either
  (a) apply a rollback release of the template whose root has the reverse
  `moved` blocks, or (b) restore the previous state blob version (requires D2;
  explicit approval, as it's a state change). Azure resources are untouched
  in both cases.

## 2. GitHub Actions to Azure DevOps Pipelines (Phase 3)

Repositories don't move; only the system that runs their pipelines changes.

| Step | Notes |
|---|---|
| Create the pipeline definitions by Terraform | `<app>/pipelines.tfstate`; idempotent; points at the existing GitHub repo |
| Add `pipelines/*.yaml` to the repo | by a release-bump PR, alongside the existing `.github/workflows/` |
| Point pipelines at the same state keys | state key, backend and Azure identity unchanged, so the first Azure DevOps infra run must plan `No changes` |
| Cut over | the API switches that app to "run pipeline"; disable the GitHub workflows (remove the files in a PR). Removing the old per-repo federated credentials **needs explicit approval**. |
| Rollback | re-enable the GitHub workflows and switch the API back; the state is shared, so whichever side applies last is current. Never run both sides concurrently (the state lease prevents simultaneous applies; the cut-over disables the old triggers first). |

Optional repo consolidation (D3) is a separate step within GitHub: `<app>-infra`
history merged into `<app>-src` under `infrastructure/` with `git subtree`, the
old repo archived (**explicit approval**). It changes repo names the API
uses, so it is independent of, and can follow, the pipeline cut-over.

Compatibility gap to resolve in Phase 3: the platform API, the portal's
activity view and job tracking read GitHub Actions runs; Azure DevOps runs
need an equivalent client (`environments.ts`, `activity.ts`).

## 3. ApplicationSet to App-of-Apps (Phase 4)

The ApplicationSet is an `extraObjects` entry on the ArgoCD Helm release
(`cluster/argocd.tf`). **Simply removing it would cascade-delete every
generated Application, and their finalizers would delete every app's
workloads.** The safe sequence:

1. **Release A (cluster apply):** set `syncPolicy.preserveResourcesOnDeletion: true`
   on the ApplicationSet. No visible change.
2. **Platform release:** workflows and the API write `applications/<app>/<instance>/`
   (with `application.yaml`) and keep writing `manifests/` until cut-over;
   existing instances are copied over by a one-off scripted commit.
3. **Release B (cluster apply, reviewed plan):** add the root application and
   remove the ApplicationSet in the same apply. The ApplicationSet's deletion
   removes the Application objects but keeps their resources; the root app
   recreates Applications with the same names within one sync; ArgoCD sees the
   workloads already match. Expected impact: no pod restarts.
4. Remove `manifests/` once every app has been seen healthy under the root app.

Validation: rehearse steps 1 to 3 on a throwaway app (and with one app in a
degraded state) and record pod UIDs before and after; they must not change.
Rollback: re-apply the previous cluster commit (the ApplicationSet returns and
re-adopts `manifests/`; keep `manifests/` until step 4 for exactly this
reason).

## 4. Compatibility summary

| Change | Breaking for existing apps? | How they adopt |
|---|---|---|
| `modules/app-environment` | no (moved blocks) | release bump PR per app |
| Custom infra (`custom.tf`) | no (new, optional) | add the file |
| Azure DevOps Pipelines | no for repos; yes for pipeline location | per-app cut-over (§2) |
| Repo consolidation (optional, D3) | yes (repo names) | per-app merge within GitHub (§2) |
| App-of-Apps | no for apps; platform-wide switch | cluster releases A/B (§3) |
| Security hardening | no | platform-side |
