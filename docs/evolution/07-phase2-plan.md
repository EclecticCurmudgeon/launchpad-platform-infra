# 7. Phase 2 plan: shared environment module and a per-app repo layout

> **In one sentence:** every app environment's Terraform comes from one
> shared, versioned module, and each new app chooses whether its code and
> infrastructure live in one GitHub repo or two, released together as v0.10.0.

**Status:** planned and built 2026-11-19 (owner: repo layout choice "as part of
Phase 2"); live tests passed (below); released as v0.10.0.
Replaces the Phase 2 rows T1–T6 of [06](./06-implementation-plan.md), which
were written before the Azure DevOps move and the 2026-11-18 decommissions.

## Executive summary

Today every `<app>-infra` repo carries an identical ~300-line copy of the
Terraform that builds an environment, and every platform release rewrites
it in every app. Phase 2 moves that code into `modules/app-environment` in
`launchpad-platform-infra`; an app keeps a short `main.tf` that calls it at a
release tag, a `custom.tf` for its own extras, and its per-environment
overrides. Nothing about state, Azure resource names, environments or
pipelines changes.

At the same time each new app chooses its **repo layout**:

* **split** (today, the default): `<app>-src` for code, `<app>-infra` for
  infrastructure;
* **single**: one repo `<app>` with code at the root and infrastructure in
  `infrastructure/`.

Both layouts come from the same two templates (no third template), work
with both pipeline systems (Azure DevOps and GitHub Actions), and
platform-api detects an app's layout by itself, as it does its pipelines.
No apps are deployed, so no live state is migrated.

## How the Terraform fits together

```mermaid
flowchart TB
  subgraph PI[launchpad-platform-infra, tag vX.Y.Z: shared, no per-app folders]
    CL[cluster/ → cluster.tfstate]
    AE[modules/app-environment<br/>RG, identity, federated credential,<br/>chosen resource modules]
    RM[modules/storage, keyvault, sql,<br/>servicebus, redis]
    AE --> RM
  end
  subgraph APP[the app's infrastructure folder]
    M[main.tf: calls app-environment ?ref=vX.Y.Z]
    C[custom.tf: app-owned extras]
    E[environments/env.tfvars, env.k8s.yaml]
  end
  M --> AE
  APP -- applied once per environment --> S1[app/ci.tfstate → app-ci-rg …]
  APP -- applied once per environment --> S2[app/qa.tfstate → app-qa-rg …]
```

The app's infrastructure folder is the root of `<app>-infra` (split) or
`<app>/infrastructure/` (single). Everything else is identical.

### Repo layouts

```text
split (default)                         single
<app>-src/                              <app>/
├── src/  Dockerfile  descriptor.yaml   ├── src/  Dockerfile  descriptor.yaml
└── pipelines/build.yaml                ├── infrastructure/
<app>-infra/                            │   ├── main.tf  custom.tf  providers.tf
├── main.tf  custom.tf  providers.tf    │   └── environments/
├── environments/                       └── pipelines/build.yaml, create-environment.yaml,
└── pipelines/create-environment.yaml,      promote.yaml, destroy-environment.yaml,
    promote.yaml, destroy-environment.yaml,  apply-settings.yaml
    apply-settings.yaml                 (and the matching .github/workflows/* for GitHub)
```

A single repo is the source template with the infra template's Terraform
copied into `infrastructure/` and its pipeline callers into `pipelines/`
(the file names don't clash). In a single repo the build ignores changes
under `infrastructure/`, and apply-settings watches
`infrastructure/environments/*.k8s.yaml`.

## Work items

| # | Work | Repo | Approval |
|---|---|---|---|
| T1 | `modules/app-environment`: the template's `main.tf`, `variables.tf`, `outputs.tf` moved verbatim; resource modules called by relative path (`../storage`), so one `?ref=` pins the set; README with inputs/outputs; `terraform fmt`/`validate` in CI | platform-infra | PR review |
| T2 | Infra template becomes a thin caller: `main.tf` calls the module and passes every input through, `outputs.tf` re-exports its outputs (the values renderer reads them unchanged), `moved` blocks to `module.environment`, empty `custom.tf` | app-infra-template | PR review |
| T3 | Shared pipeline steps take the infrastructure folder (`infraPath`, default `.`) and the repo it's in: Azure DevOps templates (`create-environment`, `promote`, `destroy-environment`, `apply-environment-settings`) and GitHub workflows (`wf-*`); build caller ignores `infrastructure/**` in single repos | platform-infra, both templates | PR review |
| T4 | Plan-only option for create-environment in both systems (`plan_only` / `planOnly`): shows the plan, applies nothing | platform-infra, infra template | PR review |
| T5 | Azure DevOps provisioning (`azure-devops/app`): pipelines point at `<app>` or `<app>-src`/`<app>-infra` by layout (`repo_layout` variable) | platform-infra | PR review |
| T6 | platform-api: `scaffold_service` input `repoLayout` (`split` \| `single`, default from `NEW_APP_REPO_LAYOUT`, cluster variable `new_app_repo_layout` = `split`); scaffold builds the single repo from both templates; layout detected per app (`<app>-infra` exists → split, else single); every tool reads the right repo and folder (naming, environments, settings, deploy, promote, decommission); `list_apps` / `get_service_status` / portal show the layout; GitHub single repos use one federated credential, and the env-dispatcher app (scoped to `<app>`) still starts create-environment from the build | platform-api, cluster/ | PR review; cluster apply for the new variable (plan reviewed) |
| T7 | `bump-platform-ref.sh` handles both layouts, updates every pin (module source, `pipelines/*.yaml`, `.github/workflows/*`), never touches `custom.tf` or `environments/` | platform-infra | PR review |
| T8 | Docs: module architecture, customization (`custom.tf`), repo layouts and how to choose, upgrade procedure; process pages, `how-launchpad-works.md`, CLAUDE.md, ledger | all | PR review |
| T9 | Release **v0.10.0** (tag), templates pinned to it | platform-infra, templates | tag push |
| T10 | Live tests, each app torn down after (below) | — | none (test apps only) |

Order: T1 → T2 → (T3, T4, T5, T7 in parallel) → T6 → T8 → T9 → T10 → develop → main.

## Live tests (T10)

| App | Layout | Pipelines | Must show |
|---|---|---|---|
| 1 | split | Azure DevOps | scaffold, ci 200, qa via create_environment, promote, settings change, decommission clean |
| 2 | single | Azure DevOps | same; a commit to `infrastructure/` alone starts no build |
| 3 | split | GitHub Actions | same |
| 4 | single | GitHub Actions | same; one federated credential; a descriptor change hands ci to create-environment in the same repo |
| 5 | split, made on **v0.9.0**, then bumped | Azure DevOps | plan-only after the bump shows **moves only** (no create/destroy), then apply: proves the `moved` blocks for any app created before v0.10.0 |

All on the free Azure DevOps tier (one job at a time), so Azure DevOps apps
run one after another. Expected about 2 hours of runs.

## Live test results (2026-11-19, v0.10.0-rc.2, local platform-api on develop)

| App | Layout / pipelines | Result |
|---|---|---|
| `p2smoke` | split / Azure DevOps | scaffold, ci 200; qa created; settings (2 replicas, env var) applied, qa 200 |
| `p2ado1` | single / Azure DevOps | the same; the settings commit to `infrastructure/` started no build |
| `p2ghs` | split / GitHub Actions | the same |
| `p2gh1` | single / GitHub Actions | first run failed (ledger 76, fixed), resumed: ci 200; qa and settings as above (only apply-settings ran); a descriptor change (new secret) handed ci to create-environment in the same repo |
| `p2up` | split / Azure DevOps, made on v0.9.0 by the cluster, bumped with the new script | bump diff as expected (thin `main.tf`, `custom.tf` added, no GitHub workflows re-added); plan-only: 13 moves, `0 to add, 0 to change, 0 to destroy`; apply re-keyed; next plan "No changes"; ci 200 (ledger 78) |

All five decommissioned afterwards (single-layout apps: one repo, one credential).

## What doesn't change

State backend and keys (`<app>/<env>.tfstate`), Azure resource names,
per-environment isolation, `descriptor.yaml`, the Helm chart, launchpad-gitops,
identities, the per-app pipeline choice (`pipelines`), and the Azure DevOps
state `azure-devops/apps/<app>.tfstate`.

## As built (differences from the plan above)

* Pipeline steps **detect** the Terraform folder (`infrastructure/main.tf`
  present → `infrastructure`, else the repo root) instead of taking an
  `infraPath` from each caller, so callers and the bump script need no
  per-layout edits. `infraPath` still overrides on Azure DevOps.
* The image is `<app>-src` in both layouts (the GitHub build used to name it
  after its repo).
* `bump-platform-ref.sh` also stops re-adding GitHub workflows to Azure DevOps
  apps (a latent v0.9.0 bug).

## Decisions and risks

* **Default layout `split`.** Nothing changes for anyone who doesn't choose.
  Switching the default later is a cluster variable, like `new_app_pipelines`.
* **Four combinations to keep working** (2 layouts × 2 pipeline systems).
  Every release runs the four test apps above. This is the main ongoing cost.
* **No layout change for an existing app.** Choosing is at scaffold only;
  converting an app is out of scope (decommission and re-scaffold).
* **Prerequisite met:** state storage has versioning, soft delete and a
  delete lock (checked 2026-11-19), so a bad state move can be undone.
* **Federated credential limit:** GitHub-pipelines apps use one credential
  per repo (Azure allows 20 on `launchpad-app-workflows`): split = 2,
  single = 1. Azure DevOps apps use none.
