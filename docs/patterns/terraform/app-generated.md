# App pattern 3: generated `main.tf`, only what the app needs (ALTERNATIVE)

> **Status: ALTERNATIVE, designed, not built.** This page is the design and
> a full plan to build it. Today's pattern is the
> [shared environment module](./app-shared-module.md).

> **In one sentence:** each app's `main.tf` contains only the resource
> types that app uses, written by a platform tool, and when the app asks
> for a new type the pipeline rewrites the file before building the
> environment.

Part of the [Terraform patterns](./README.md).

## The idea

In the other two patterns, an app's Terraform can build any of the five
resource types; the app's order just switches them on. Here, the app's
recipe is **written to order**: an app with storage and a SQL database has
a recipe with a resource group, an identity, storage and SQL, and nothing
else. Reading the file tells you exactly what that app has.

Nobody writes the file by hand. A small platform tool assembles it from
one piece per resource type. It runs automatically in the one step every
resource addition passes through, so however the new type was asked for
(portal, API, a hand edit), the file catches up by itself.

## How it works

```mermaid
flowchart LR
  A[descriptor.yaml<br/>adds redis] --> B[Create-environment<br/>pipeline starts]
  B --> C{main.tf already<br/>has redis?}
  C -- no --> D[Tool rewrites main.tf<br/>and commits it<br/>to the app repo]
  D --> E[Terraform builds<br/>the environment]
  C -- yes --> E
```

1. **The app adds a type** (say Redis) to `descriptor.yaml`.
2. **The create-environment pipeline starts**, as it does today when the
   resource list changes.
3. **It checks the app's `main.tf`.** If Redis isn't in it, the tool
   rewrites the file with Redis added and commits it to the app's repo.
4. **Terraform runs** with the new file. A safety check stops the run if
   the file is still missing something, instead of quietly building
   nothing.
5. **Other environments** get Redis when the build is promoted to them.
6. **Removing a type** takes its block out of the file only after the last
   environment that had it has confirmed the removal.

## How it compares

| | 1. Shared module (CURRENT) | 2. Own `main.tf` | 3. Generated (this page) |
|---|---|---|---|
| The app's `main.tf` | one short call | full recipe, all five types | only the app's types |
| Who writes it | the template | the template, copied on release | the tool, run by the pipeline |
| Adding a type | edit the order | edit the order | edit the order; the pipeline adds the block |
| Pipeline commits to app repos | no | no (releases only) | yes, on additions, removals and releases |
| Moving parts | fewest | few | most: the tool, the rule for which blocks are needed, write access |
| Reading what an app has | the order and the deployment records | same | the app's `main.tf` itself |

## When to pick it

When the app's repo itself must show exactly what the app runs (audits,
reviews, teams that read Terraform rather than the order), and you accept
a pipeline that writes to app repos. Otherwise the current pattern does
the same job with fewer moving parts.

## What building it needs

* **A decision from the owner on access:** for Azure DevOps apps, the
  pipeline needs permission to write to app repos (GitHub Actions apps
  already have it). This is an identity and permissions change.
* The tool, a new pipeline step on both pipeline systems, a change to the
  release script, and a live test. The full step-by-step plan is in the
  technical detail below.

## Repos and files involved (when built)

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `tools/render-app-root/` (new) | the tool and one piece per resource type |
| | create-environment pipeline (`wf-create-environment.yml`, `pipelines/templates/create-environment.yml`) | new step: check, rewrite, commit, then build |
| | `scripts/bump-platform-ref.sh` | rewrites each app's file on release instead of copying it |
| | `modules/app-environment/` | no longer needed (older releases keep it) |
| App infra repo | `main.tf`, `outputs.tf` | **written by the tool**; only this app's types |
| | `custom.tf`, `environments/` | the app's own, unchanged |
| `launchpad-gitops` | `applications/<app>/<env>/instance.yaml` | which types each environment has: decides which blocks are still needed |

