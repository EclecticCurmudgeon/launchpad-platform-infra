# Update an app (change its resource types)

> **In one sentence:** change the resource list in an app's
> `descriptor.yaml` (by hand or with `update_service`) and each environment
> gains the new resources when that build reaches it, while removed ones are
> deleted only when you confirm it, per environment.

## Executive summary

An app's Azure resource types (`storage`, `keyvault`, `sql`, `servicebus`,
`redis`) are listed in `descriptor.yaml` in its code repo (`{app}-src`, or `{app}`
in the single layout), so they travel with the code. Adding one is automatic: `ci` gets it on the push that
adds it, and every other environment when that build is promoted to it. The
resource is always created **before** the code that needs it is deployed.
Removing one never happens by itself: the environment keeps it as **pending
removal** until you confirm, and the platform deletes it (with its data)
only once that environment is healthy on code that no longer uses it.

## How it works

```mermaid
flowchart LR
  A[descriptor.yaml<br/>resources changed] --> B[build pipeline]
  B --> C[create-environment ci:<br/>add new resources first]
  C --> D[deploy the new code]
  C --> E[removed types kept as<br/>pending removal]
  E --> F[you confirm:<br/>resource and data deleted]
```

1. **The list changes** in `descriptor.yaml`: you commit it, or call
   `update_service` (or **Change resources** in the portal), which commits
   it for you.
2. **The build notices** that this commit's list differs from what `ci` has
   and hands the deploy to create-environment ci.
3. **New resources are created first**, then the new code is deployed, so
   code never starts without what it needs.
4. **Removed types are kept**, marked `pendingRemoval` in the environment's
   `instance.yaml`.
5. **You confirm a removal** per environment (`update_service` with
   `confirmRemove`). platform-api checks the environment is Synced and
   Healthy on code that no longer needs it, then create-environment deletes
   the resource and its data.
6. **Other environments follow when you promote** a build to them, with the
   same rules.

<details><summary>Detailed flow</summary>

```mermaid
flowchart TD
  A[descriptor.yaml changed<br/>commit, or update_service resources] --> B[the app's build pipeline]
  B --> C{ci's resources change?}
  C -- no --> D[deploy image to ci]
  C -- yes --> E[create-environment ci<br/>add new resources, then deploy]
  E --> F{anything removed?}
  F -- yes --> G[ci: pendingRemoval, resource kept]
  G --> H[update_service env=ci confirmRemove<br/>API checks Synced + Healthy]
  H --> I[create-environment ci confirm_remove<br/>resource and data deleted]
  P[promote ci to qa] --> Q{qa's resources change?}
  Q -- no --> R[image tag copied]
  Q -- yes --> S[create-environment qa<br/>same rules as ci]
```

</details>

## Run it

In the portal: **Apps → Change resources** on the app. The form opens with
its current resource types ticked; tick to add, untick to remove, **Run**.

Over MCP (any client, see [connect an MCP client](./connect-mcp-client.md)):

```text
update_service { "appName": "orders-service", "resources": ["storage", "keyvault", "redis"] }
get_job        { "jobId": "<from the reply>" }
promote        { "appName": "orders-service", "from": "ci", "to": "qa" }
```

To remove a type: send the full list without it. Each environment then
shows it under `pendingRemoval` (`get_service_status`). When ready, per
environment:

```text
update_service { "appName": "orders-service", "env": "ci", "confirmRemove": ["redis"] }
```

Or edit `descriptor.yaml` in the code repo and push; the effect is the same
as `update_service resources`.

## Rules

* **Additions first.** Terraform creates the resource (and for SQL, the
  database user), then the new image is deployed with its connection
  settings (`docs/resources.md`).
* **Removals only when confirmed**, one environment at a time, only types
  already pending, and only while the environment is Synced/Healthy on its
  current image. The data is gone (no backups in this POC). The workflow
  refuses a removal combined with a new image.
* **Promotion carries resource changes.** The image's own commit decides
  what the target environment should have. The promote pipeline run by hand
  (`{app}-promote` / **Promote**) refuses when the resources differ; use the
  portal or MCP `promote` (decision U3).
* Destroying an environment or decommissioning the app removes its whole
  resource group regardless (`prevent_deletion_if_contains_resources =
  false`).

## Automated vs manual

Automated. On Azure DevOps the build queues `{app}-create-environment` with
its own token. On GitHub Actions the build dispatches **Create environment**
through the `launchpad-env-dispatcher` GitHub App
([prerequisite P10](../prerequisites.md#p10-github-app-launchpad-env-dispatcher-phase-4b));
without it a descriptor change to `ci`'s resources fails the build with a
pointer to P10, and `ci` stays as it was. Confirming a removal is manual by
design.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| App code repo | `descriptor.yaml` | the desired resource types, at each commit |
| `launchpad-platform-api` | `src/environments.ts` (`updateService`, `promote`), `src/resourceChanges.ts`, `src/argocd.ts` | commits the descriptor, compares lists, checks health before a removal |
| `launchpad-platform-infra` | `pipelines/templates/build-and-deploy.yml`, `.github/workflows/wf-build-and-deploy.yml` (step "Compare descriptor with ci") | hands a resource change from the build to create-environment |
| | `pipelines/templates/create-environment.yml`, `.github/workflows/wf-create-environment.yml` (step "Decide resources") | decides add, keep and remove |
| | `modules/app-environment/` | creates or deletes the resources |
| | `cluster/platform-api.tf` (Role `platform-api-read-applications`) | lets platform-api read ArgoCD health |
| `launchpad-gitops` | `applications/{app}/{env}/instance.yaml` (`resources`, `pendingRemoval`) | what each environment has now |

## Troubleshooting

| Symptom | Fix |
|---|---|
| GitHub: build fails "no ENV_DISPATCHER_APP_ID" | Do P10, then `update_service` once for that app (it sets the app up), or run `create_environment` for ci |
| `confirmRemove`: "isn't Synced and Healthy" | Wait for the rollout (`get_service_status`), then retry |
| `confirmRemove`: "Nothing to confirm for X" | X isn't pending in that environment (already removed, or still wanted) |
| Promote pipeline by hand: "resources differ" | Use the portal or MCP `promote` |
| GitHub: `update_service` job: dispatcher "has no installation" | The App isn't installed on your account; P10 step 4 |
