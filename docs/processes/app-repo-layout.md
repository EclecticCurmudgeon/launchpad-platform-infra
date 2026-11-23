# Choose an app's repo layout (one repo or two)

> **In one sentence:** each new app chooses whether its code and
> infrastructure live in two GitHub repos (`{app}-src` + `{app}-infra`, the
> default) or one (`{app}`, with the infrastructure in `infrastructure/`).

## Executive summary

Every app has code (a .NET service, `descriptor.yaml`, its build) and
infrastructure (the Terraform for its environments, the environment
pipelines). Launchpad can keep them in **two repos** (`split`, the original
layout: infra has its own history and access) or in **one repo**
(`single`: simpler for small apps; the build ignores changes under
`infrastructure/`, so infra edits don't rebuild the image). Both layouts
work with both pipeline systems (Azure DevOps and GitHub Actions), get the
same Azure resources, state files and URLs, and use the same platform
module (`modules/app-environment`). platform-api works out each app's
layout by itself, so every tool and the portal work the same for both.

## Workflow

```mermaid
flowchart LR
  A[scaffold_service<br/>repoLayout?] -->|split| B[app-src + app-infra]
  A -->|single| C[app<br/>src/ · infrastructure/ · pipelines/]
  A -->|not given| D[platform default<br/>new_app_repo_layout = split]
  B & C --> E[same pipelines, environments, URLs]
```

## Run it

### Choose for one app

```json
{ "appName": "shop", "resources": ["keyvault"], "repoLayout": "single" }
```

In the portal: **Apps → New app → repoLayout**. The job's first steps say
which layout was used ("repo layout: single (shop, infrastructure/)"), and
`get_service_status`, `list_apps` and the app's card show it afterwards.
`single` needs the repo name `{app}` to be free.

| | split | single |
|---|---|---|
| Repos | `{app}-src`, `{app}-infra` | `{app}` |
| Terraform | root of `{app}-infra` | `{app}/infrastructure/` |
| Per-environment overrides | `{app}-infra/environments/` | `{app}/infrastructure/environments/` |
| App's own extras | `{app}-infra/custom.tf` | `{app}/infrastructure/custom.tf` |
| Pipeline callers | `pipelines/` in each repo | `{app}/pipelines/` (all five) |
| Image | `{app}-src` | `{app}-src` |
| Federated credentials (GitHub Actions apps) | 2 | 1 |

### Change the default

Edit `new_app_repo_layout` in `launchpad-platform-infra/cluster/variables.tf`
(`"split"` or `"single"`), then plan, apply and restart exactly as for the
pipelines default ([choose pipelines](./app-pipelines-default.md#switch-the-default-to-github-actions)):
the plan must show only `NEW_APP_REPO_LAYOUT` changing in
`kubernetes_config_map.platform_api`.

### Change an existing app's layout

Not supported: decommission the app and scaffold it again.

## Automated vs manual

Fully automated; the choice is made at scaffold. Changing the default is a
reviewed cluster apply plus a pod restart.

## Where things live

| What | Where |
|---|---|
| The choice | `scaffold_service` input `repoLayout`; default `new_app_repo_layout` (`cluster/variables.tf`) → ConfigMap `NEW_APP_REPO_LAYOUT` |
| How platform-api finds an app's repos | launchpad-platform-api `src/repoLayout.ts` (`{app}-infra` exists → split; `{app}` with `infrastructure/main.tf` → single) |
| How pipelines find the Terraform | Azure DevOps `pipelines/scripts/find-infra-dir.sh`; GitHub `wf-*` step *Find the Terraform folder* |
| Azure DevOps pipelines per layout | `azure-devops/app` variable `repo_layout` |
| Design (history) | [archive/evolution/07-phase2-plan.md](../archive/evolution/07-phase2-plan.md) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "A repo named … already exists and isn't a Launchpad app" | choose another app name, or `repoLayout: split` |
| "earlier scaffold used the … repo layout" | a resumed scaffold keeps its layout: pass the same `repoLayout`, or decommission first |
| A push to `infrastructure/` started a build | the app's build caller predates v0.10.0 (no path filter): bump the app |
| Tools say `{app}-src` not found for a single-repo app | `{app}/infrastructure/main.tf` is missing, so the app looks split: restore it from the template |