## Technical detail

For engineers. Everything not covered here (records per environment,
identities, resource modules, deployment settings) is the same as in the
current pattern: see its
[shared technical detail](./app-shared-module.md#shared-by-every-app-pattern).
Each section opens on click.

<details>
<summary><b>Mockup</b></summary>

An app `orders-service` with `resources: [storage, sql]` in
`descriptor.yaml`, at a hypothetical release `v0.16.0`.

### The app's infra repo

```
orders-service-infra/
├── main.tf            generated: base + storage + sql
├── outputs.tf         generated: base outputs + storage + sql outputs
├── variables.tf       template-owned (unchanged)
├── providers.tf       template-owned (unchanged)
├── custom.tf          app-owned
├── environments/      app-owned
└── pipelines/ or .github/workflows/   callers (unchanged)
```

<details>
<summary>Generated <code>main.tf</code> for storage + sql (passes <code>terraform validate</code>)</summary>

```hcl
# GENERATED by launchpad-platform-infra tools/render-app-root at v0.16.0.
# Do not edit: the next resource change or platform release rewrites it.
# Put this app's own extras in custom.tf.
# launchpad:resources storage,sql

data "azurerm_client_config" "current" {}

locals {
  # The types this file has blocks for (also on the launchpad:resources line).
  rendered_resources = ["storage", "sql"]

  # One environment instance of the app. Everything below is per instance, so
  # environments never share Azure resources, identity or state.
  instance = "${var.app_name}-${var.env}"

  # The ServiceAccount name here MUST match what the shared Helm chart
  # creates (`<release-name>-sa`, where the release is the ArgoCD Application
  # <app>-<env>), and the namespace must match where ArgoCD deploys it, or
  # the federated credential's `subject` won't match at token-exchange time
  # and secret mounting will fail silently. See docs/identity.md.
  namespace           = coalesce(var.namespace, local.instance)
  service_account_sub = "system:serviceaccount:${local.namespace}:${local.instance}-sa"

  # Key Vault names: 3-24 chars, no "--"; the module appends "-<6 random>".
  # 8 (app) + 1 + 8 (env) + 3 = 20 at most before the suffix.
  keyvault_base = "${trimsuffix(substr(var.app_name, 0, 8), "-")}-${var.env}-kv"
}

resource "azurerm_resource_group" "app" {
  name     = "${local.instance}-rg"
  location = var.location
}

# One managed identity per app instance: the identity federated to the app's
# Kubernetes ServiceAccount (Azure Workload Identity), and the one the
# resource modules grant access to. Nothing about it is shared with any
# other app.
resource "azurerm_user_assigned_identity" "app" {
  name                = "${local.instance}-identity"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
}

resource "azurerm_federated_identity_credential" "app" {
  name                      = "${local.instance}-fic"
  user_assigned_identity_id = azurerm_user_assigned_identity.app.id
  audience                  = ["api://AzureADTokenExchange"]
  issuer                    = var.aks_oidc_issuer_url
  subject                   = local.service_account_sub
}

# Fails the plan when an environment asks for a type this file has no block
# for (main.tf is out of date): re-render instead of silently creating nothing.
resource "terraform_data" "resource_guard" {
  lifecycle {
    precondition {
      condition     = length(setsubtract(var.enabled_resources, local.rendered_resources)) == 0
      error_message = "enabled_resources lists ${join(", ", setsubtract(var.enabled_resources, local.rendered_resources))}, which main.tf has no block for. Re-render it: tools/render-app-root (the create-environment pipeline does this itself)."
    }
  }
}

# --- storage ---
module "storage" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count  = contains(var.enabled_resources, "storage") ? 1 : 0
  source = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/storage?ref=v0.16.0"

  # Storage: 3-24 lowercase letters/digits; the module strips hyphens and
  # appends 6 random characters. 10 (app) + up to 8 (env) + 6 = 24, so the
  # env always stays visible in the name.
  name                = "${substr(replace(var.app_name, "-", ""), 0, 10)}${var.env}"
  resource_group_name = azurerm_resource_group.app.name
  location            = azurerm_resource_group.app.location
  principal_id        = azurerm_user_assigned_identity.app.principal_id
}

# --- sql ---
module "sql" {
  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
  count                       = contains(var.enabled_resources, "sql") ? 1 : 0
  source                      = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/sql?ref=v0.16.0"
  name                        = local.instance
  resource_group_name         = azurerm_resource_group.app.name
  location                    = coalesce(var.sql_location, azurerm_resource_group.app.location)
  auto_pause_delay_in_minutes = var.sql_auto_pause_delay_in_minutes
}
```

</details>

<details>
<summary>Generated <code>outputs.tf</code> for storage + sql</summary>

```hcl
# GENERATED by launchpad-platform-infra tools/render-app-root at v0.16.0.
# What the values renderer reads (terraform output -json). Outputs exist only
# for the types main.tf has; the renderer treats a missing one as "not there".

output "resource_group_name" {
  value = azurerm_resource_group.app.name
}

output "namespace" {
  value = local.namespace
}

output "identity_client_id" {
  description = "Feeds the chart's workloadIdentity.clientId."
  value       = azurerm_user_assigned_identity.app.client_id
}

output "identity_principal_id" {
  value = azurerm_user_assigned_identity.app.principal_id
}

# --- storage ---
output "storage_account_name" {
  value = try(module.storage[0].name, null)
}

output "storage_primary_blob_endpoint" {
  value = try(module.storage[0].primary_blob_endpoint, null)
}

# --- sql ---
output "sql_server_fqdn" {
  value = try(module.sql[0].server_fqdn, null)
}

output "sql_database_name" {
  value = try(module.sql[0].database_name, null)
}
```

</details>

Things to notice:

* The `launchpad:resources` line and `local.rendered_resources` say which
  types the file has; tools read the line, Terraform uses the local.
* Each block still has `count`, because environments differ: after `redis`
  is added, `ci` has it and `qa` doesn't until the build is promoted there.
  The file is "every type any environment of this app needs", not "what
  this environment needs".
* Outputs keep `try(..., null)`: a block that exists can still be switched
  off in a given environment.
* The values renderer already skips missing and null outputs
  (`tools/render-values/render.mjs`, `resourceEnv`), so an output that
  isn't generated is the same as one that's null.

### Adding redis

```mermaid
sequenceDiagram
  participant U as update_service or a commit
  participant S as app code repo
  participant B as build pipeline
  participant C as create-environment ci
  participant I as app infra repo
  participant G as launchpad-gitops
  U->>S: descriptor.yaml resources add redis
  S->>B: push to main
  B->>C: resources differ from ci, hand off
  C->>G: read every env's instance.yaml
  C->>C: needed types are storage, sql, redis
  C->>I: commit main.tf and outputs.tf (skip ci)
  C->>C: terraform apply ci with redis on
  C->>G: values.yaml and instance.yaml for ci
```

The commit the step makes, as seen in the app's infra repo:

```diff
-# launchpad:resources storage,sql
+# launchpad:resources redis,sql,storage
 ...
-  rendered_resources = ["storage", "sql"]
+  rendered_resources = ["redis", "sql", "storage"]
 ...
+# --- redis ---
+module "redis" {
+  #checkov:skip=CKV_TF_1: platform modules are pinned by release tag, not commit hash
+  count                     = contains(var.enabled_resources, "redis") ? 1 : 0
+  source                    = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/redis?ref=v0.16.0"
+  ...
+}
```

</details>

<details>
<summary><b>Implementation</b></summary>

### 1. The generator: `tools/render-app-root` (platform-infra)

Node, like `tools/render-values`, so the pipelines already have what they
need to run it.

```
tools/render-app-root/
├── cli.mjs                 argument parsing, file writing
├── render.mjs              pure: (types, ref, owner) -> { "main.tf", "outputs.tf" }
├── render.test.mjs         node --test
└── fragments/
    ├── base.main.tf        header, data source, locals, RG, identity, credential, guard
    ├── base.outputs.tf     resource_group_name, namespace, identity_*
    ├── storage.main.tf     module "storage" { ... }
    ├── storage.outputs.tf  storage_account_name, storage_primary_blob_endpoint
    ├── keyvault.main.tf  / keyvault.outputs.tf
    ├── sql.main.tf       / sql.outputs.tf
    ├── servicebus.main.tf / servicebus.outputs.tf
    └── redis.main.tf     / redis.outputs.tf
```

CLI:

```
node tools/render-app-root/cli.mjs \
  --types storage,sql \          # sorted and de-duplicated by the tool
  --ref v0.16.0 \                # the platform tag the module sources pin
  --owner EclecticCurmudgeon \
  --out-dir infra                # writes main.tf and outputs.tf there
  [--check]                      # write nothing; exit 3 if the files would change
node tools/render-app-root/cli.mjs --read infra/main.tf   # prints the types line
```

Rules for `render.mjs`:

* Placeholders in fragments: `{{REF}}`, `{{OWNER}}`, `{{TYPES_CSV}}`,
  `{{TYPES_HCL}}` (`["sql", "storage"]`). Nothing else is templated; the
  fragment text is the HCL, so a reviewer reads real Terraform.
* Types are sorted, so the same input always gives byte-identical output.
  That is what makes concurrent runs safe.
* Unknown type → error listing the known ones. The known list is the
  fragment files, so adding a type is adding two fragment files and a module.
* Output passes `terraform fmt` unchanged (a test runs `terraform fmt
  -check` on rendered output for every subset, 32 combinations, when
  `terraform` is on the path; CI has it).
* The fragments start as today's `modules/app-environment/main.tf` and
  `outputs.tf`, split per type: names, the identity subject and the Key
  Vault naming budget must not change, or existing environments re-create.

Tests (`render.test.mjs`): empty set renders base only; every type alone;
all five; order and duplicates don't matter; unknown type throws; `--read`
round-trips; `--check` exit codes; rendered `rendered_resources` equals
the `launchpad:resources` line. CI: add the tool to the existing tools test
job, and a job that renders all five types and runs `terraform init
-backend=false && terraform validate` on it (replaces the
`app-environment` entry in `lint-terraform.yml`).

### 2. Working out the blocks a file needs

One rule, used by the pipeline step and by the bump script:

```
needed = union over every environment E of the app:
           instance.yaml(E).resources   (applied, including pendingRemoval)
       ∪ the types this run applies (effective = wanted + still pending)
```

* An environment that has a type in its state always has it in
  `instance.yaml` (`resources` records what was applied), so a block is
  never dropped while any state still holds that type. Dropping a block
  whose resources are in some state would make that environment's next
  apply destroy them.
* Read `instance.yaml` from the `launchpad-gitops` checkout the step
  already has (`gitops/applications/<app>/*/instance.yaml`).
* An environment being created for the first time has no `instance.yaml`
  yet; its types come from "this run".

### 3. The create-environment step (both pipeline systems)

Add after "Decide resources" and before `terraform init`, in
`wf-create-environment.yml` and `pipelines/templates/create-environment.yml`:

```bash
# Re-scaffold main.tf when this app needs a type it has no block for.
have="$(node platform/tools/render-app-root/cli.mjs --read infra/main.tf)"
needed="$( { yq -r '.resources[]?' gitops/applications/$APP/*/instance.yaml 2>/dev/null
             tr ',' '\n' <<<"$EFFECTIVE"; } | sed '/^$/d' | sort -u | paste -sd, )"
add="$(comm -13 <(tr ',' '\n' <<<"$have" | sort) <(tr ',' '\n' <<<"$needed" | sort) | paste -sd, )"
if [ -n "$add" ]; then
  node platform/tools/render-app-root/cli.mjs --types "$have,$needed" \
    --ref "$PLATFORM_REF" --owner "$OWNER" --out-dir infra
  commit_and_push infra "Terraform: add $add blocks for $APP (create-environment $ENV_NAME) [skip ci]"
fi
```

* Only **additions** happen before the apply. Removals are §5.
* `$PLATFORM_REF` is the tag the app's callers pin (the reusable
  workflow's own ref on GitHub; the template's `ref:` on Azure DevOps).
  Rendering at the pinned tag means a resource change never upgrades the
  app's platform version by the back door.
