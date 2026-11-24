# Processes

Each process has its own page: a one-sentence summary, an **executive
summary**, **how it works** (a high-level diagram and numbered steps in
plain words), how to run it, what's automated vs manual, the **repos and
files involved**, and troubleshooting. One-time manual steps are in
[**prerequisites**](../prerequisites.md). The service behind the portal and
MCP tools, as a reusable design: [MCP/API platform service
pattern](../patterns/mcp-platform-service.md).

## App processes

| Process | Trigger | Automated? |
|---|---|---|
| [Scaffold a service](./scaffold-service.md) | portal or MCP | yes |
| [Continuous deployment to ci](./continuous-deployment.md) | push to the app's code repo `main` | yes |
| [Deploy a version to ci](./deploy.md) | portal, MCP or the build pipeline | yes |
| [Create an environment](./create-environment.md) | portal, MCP or the pipeline | yes |
| [Promote a build](./promote.md) | portal, MCP or the pipeline | yes |
| [Update an app (resource types)](./update-an-app.md) | `update_service` or a descriptor commit | yes; removals need confirmation |
| [Environment settings (Kubernetes)](./environment-settings.md) | portal Settings form, MCP, or a commit | yes, validated |
| [Destroy an environment](./destroy-environment.md) | portal, MCP or the pipeline | yes (typed confirm) |
| [Decommission a service](./decommission-service.md) | portal or MCP | yes (dry run + confirm) |
| [Jobs: following long operations](./jobs.md) | `get_job` | yes |
| [App logs](./app-logs.md) | portal Details → Logs, `get_app_logs` | yes |
| [Cost view](./costs.md) | portal Apps page, `get_costs` | yes |
| [Choose where an app's pipelines run](./app-pipelines-default.md) | per app at scaffold | `pipelines`; platform default by variable |
| [Choose an app's repo layout](./app-repo-layout.md) | per app at scaffold | `repoLayout`; platform default by variable |

### Where an app's operations run

Every app chooses at scaffold **where its pipelines run** (`pipelines`:
`azure-devops`, the default, or `github`) and **its repo layout**
(`repoLayout`: `split`, the default, or `single`). The portal, MCP tools and
chat work the same either way; platform-api runs each operation wherever the
app's pipelines are. To run one by hand:

| Operation | Azure DevOps pipeline (project `grot-launchpad`) | GitHub Actions workflow | Lives in (split / single) |
|---|---|---|---|
| build and deploy to ci | `{app}-build` | **Build and deploy** (`build-push.yml`) | `{app}-src` / `{app}` |
| create or reconcile an environment | `{app}-create-environment` | **Create environment** (`create-environment.yml`) | `{app}-infra` / `{app}` (`infrastructure/`) |
| promote | `{app}-promote` | **Promote** (`promote.yml`) | same as above |
| apply Kubernetes settings | `{app}-apply-settings` | **apply-settings** (`apply-settings.yml`) | same as above |
| destroy an environment | `{app}-destroy-environment` | **Destroy environment** (`destroy-environment.yml`) | same as above |

Both run the same shared steps from the platform release the app pins:
Azure DevOps templates in `pipelines/templates/`, GitHub reusable workflows
`.github/workflows/wf-*.yml`. The app's container image is always
`{app}-src:<commit>` in ACR, in both layouts.

| | Azure DevOps | GitHub Actions |
|---|---|---|
| Azure sign-in | one service connection `launchpad-azure` for every app | a federated credential per app repo (created at scaffold) |
| Platform settings and secrets | variable groups `launchpad-platform`, `launchpad-platform-secrets` (Key Vault) | repo variables and secrets set at scaffold |
| One run per environment at a time | exclusive lock on environment `{app}-{env}` | `concurrency: env-{app}-{env}` |
| Terraform | 1.11.4 | 1.9.8 |
| Pipelines created by | [provision pipelines](./provision-pipelines.md) (Terraform), during scaffold | the template's workflow files |

## Platform processes

| Process | Trigger | Automated? |
|---|---|---|
| [Platform bootstrap](./platform-bootstrap.md) | you, once per subscription | yes, after prerequisites P0–P2 |
| [Cluster apply](./cluster-apply.md) | you (`gh workflow run`) | yes |
| [Release the platform (tag and pin)](./release-platform.md) | you, per release | scripted bump |
| [Provision Azure DevOps pipelines](./provision-pipelines.md) | scaffold (automatic) or you | Terraform via workflow |
| [Deploy platform-api](./platform-api-deploy.md) | push to `launchpad-platform-api` main | yes |
| [Publish the shared chart](./publish-chart.md) | push touching `chart/` on main | yes |
| [Seed platform secrets](./secret-seeding.md) | you, once per external value | yes, after creating the value |
| [Update the ingress allowlist](./ingress-allowlist.md) | you, when your IP changes | yes (one command) |
| [Access: kubectl and ArgoCD](./kubernetes-access.md) | you | sign-in only |
| [Platform admins](./platform-admins.md) | `add-platform-admin.sh` or the Entra group | yes, after P11 |
| [Portal](./portal.md) | browser, Entra sign-in | yes |
| [Chat (draft, then you run)](./chat.md) | portal Chat tab | yes, after P9; every operation needs your click |
| [Connect an MCP client](./connect-mcp-client.md) | you or an agent | token: one command |
| [Security checks](./security-checks.md) | every push/PR, weekly; every image build | yes |
| [Workflow lint](./workflow-lint.md) | push touching workflows/scripts | yes |

## Template for a new process page

```markdown
# <Process name>
> **In one sentence:** ...
## Executive summary          (3–5 sentences: what, why, outcome)
## How it works               (a high-level mermaid flow, 4–7 boxes, then
                              numbered steps in plain words; a detailed
                              diagram goes in a <details> block)
## Run it                     (exact commands, fish)
## Automated vs manual        (link prerequisites for anything manual)
## Repos and files involved   (table: Repo | Files | Role)
## Troubleshooting
```
