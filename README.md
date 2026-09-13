# launchpad-platform-infra

Everything the Launchpad platform team owns that isn't runtime application code,
in one repo with three subfolders. This repo used to be three separate repos
(cluster bootstrap, Terraform modules, Helm chart) — collapsed into one because
none of the three has an independent release cadence yet at demo scale. Tag the
whole repo as a unit (`v0.1.0`, `v0.2.0`, ...) and consumers pin a tag to get
modules + chart together.

## Subfolders

- **`cluster/`** — Terraform that stands up the demo platform itself: a resource
  group, a small AKS cluster, and an ACR, plus the AKS managed add-on for the
  Secrets Store CSI Driver + Azure Key Vault provider, plus a Helm-installed
  ArgoCD. Applied once, by hand, before anything else in this project. See
  `cluster/README.md`.
- **`modules/`** — Shared Terraform modules (`storage/`, `keyvault/`) that each
  generated app's `launchpad-app-infra-template` repo calls, conditionally,
  based on that app's `descriptor.yaml`.
- **`chart/`** — The one generic, shared Helm chart every app deploys with,
  built on the component-list pattern (one Deployment/Service pair per entry
  in `values.components[]`) plus an `extraManifests` escape hatch. Published
  to the ACR created by `cluster/` as an OCI chart on tag.

## Build order (see the plan doc for the full sequence)

1. Apply `cluster/` — this creates the AKS cluster and ACR everything else needs.
2. Finish `modules/` and `chart/`, then tag the repo (`git tag v0.1.0 && git push --tags`).
3. Publish the chart to ACR as an OCI artifact (see `chart/README.md`).

## What's deliberately NOT here

Application source, application Terraform, and the GitOps manifests each live
in their own repos (`launchpad-dotnet-app-template`, `launchpad-app-infra-template`,
`launchpad-gitops`) — that separation is the actual thing this project exists
to demonstrate, so it isn't collapsed into this repo even though it easily
could be.
