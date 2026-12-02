# How an app gets its Terraform: scaffolding and generation

> **Status: CURRENT.** The first part of this page shows what happens
> today, under [App pattern 1](./app-shared-module.md). The last part,
> [With a generator](#with-a-generator-app-pattern-3), shows what would
> change under [App pattern 3](./app-generated.md), which is an
> **ALTERNATIVE**, designed but not built.

> **In one sentence:** when someone asks the platform for a new service,
> the platform API creates the service's repos from two template repos,
> fills in the app's details, and runs the app's first pipeline. That
> pipeline runs the app's Terraform with the app's resource list as a
> setting, so the Azure resources get built without anyone writing or
> generating Terraform code.

Part of the [Terraform patterns](./README.md).

## The idea

A new service needs Terraform in its own repo, but nobody should have to
write it. Launchpad handles this with **a stamp and an order form**:

* **The stamp** is the infra template repo. Every new app gets an exact
  copy of its Terraform files. Those files are the same for every app: they
  say "build one environment using the platform's recipe at release
  vX.Y.Z", and nothing in them names the app or its resources.
* **The order form** is `descriptor.yaml` in the app's code repo. It lists
  the app's name and the resources it needs (storage, Key Vault, SQL,
  Service Bus, Redis). The platform API writes it from the scaffold request.
* **The pipeline** brings the two together. It reads the order form and
  passes it to Terraform as settings, so the same copied files build
  different resources for different apps.

So today, "generating" an app's Terraform means copying fixed files, plus
filling in settings when Terraform runs. No tool writes Terraform code.
That is what App pattern 3 would add.

## End to end

```mermaid
flowchart LR
  A[Scaffold request<br/>portal, chat or agent] --> B[Platform API<br/>scaffold_service]
  B --> C[Two repos created<br/>from the templates]
  C --> D[App details filled in<br/>descriptor.yaml, callers]
  D --> E[create-environment<br/>pipeline for ci]
  E --> F[Terraform builds<br/>the Azure resources]
```

1. **Someone asks for a service.** They use the portal, chat, or an agent
   calling the `scaffold_service` tool. The request gives an app name, the
   resources it needs (say storage and SQL) and, optionally, a port,
   named secrets, a region, one repo or two, and GitHub Actions or Azure
   DevOps. The API returns a job id at once. The job takes about ten
   minutes.
2. **The platform API creates the repos.** It asks GitHub to make new
   private repos from the two template repos: `<app>-src` from the .NET
   app template, and `<app>-infra` from the infra template. GitHub copies
   every file. The copies come from the templates' `main` branch, or from
   the branch the platform's `TEMPLATE_REF` setting names.
3. **It fills in the app's details.**
   * It writes `descriptor.yaml` (the order form) into `<app>-src` from
     the request.
   * In the pipeline files, it replaces the placeholder name
     `replace-me-app-name` with the app's name.
   * It sets repo variables: the app name and where Terraform keeps its
     records.
   * It gives the new repos the sign-in rights they need.
   * It deletes files that only the templates need.
   * **It doesn't touch the Terraform files.** They stay exactly as copied.
4. **It starts the first environment, `ci`.** The platform API runs the
   app's create-environment pipeline and passes in the resource list from
   the order form.
5. **The pipeline runs Terraform.** It signs in to Azure. It gives
   Terraform the settings: app name, environment name, resource list, the
   cluster's sign-in address, and any per-environment file
   (`environments/ci.tfvars`). Terraform downloads the platform's recipe at
   the pinned release. It then builds the resource group, the app's
   identity, and only the resources on the list.
6. **The Azure resources exist.** The pipeline goes on to deploy the app.
   That part isn't covered here: see
   [create-environment](../../processes/create-environment.md).

**Later changes reuse the same path.** Adding Redis means editing the order
form. The next build notices the list changed and runs create-environment
again with the new list. A new platform release is the one time the app's
Terraform files change: the release script copies the template's updated
files into every app repo.

## Where each piece comes from

