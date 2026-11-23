# Decommission a service

> **In one sentence:** one request removes everything a scaffold created,
> with a dry run first and a typed confirmation to delete.

## Executive summary

`decommission_service` is the reverse of scaffolding. Called with just the
app name it's a **dry run**: it lists what exists and what each step would
do. Called again with `dryRun: false` and `confirm` set to the app name, it
starts a [job](./jobs.md) that [destroys every environment](./destroy-environment.md)
(deployment, then Azure resources), removes the app's Azure DevOps pipelines
(Azure DevOps apps) or its federated credentials (GitHub apps), and finally
deletes its repos (two in the split layout, one in the single). Every step
skips what's already gone, so a failed run is fixed by running it again.

## Workflow

```mermaid
flowchart LR
  A[dry run: discover] --> B{confirm = appName?}
  B -- no --> R[report only]
  B -- yes --> C[1. destroy-environment for each env]
  C --> P[2. Azure DevOps: provision-pipelines destroy]
  P --> E[3. GitHub: delete the federated credentials]
  E --> F[4. delete app-infra, then app-src<br/>single layout: app]
```

## Run it

Portal: **Decommission…** on the app (a dry run; then run it with
`dryRun` off and the name typed). MCP: `decommission_service {"appName":"x"}`,
then `{"appName":"x","dryRun":false,"confirm":"x"}`, then `get_job`.

## Automated vs manual

Automated. Deliberately left behind: ACR images `{app}-src:*` (platform-api
has no ACR credentials; delete with
`az acr repository delete -n <acr> --repository {app}-src --yes`) and the
emptied state blobs (a re-scaffold of the same name reuses them).

## Where things live

| What | Where |
|---|---|
| API | `launchpad-platform-api/src/decommission.ts` |
| Pipelines removal (Azure DevOps) | `provision-pipelines.yml` with `destroy` ([provision pipelines](./provision-pipelines.md)) |
| Notes for developers | `launchpad-platform-api/docs/scaffold.md` |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Cannot decommission …" with a list of blockers | a repo wasn't made by `scaffold_service` (no `descriptor.yaml`, no environment callers), or the infra repo can't destroy; the message says which. Delete by hand if intended |
| "launchpad-* names belong to the platform" | by design |
| "already has a running … job" | one scaffold or decommission per app at a time; wait for it |
| Graph `409 Directory_ConcurrencyViolation` | transient; retried automatically, else re-run |
