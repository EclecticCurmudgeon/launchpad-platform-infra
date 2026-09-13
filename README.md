# launchpad-platform-infra

Everything the Launchpad platform team owns that isn't runtime application
code, in one repo with three subfolders. This repo used to be three
separate repos (cluster bootstrap, Terraform modules, Helm chart) —
collapsed into one because none of the three has an independent release
cadence yet at demo scale. Tag the whole repo as a unit (`v0.1.0`, `v0.2.0`,
...) and consumers pin a tag to get modules + chart together.

**Full documentation lives in [`docs/`](./docs/README.md)** — start there
for prerequisites, step-by-step apply/verify instructions, the `values.yaml`
schema, module inputs/outputs, and troubleshooting for each piece.

**Actually running the demo? Go straight to [`docs/runbook.md`](./docs/runbook.md)** — the full ordered sequence across all five Launchpad repos, from applying this cluster through the live third-app demo.

## Subfolders

- **`cluster/`** — Terraform that stands up the demo platform itself. See
  [`docs/cluster.md`](./docs/cluster.md).
- **`modules/`** — Shared Terraform modules (`storage/`, `keyvault/`) called
  from each app's infra repo. See [`docs/modules.md`](./docs/modules.md).
- **`chart/`** — The one generic, shared Helm chart every app deploys with.
  See [`docs/chart.md`](./docs/chart.md).

## Build order (see the plan doc for the full sequence)

1. Apply `cluster/` — this creates the AKS cluster and ACR everything else needs.
2. Finish `modules/` and `chart/`, then tag the repo (`git tag v0.1.0 && git push --tags`).
3. Publish the chart to ACR as an OCI artifact.

## What's deliberately NOT here

Application source, application Terraform, and the GitOps manifests each
live in their own repos (`launchpad-dotnet-app-template`,
`launchpad-app-infra-template`, `launchpad-gitops`) — that separation is the
actual thing this project exists to demonstrate, so it isn't collapsed into
this repo even though it easily could be.
