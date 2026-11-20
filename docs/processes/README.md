# Processes

Each independent process has its own page that opens with a one-sentence
summary, an **executive summary** (the elevator pitch) and a **workflow**
diagram, then how to run it, what's automated vs manual, where things live
and troubleshooting. One-time manual steps are collected in
[**prerequisites**](../prerequisites.md).

| Process | Trigger | Automated? |
|---|---|---|
| [Platform bootstrap](./platform-bootstrap.md) | you, once per subscription | yes, after prerequisites P0–P2 |
| [Cluster apply](./cluster-apply.md) | you (`gh workflow run`) | yes |
| [Update the ingress allowlist](./ingress-allowlist.md) | you, when your IP changes | yes (one command) |
| [Seed platform secrets](./secret-seeding.md) | you, once per external value | yes, after creating the value |
| [Access: kubectl and ArgoCD](./kubernetes-access.md) | you | sign-in only |
| [Connect an MCP client](./connect-mcp-client.md) | you or an agent | token: one command |
| [Scaffold a service](./scaffold-service.md) | MCP call | yes |
| [Decommission a service](./decommission-service.md) | MCP call | yes (dry run + confirm) |
| [Deploy platform-api](./platform-api-deploy.md) | push to `launchpad-platform-api` main | yes |
| [Workflow lint](./workflow-lint.md) | push touching workflows/scripts | yes |
| [Publish the shared chart](./publish-chart.md) | push touching `chart/` on main | yes |
| [Create an environment](./create-environment.md) | MCP call or Actions | yes |
| [Promote a build](./promote.md) | MCP call or Actions | yes |
| [Destroy an environment](./destroy-environment.md) | MCP call or Actions | yes (typed confirm) |
| [Continuous deployment to ci](./continuous-deployment.md) | push to `<app>-src` main | yes |
| [Update an app (resource types)](./update-an-app.md) | `update_service` or a descriptor commit | yes; removals need confirmation (P10) |
| [Portal](./portal.md) | browser, Entra sign-in | yes |
| [Deploy a version to ci](./deploy.md) | portal, MCP or Actions | yes |
| [Chat (draft, then you run)](./chat.md) | portal Chat tab | yes, after P9; every operation needs your click |
| [Environment settings (Kubernetes)](./environment-settings.md) | portal Settings form or a commit | yes, validated |
| [App logs](./app-logs.md) | portal Details → Logs, `get_app_logs` | yes |
| [Cost view](./costs.md) | portal Apps page, `get_costs` | yes |
| [Platform admins](./platform-admins.md) | `add-platform-admin.sh` or the Entra group | yes, after P11 |
| [Jobs: following long operations](./jobs.md) | `get_job` | yes |
| [Release the platform (tag and pin)](./release-platform.md) | you, per release | scripted bump |
| [Choose where apps' pipelines run (Azure DevOps or GitHub)](./app-pipelines-default.md) | you, per app at scaffold | `scaffold_service pipelines`; default by Terraform variable |
| [Choose an app's repo layout (one repo or two)](./app-repo-layout.md) | you, per app at scaffold | `scaffold_service repoLayout`; default by Terraform variable |
| [Provision Azure DevOps pipelines](./provision-pipelines.md) | you now; platform-api from A5 | Terraform via workflow |
| [Security checks (secrets, dependencies, Terraform, images)](./security-checks.md) | every push/PR, weekly; every image build | yes |



## Template for a new process page

```markdown
# <Process name>
> **In one sentence:** ...
## Executive summary   (3–5 sentences: what, why, outcome)
## Workflow            (mermaid diagram or numbered steps)
## Run it              (exact commands, fish)
## Automated vs manual (link prerequisites for anything manual)
## Where things live
## Troubleshooting
```
