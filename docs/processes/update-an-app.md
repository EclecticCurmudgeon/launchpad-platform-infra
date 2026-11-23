# Update an app (change its resource types)

> **In one sentence:** change the resource list in an app's
> `descriptor.yaml` (by hand or with `update_service`) and each environment
> gains the new resources when that build reaches it, while removed ones are
> deleted only when you confirm it, per environment.

## Executive summary

An app's Azure resource types (`storage`, `keyvault`, `sql`, `servicebus`,
`redis`) are listed in `descriptor.yaml` in its `<app>-src` repo, so they
travel with the code. Adding one is automatic: `ci` gets it on the push that
adds it, and every other environment when that build is promoted to it. The
resource is always created **before** the code that needs it is deployed.
Removing one never happens by itself: the environment keeps it as **pending
removal** until you confirm, and the platform deletes it (with its data)
only once that environment is healthy on code that no longer uses it.

## Workflow

```mermaid
flowchart TD
  A[descriptor.yaml changed<br/>commit, or update_service resources] --> B[build-and-deploy in app-src]
  B --> C{ci's resources change?}
  C -- no --> D[deploy image to ci]
  C -- yes --> E[create-environment ci<br/>add new resources, then deploy]
  E --> F{anything removed?}
  F -- yes --> G[ci: pendingRemoval, resource kept]
  G --> H[update_service env=ci confirmRemove<br/>API checks Synced + Healthy]
  H --> I[create-environment ci confirm_remove<br/>resource and data deleted]
  P[promote ci → qa] --> Q{qa's resources change?}
  Q -- no --> R[image tag copied]
  Q -- yes --> S[create-environment qa<br/>same rules as ci]
```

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

Or edit `descriptor.yaml` in `<app>-src` and push; the effect is the same as
`update_service resources`.

## Rules

* **Additions first.** Terraform creates the resource (and for SQL, the
  database user), then the new image is deployed with its connection
  settings (`docs/resources.md`).
* **Removals only when confirmed**, one environment at a time, only types
  already pending, and only while the environment is Synced/Healthy on its
  current image. The data is gone (no backups in this POC). The workflow
  refuses a removal combined with a new image.
* **Promotion carries resource changes.** The image's own commit decides
  what the target environment should have. The GitHub **Promote** button
  (`promote.yml` in `<app>-infra`) refuses when the resources differ; use
  the MCP `promote` (decision U3).
* Destroying an environment or decommissioning the app removes its whole
  resource group regardless (`prevent_deletion_if_contains_resources =
  false`).

## Automated vs manual

Automated once [prerequisite P10](../prerequisites.md#p10-github-app-launchpad-env-dispatcher-phase-4b)
(the `launchpad-env-dispatcher` GitHub App) is done. Without it, a
descriptor change to `ci`'s resources fails the build with a pointer to
P10, and `ci` stays as it was. Confirming a removal is manual by design.

## Where things live

| What | Where |
|---|---|
| Desired types | `<app>-src/descriptor.yaml` (at the image's commit) |
| Applied types, pending removals | `launchpad-gitops/applications/<app>/<env>/instance.yaml` (`resources`, `pendingRemoval`) |
| Decide add/keep/remove | `wf-create-environment.yml` step "Decide resources" |
| Hand-off from the build | `wf-build-and-deploy.yml` step "Compare descriptor with ci" |
| API logic | `launchpad-platform-api/src/environments.ts` (`updateService`, `promote`), `src/resourceChanges.ts` |
| Health check | `src/argocd.ts`, reading Applications via the Kubernetes API (Role `platform-api-read-applications`, `cluster/platform-api.tf`) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Build fails: "no ENV_DISPATCHER_APP_ID" | Do P10, then `update_service` once for that app (it sets the app up), or run `create_environment` for ci |
| `confirmRemove`: "isn't Synced and Healthy" | Wait for the rollout (`get_service_status`), then retry |
| `confirmRemove`: "Nothing to confirm for X" | X isn't pending in that environment (already removed, or still wanted) |
| Promote button: "resources differ" | Use MCP `promote` |
| `update_service` job: dispatcher "has no installation" | The app isn't installed on your account; P10 step 4 |