* In the single layout the folder is `infrastructure/` in `<app>`, and the
  push goes to `<app>` main. `[skip ci]` stops that push starting a build
  (GitHub skips pushes made with `GITHUB_TOKEN` anyway; Azure DevOps honours
  `[skip ci]` for GitHub repos).
* The run then applies **the files it just wrote**, not a re-checkout, so
  the commit and the apply always match.

`commit_and_push`: `git add main.tf outputs.tf`, commit as the bot, then
push with up to 5 retries of `git pull --rebase`. Two environments of one
app running at once (for example `ci` and `qa`) may both re-render; because
the output is deterministic for the same set, a rebase either applies
cleanly or finds nothing to commit. If the rebased file's types are a
superset of this run's needs, use it as is.

### 4. Write access to the app's infra repo

| Pipeline system | How the step pushes | Change needed |
|---|---|---|
| GitHub Actions | the infra repo's own `GITHUB_TOKEN` | the template's `create-environment.yml` caller grants `contents: write` (today `read`); a called workflow can't exceed it |
| Azure DevOps | a GitHub token with Contents: write on the app's repos | **owner decision (IAM):** either give `launchpad-env-dispatcher` (already installed on every app repo) **Contents: Read and write** in addition to Actions, or create a new `launchpad-infra-writer` app installed the same way; then mint it in the template like the gitops-writer token. Prerequisite entry in `docs/prerequisites.md` |

