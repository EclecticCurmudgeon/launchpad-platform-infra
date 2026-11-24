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

## How it works

```mermaid
flowchart LR
  A[scaffold_service<br/>repoLayout?] -->|split| B[app-src for code<br/>app-infra for Terraform]
  A -->|single| C[one repo app:<br/>code + infrastructure/]
  A -->|not given| D[platform default<br/>NEW_APP_REPO_LAYOUT]
  B --> E[same pipelines,<br/>environments, URLs]
  C --> E
  D --> E
```

1. **Each new app picks a layout** at scaffold: `split` (two repos) or
   `single` (one repo with the Terraform in `infrastructure/`). Without a
   choice, the platform default `new_app_repo_layout` applies.
2. **platform-api creates the repos** from the same two templates either
   way: for `single` it creates `{app}` from the code template and copies
   the infra template into its `infrastructure/` folder.
3. **For existing apps nothing is stored**: platform-api finds the layout
   from which repos exist (`{app}-infra` → split; `{app}` with
   `infrastructure/main.tf` → single).
4. **Pipelines find the Terraform folder** themselves, so every operation,
   resource, state file and URL is the same in both layouts. In `single`,
   the build ignores pushes that only touch `infrastructure/`.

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
`kubernetes_config_map_v1.platform_api`.

### Change an existing app's layout

Not supported: decommission the app and scaffold it again.

## Automated vs manual

Fully automated; the choice is made at scaffold. Changing the default is a
reviewed cluster apply plus a pod restart.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/variables.tf` (`new_app_repo_layout`) → ConfigMap `NEW_APP_REPO_LAYOUT` (`cluster/platform-api.tf`) | the platform default |
| | `pipelines/scripts/find-infra-dir.sh` (Azure DevOps), `.github/workflows/wf-*.yml` step *Find the Terraform folder* (GitHub) | how pipelines find the Terraform in either layout |
| | `azure-devops/app/` (variable `repo_layout`) | Azure DevOps pipelines per layout |
| `launchpad-platform-api` | `src/repoLayout.ts` | creates the repos; finds an existing app's layout |
| `launchpad-dotnet-app-template`, `launchpad-app-infra-template` | the whole repos | the code and Terraform halves (for `single`, the infra template goes into `infrastructure/`) |

Design history: [archive/evolution/07-phase2-plan.md](../archive/evolution/07-phase2-plan.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "A repo named … already exists and isn't a Launchpad app" | choose another app name, or `repoLayout: split` |
| "earlier scaffold used the … repo layout" | a resumed scaffold keeps its layout: pass the same `repoLayout`, or decommission first |
| A push to `infrastructure/` started a build | the app's build caller predates v0.10.0 (no path filter): bump the app |
| Tools say `{app}-src` not found for a single-repo app | `{app}/infrastructure/main.tf` is missing, so the app looks split: restore it from the template |