| In the app's infra repo | Comes from | Changed per app? | Who changes it later |
|---|---|---|---|
| `main.tf` (one call to the platform recipe, pinned to a release) | infra template | no | the platform, on release |
| `variables.tf`, `outputs.tf`, `providers.tf` | infra template | no | the platform, on release |
| `custom.tf` (the app's own extras) | infra template (empty, with examples) | no | the app team |
| `environments/<env>.tfvars` (per-environment settings) | the app team | n/a | the app team |
| pipeline files | infra template | app name filled in | the platform, on release |
| **In the app's code repo** | | | |
| `descriptor.yaml` (the order form) | written by the platform API from the request | yes | the app team, the portal or the API |
| **At run time, not in any repo** | | | |
| the recipe (`modules/app-environment` and the resource modules) | `launchpad-platform-infra`, at the pinned release tag | no | the platform, by releasing |
| app name, environment, resource list, cluster details | the pipeline's inputs and the repo's variables | yes | set at scaffold; the list follows the order form |

## What's involved

| Part | Role in this flow |
|---|---|
| **Platform API** (`launchpad-platform-api`) | Takes the scaffold request, creates the repos, fills in details, starts the first pipeline, reports progress as a job |
| **Infra template** (`launchpad-app-infra-template`) | The Terraform files and pipeline files every app copies |
| **App template** (`launchpad-dotnet-app-template`) | The app code, the starting `descriptor.yaml`, the build pipeline |
| **Platform recipe** (`launchpad-platform-infra/modules/`) | What the copied `main.tf` points at: one environment, with five resource types that can each be switched on |
| **Environment pipeline** (`wf-create-environment.yml` on GitHub Actions, `pipelines/templates/create-environment.yml` on Azure DevOps) | Turns the order form into Terraform settings and runs Terraform |
| **Terraform state storage** | One record per app environment (`<app>/<env>.tfstate`), in the platform's state storage account |
| **Release script** (`scripts/bump-platform-ref.sh`) | Moves app repos to a new platform release by copying the updated template files |

## With a generator (App pattern 3)

> **ALTERNATIVE, designed, not built.** Full design and build plan:
> [App pattern 3](./app-generated.md).

Steps 1 to 4 stay the same. The difference is what the Terraform files in
the app's repo contain, and who writes them.

```mermaid
flowchart LR
  A[Order form<br/>lists storage + sql] --> B[create-environment<br/>pipeline]
  B --> C{main.tf has<br/>those types?}
  C -- no --> D[Generator writes<br/>main.tf and outputs.tf<br/>and commits them]
  D --> E[Terraform builds<br/>the Azure resources]
  C -- yes --> E
```

* **A generator tool replaces the stamp for `main.tf` and `outputs.tf`.**
  It's a small program in `launchpad-platform-infra/tools/render-app-root/`.
  It holds one piece of real Terraform per resource type, plus a base piece
  for the resource group and identity. It joins the pieces the app needs,
  so an app with storage and SQL gets a file containing only those.
* **It runs inside the create-environment pipeline**, just before
  Terraform. If the order form asks for a type the file doesn't have yet,
  the pipeline runs the generator, commits the new files to the app's
  repo, and applies exactly what it committed.
* **Its sources are** the per-type pieces at the app's pinned platform
  release, the order form, and each environment's record of what it
  already has. A piece is only taken out once no environment still uses
  it.
* **The scaffold could keep copying the template's files.** The first
  pipeline run would then rewrite them to the app's types, so scaffolding
  itself needn't change.

| | Today (pattern 1) | With a generator (pattern 3) |
|---|---|---|
| The app's `main.tf` | the same short file in every app | only that app's resource types |
| Written by | the template, copied | the generator, run by the pipeline |
| When it changes | platform releases only | releases, and whenever the app adds or drops a type |
| Pipeline writes to app repos | no | yes; needs write access (an owner decision for Azure DevOps) |
| Reading an app's repo shows its resources | no; see the order form | yes |

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/orchestrator.ts` (`scaffoldService`) | the scaffold job, start to finish |
| | `src/github/templates.ts` | creating repos from templates, committing files |
| | `src/appPipelines.ts`, `src/repoLayout.ts` | filling in pipeline files; placing the infra files in a one-repo app |
| | `src/environments.ts` (`environmentInputs`, `runInfraWorkflow`) | turning the order form into pipeline inputs; running the pipeline |
| `launchpad-app-infra-template` | `main.tf`, `variables.tf`, `outputs.tf`, `providers.tf`, `custom.tf` | the Terraform every app copies |
| | `.github/workflows/create-environment.yml`, `pipelines/create-environment.yaml` | the app's short pipeline files that call the platform's pipeline |
| `launchpad-dotnet-app-template` | `descriptor.yaml` | the order form's starting point |
| `launchpad-platform-infra` | `modules/app-environment/`, `modules/<type>/` | the recipe |
| | `.github/workflows/wf-create-environment.yml`, `pipelines/templates/create-environment.yml` | runs Terraform with the app's settings |
| | `scripts/bump-platform-ref.sh` | copies template updates into app repos on release |
| | `tools/render-app-root/` (pattern 3, not built) | the generator |

## Technical detail

For engineers. Each section opens on click.

<details>
<summary><b>The scaffold job, step by step</b></summary>

From `scaffoldService` in `launchpad-platform-api/src/orchestrator.ts`.

**Before the job starts**, it checks synchronously, so bad requests fail
at once:

* The app name is valid. Named secrets need `keyvault`.
* The repo layout (`split` or `single`) and the pipeline system (`github`
  or `azure-devops`) come from the request, else from the platform
  defaults `NEW_APP_REPO_LAYOUT` and `NEW_APP_PIPELINES`. A half-finished
  earlier scaffold keeps the layout and pipeline system it started with.
* It fetches the template files at `TEMPLATE_REF`: the pipeline callers
  with the app name filled in, the GitHub workflows, and, for a single
  repo, the whole infra template placed under `infrastructure/`.
* It refuses an app that already has its repos and `ci`.

**The job** (it returns a job id; follow it with `get_job`):

1. **Source repo.** `POST /repos/{template}/generate`
   (`createRepoFromTemplate`, always `private: true`) from
   `SOURCE_TEMPLATE_REPO`. On GitHub Actions it creates the repo's
   federated credential on `launchpad-app-workflows` *before* anything can
   trigger a workflow. It sets the repo variables (`APP_NAME`, `ACR_NAME`,
   Azure IDs, `GITOPS_WRITER_APP_ID`) and the `GITOPS_WRITER_PRIVATE_KEY`
   secret.
2. **The order form.** It commits `descriptor.yaml` (`yaml.dump` of
   `{app, resources, port, secrets}`) with the build caller, and deletes
   template-only files. On GitHub Actions this push starts the first image
   build. On Azure DevOps it waits until the pipelines exist (step 4).
3. **Infra repo.** It generates `<app>-infra` from `INFRA_TEMPLATE_REPO`.
   It sets the variables Terraform needs: `AKS_OIDC_ISSUER_URL`,
   `TF_STATE_RG`, `TF_STATE_SA`, `TF_STATE_CONTAINER`,
   `MODULE_READER_APP_ID`, optional `APP_LOCATION`, plus the shared ones.
   It commits the callers and the workflows at `TEMPLATE_REF`. The
   Terraform files are left exactly as GitHub copied them. It sets the
   `MODULE_READER_PRIVATE_KEY` and `GITOPS_WRITER_PRIVATE_KEY` secrets and
   the infra repo's federated credential, plus `ensureEnvDispatch` so a
   later change to the order form updates `ci` by itself.
4. **Azure DevOps only.** It adds collaborators and defines the pipelines
   with the `ci` environment (`provisionPipelines`), *then* pushes the
   order form and waits for that first build. On the free tier, one job
   runs at a time (ledger 73).
5. **`ci`.** It calls `runInfraWorkflow(... "create-environment.yml",
   environmentInputs(descriptor, {env: "ci", image_tag}))`, so
   `resources`, `port` and `secret_names` come straight from the
   descriptor. It waits up to 30 minutes.

Resume: running `scaffold_service` again with the same name continues a
half-finished scaffold and reuses what exists. There is no rollback. To
start over, decommission first.

</details>

<details>
<summary><b>What the template copy does and doesn't change</b></summary>

| File | At scaffold |
|---|---|
| `*.tf` | copied verbatim by GitHub; never edited by the API |
| `pipelines/*.yaml` (Azure DevOps callers) | `replace-me-app-name` replaced with the app name |
| `.github/workflows/*.yml` | re-committed from `TEMPLATE_REF`, which is GitHub's copy of `main` unless testing `develop`; all deleted on Azure DevOps |
| `.github/dependabot.yml`, `template-*.yml` | deleted (template-only) |
| `descriptor.yaml` (src) | rewritten from the request |

The Terraform needs no per-app edit, because everything app-specific
arrives as a variable:

```hcl
module "environment" {
  source = "git::https://github.com/<owner>/launchpad-platform-infra.git//modules/app-environment?ref=v0.15.0"
  app_name          = var.app_name
  env               = var.env
  enabled_resources = var.enabled_resources
  # ...SKUs, region, secret names, cluster OIDC issuer
}
```

Single layout: `singleRepoInfraFiles` reads the infra template's tree at
`TEMPLATE_REF` and places every file except the callers and workflows
under `infrastructure/` in `<app>`. `wf-create-environment` finds the
folder by looking for `infrastructure/main.tf`.

</details>

<details>
<summary><b>How the pipeline turns the order form into a Terraform run</b></summary>

`wf-create-environment.yml` (the Azure DevOps template does the same):

1. **Decide resources.** `effective = wanted ∪ pendingRemoval`. `wanted`
   is the `resources` input. Pending removals are types this environment
   has (its `instance.yaml` in `launchpad-gitops`) but no longer wants and
   hasn't confirmed removing. Removal needs `confirm_remove` and the
   environment's current image.
2. **Module access.** A short-lived token from the module-reader GitHub
   App is set as a git `insteadOf`, so `terraform init` can fetch
   `launchpad-platform-infra//modules/...?ref=<tag>`.
3. **`terraform init`** with `-backend-config` for the state account and
   `key=<app>/<env>.tfstate`. That gives one state per app environment.
   `providers.tf` declares an empty `backend "azurerm" {}`.
4. **`terraform apply`** with:
   * `-var-file=environments/<env>.tfvars` if present;
   * `-var app_name`, `env`, `enabled_resources=<effective as JSON>`,
     `secret_names`, `platform_api_principal_id`, `aks_oidc_issuer_url`;
   * `location` from the run input, else the tfvars, else `APP_LOCATION`,
     else `eastus`. A `-var` after the var file would win (ledger 55), so
     the app default is only passed when the tfvars has no `location`.
   * Sign-in retries only on AADSTS700213, which happens while a new
     repo's credential propagates (ledger 58).
5. Inside the module, each type is
   `count = contains(var.enabled_resources, "<type>") ? 1 : 0`, so the
   same files build any subset.

`plan_only=true` stops after `terraform plan`. After the apply, the run
handles SQL users and deployment values (out of scope here).

</details>

<details>
<summary><b>Later: order-form changes and platform releases</b></summary>

* **Order form changes.** On each build, `wf-build-and-deploy.yml`
  compares `descriptor.yaml` with `ci`'s `instance.yaml`. If they differ,
  it dispatches create-environment for `ci` through the env-dispatcher
  GitHub App. Without that app it fails loudly. Other environments pick up
  the change on promote. The portal and `update_service` use the same
  route.
* **Platform releases.** The templates are moved to the new tag
  (`?ref=`, `uses: ...@<tag>`, `platform_ref`), then
  `scripts/bump-platform-ref.sh <tag> --push` re-syncs every app repo:
  `*.tf`, docs and callers. It never touches `custom.tf` or
  `environments/*`. See
  [release-platform](../../processes/release-platform.md).

</details>

<details>
<summary><b>What pattern 3 changes in this flow</b></summary>

* The scaffold job is unchanged. The first create-environment run renders
  `main.tf` and `outputs.tf` for the app's types and commits them before
  `terraform init`.
* A new pipeline step goes after "Decide resources": read the types line
  from `main.tf`; compute `needed = ∪ instance.yaml(E).resources ∪
  effective`; if anything is missing, run
  `node tools/render-app-root/cli.mjs --types ... --ref <pinned tag>`,
  commit with `[skip ci]`, and apply the files just written.
* A plan-time guard (`terraform_data` precondition) fails if
  `enabled_resources` lists a type the file has no block for.
* `bump-platform-ref.sh` re-renders on release instead of copying.
* It needs write access to app repos: `contents: write` in the GitHub
  caller, and an owner decision on a token for Azure DevOps.

Generator layout, rules, tests and the full plan:
[App pattern 3, technical detail](./app-generated.md#technical-detail).

</details>