Recommended: one app for both systems is simpler to reason about, but on
GitHub the repo token is already enough, so only Azure DevOps needs the
new permission.

### 5. Removal: dropping a block

After the apply and the GitOps commit, when the run **confirmed a
removal** (`removing` is not empty):

```bash
needed_now="$(yq -r '.resources[]?' gitops/applications/$APP/*/instance.yaml | sort -u | paste -sd,)"
if [ "$needed_now" != "$have_after_add" ]; then
  render --types "$needed_now" ...; commit_and_push ... "Terraform: drop $gone blocks (no environment has them) [skip ci]"
fi
```

* Uses the **updated** `instance.yaml` (this environment no longer lists
  the type), so the block disappears only when no environment has it.
* During this run's apply the block was still present with `count = 0`,
  so Terraform destroyed the resource normally.
* `destroy-environment` never prunes: it plans from state with
  `enabled_resources=[]` and needs every block that environment's state
  has. After an environment is destroyed its `instance.yaml` is gone, so
  the next create-environment run of any other environment may leave the
  extra block in place; that is harmless (`count = 0`), and the next
  confirmed removal or release bump tidies it. Optional: prune in
  destroy-environment after the GitOps delete, with the same rule.
* `custom.tf` that references a removed module (`module.redis[0]`) breaks
  the next plan. That is the app's code; the error names the file. Document
  it in the app template's `custom.tf` header.

