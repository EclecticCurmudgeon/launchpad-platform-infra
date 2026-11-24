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

## How it works

```mermaid
flowchart LR
  A[decommission_service<br/>dry run] --> B{confirm =<br/>app name?}
  B -- no --> R[report only]
  B -- yes --> C[destroy every<br/>environment]
  C --> D[remove pipelines or<br/>federated credentials]
  D --> E[delete the repos]
```

1. **You run it with just the app name**: a dry run that lists the app's
   environments, repos, pipelines and credentials, and what each step would
   do.
2. **You run it again** with `dryRun: false` and `confirm` set to the app
   name. It becomes a job.
3. **Every environment is destroyed** with the app's destroy pipeline
   (deployment first, then Azure resources).
4. **The app's pipeline access is removed**: Azure DevOps pipelines and
   environments (through provision-pipelines destroy), or the GitHub repos'
   federated credentials.
5. **The repos are deleted** (`{app}-infra` then `{app}-src`, or `{app}`).
6. Every step skips what's already gone, so a failed run is fixed by
   running it again.

## Run it

Portal: **Decommission…** on the app (a dry run; then run it with
`dryRun` off and the name typed). MCP: `decommission_service {"appName":"x"}`,
then `{"appName":"x","dryRun":false,"confirm":"x"}`, then `get_job`.

## Automated vs manual

Automated. Deliberately left behind: ACR images `{app}-src:*` (platform-api
has no ACR credentials; delete with
`az acr repository delete -n <acr> --repository {app}-src --yes`) and the
emptied state blobs (a re-scaffold of the same name reuses them).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/decommission.ts`, `src/mcp/tools/decommissionService.ts` | discovery, dry run, the steps |
| | `docs/scaffold.md` | notes for developers (GitHub and Entra behaviour) |
| `launchpad-platform-infra` | `.github/workflows/provision-pipelines.yml` (`destroy`), `azure-devops/app/` | removes an Azure DevOps app's pipelines |
| App infra repo | `pipelines/destroy-environment.yaml`, `.github/workflows/destroy-environment.yml` | destroys each environment |
| `launchpad-gitops` | `applications/{app}/` | emptied as environments go |
| GitHub | `{app}-src`, `{app}-infra` or `{app}` | deleted last |

Left behind on purpose: the app's images in ACR and its emptied Terraform
state files (the job lists them).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Cannot decommission …" with a list of blockers | a repo wasn't made by `scaffold_service` (no `descriptor.yaml`, no environment callers), or the infra repo can't destroy; the message says which. Delete by hand if intended |
| "launchpad-* names belong to the platform" | by design |
| "already has a running … job" | one scaffold or decommission per app at a time; wait for it |
| Graph `409 Directory_ConcurrencyViolation` | transient; retried automatically, else re-run |
