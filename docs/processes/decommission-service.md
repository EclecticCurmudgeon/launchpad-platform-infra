# Decommission a service

> **In one sentence:** one MCP call removes everything a scaffold created,
> with a dry run first and a typed confirmation to delete.

## Executive summary

`decommission_service` is the reverse of scaffolding. Called with just the
app name it's a **dry run**: it lists what exists and what would be removed.
Called again with `dryRun: false` and `confirm` set to the app name, it
starts a [job](./jobs.md) that [destroys every environment](./destroy-environment.md)
(deployment, then Azure resources), deletes the app's federated credentials
and finally its two repos. Every step skips what's already gone, so a failed
run is fixed by running it again.

## Workflow

```mermaid
flowchart LR
  A[dry run: discover] --> B{confirm = appName?}
  B -->|no| R[report only]
  B -->|yes| C[1. destroy-environment for each env]
  C --> E[2. delete 2 federated credentials]
  E --> F[3. delete app-infra, then app-src]
```

## Run it

Over MCP: `decommission_service {"appName":"x"}`, then
`{"appName":"x","dryRun":false,"confirm":"x"}`.

## Automated vs manual

Automated. Deliberately left behind: ACR images and the emptied state blobs
(namespaces are deleted with each environment since chart 0.3.0).

## Where things live

`launchpad-platform-api/src/decommission.ts`; details
`launchpad-platform-api/docs/scaffold.md` ("Decommissioning").

## Troubleshooting

| Symptom | Fix |
|---|---|
| Blocked: "wasn't made by scaffold_service" | the repo lacks the expected `descriptor.yaml` / environment workflows; delete by hand if intended |
| Graph `409 Directory_ConcurrencyViolation` | transient; retried automatically, else re-run |