### 6. The guard

`terraform_data.resource_guard` (in `fragments/base.main.tf`) fails the
plan when `enabled_resources` lists a type the file has no block for:

```
Error: Resource precondition failed
enabled_resources lists redis, which main.tf has no block for. Re-render it: ...
```

Checked locally (Terraform 1.15.9): a run with `["sql"]` plans, one with
`["sql", "redis"]` fails with the message above. `terraform_data` and
resource preconditions exist since Terraform 1.4, so the pipelines' 1.9.8
supports them (not yet run there). It catches a
hand-edited `main.tf`, a pipeline from before this change, or a bug in §3.
It adds one `terraform_data` resource to state per environment (no Azure
object).

### 7. Scaffold (platform-api)

No code change needed. The template's `main.tf` is the generator's output
for no types (base only, `launchpad:resources` empty). Scaffold copies it
as today; the first create-environment `ci` run sees the scaffold's types
as "needed", re-generates, commits and applies. Optional improvement:
render at scaffold time so the first commit already has the blocks (that
needs the fragments in platform-api, or platform-api calling the tool from
a pinned checkout; not worth it for the first version).

`update_service` and `promote` need no change: they already change
`descriptor.yaml` or run create-environment, and §3 does the rest. Add one
line to their job output ("the app's main.tf gains a redis block on the
next create-environment run") so users aren't surprised by the bot commit.

### 8. Releases: `bump-platform-ref.sh`

`main.tf` and `outputs.tf` are no longer copied from the template. For each
app repo the script:

1. reads the types: `cli.mjs --read <repo>/main.tf` (an app on the old
   pattern has no `launchpad:resources` line: use the union of its
   environments' `instance.yaml` resources from `launchpad-gitops`);
2. renders at the new tag from the platform checkout at that tag;
3. commits with the other re-synced files.

The rest of the bump (callers, `variables.tf`, `providers.tf`, docs) is
unchanged. `release-platform.md` loses the `main.tf` `?ref=` pin from its
list of template pins (the template's base file has no module sources).

### 9. Moving existing apps

An app on the shared module has `module.environment.*` in state. The first
generated file must carry `moved` blocks for the types it renders
(fragment `<type>.moved.tf`, emitted only with `--from-shared-module`), the
same blocks shown in [own `main.tf`](./app-own-main-tf.md).
The bump script passes the flag when the app's current `main.tf` contains
`module "environment"`. Keep the flag for one release after the last such
app has moved, then delete the moved fragments. Check with
create-environment `plan_only`: only moves, `0 to add, 0 to change, 0 to
destroy`. (Launchpad has no apps deployed today, so this only matters for
apps created after this page was written and before the change ships.)

### 10. Docs to change when it ships

Same change set, per the process docs standard:

* `docs/patterns/terraform-apps.md` (or replace it with this page as the
  default) and `docs/patterns/terraform.md`, `docs/modules.md`;
* processes: `update-an-app.md`, `create-environment.md`,
  `scaffold-service.md`, `release-platform.md`, `app-repo-layout.md`
  (How it works, Repos and files involved, troubleshooting: "bot commit in
  my infra repo", "guard failed");
* `docs/prerequisites.md` for the Azure DevOps write token;
* `launchpad-app-infra-template` `README.md`, `docs/terraform.md`,
  `CLAUDE.md` (which files are generated);
* handoff: a ledger entry for anything the live test finds.

### 11. Live test before release

On `develop`, with a local platform-api (`TEMPLATE_REF=develop`), once per
pipeline system:

1. scaffold an app with `storage` → bot commit adds the storage block; ci
   healthy;
2. `update_service` add `redis` → second bot commit; ci gains Redis; a
   `qa` created from the earlier build has **no** Redis (block present,
   `count = 0`);
3. promote ci → qa → qa gains Redis, no new commit;
4. remove `redis`, confirm on ci → block stays (qa still has it); confirm
   on qa → block dropped in a bot commit; plans afterwards show no changes;
5. hand-edit `main.tf` to drop a needed block → the guard fails the plan;
6. run `bump-platform-ref.sh` to the rc tag on an app created on the
   previous release → plan shows only moves;
7. decommission and delete the image repository.

</details>
