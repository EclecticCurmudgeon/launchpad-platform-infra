# Publish the shared chart

> **In one sentence:** bump the chart's version and push to main; a workflow
> publishes it to ACR, where every app environment pulls it from.

## Executive summary

Every app environment is deployed by ArgoCD from one shared Helm chart,
`launchpad-app-chart`, stored in ACR as an OCI artifact. **Publish Chart**
runs whenever `chart/` changes on `main`: it lints the chart and publishes
the version written in `chart/Chart.yaml`, unless that version already exists
(published versions are never overwritten). Apps move to a new chart version
when `app_chart_version` (`cluster/variables.tf`) and `APP_CHART_VERSION`
(`tools/render-values/render.mjs`) are raised together: each environment's
`application.yaml` in `launchpad-gitops` pins its chart version
(`targetRevision`), so new environments get the new version and existing ones
keep theirs until their `application.yaml` is re-rendered.

## How it works

```mermaid
flowchart LR
  A[edit chart/,<br/>bump its version] --> B[push to main:<br/>Publish Chart]
  B --> C{version already<br/>in ACR?}
  C -- no --> D[package and push<br/>oci://acr/helm]
  C -- yes --> E[skip]
  D --> F[raise app_chart_version:<br/>new environments use it]
```

1. **You change `chart/`** and raise `version` in `chart/Chart.yaml`.
2. **On `main`, Publish Chart lints it** and publishes that version to ACR,
   unless it already exists (published versions never change).
3. **Apps move when you choose**: raise `app_chart_version`
   (`cluster/variables.tf`) and `APP_CHART_VERSION`
   (`tools/render-values/render.mjs`) together, then apply the cluster.
4. **New environments get the new version**; existing ones keep the version
   pinned in their `application.yaml` until it is re-rendered (their next
   create-environment).

## Run it

```fish
# after editing chart/ and bumping chart/Chart.yaml version:
cd ~/code/launchpad/launchpad-platform-infra; and git push
az acr repository show-tags -n launchpadacrk3ms0a --repository helm/launchpad-app-chart -o tsv
```

## Automated vs manual

Publishing is automated. Rolling a new version out to apps is a deliberate
one-line change (`app_chart_version` in `cluster/variables.tf`) plus
[cluster apply](./cluster-apply.md).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `chart/` | the shared app chart |
| | `.github/workflows/publish-chart.yml` | lint and publish |
| | `cluster/variables.tf` (`app_chart_version`), `tools/render-values/render.mjs` (`APP_CHART_VERSION`) | which version new environments use |
| `launchpad-gitops` | `applications/{app}/{env}/application.yaml` (`targetRevision`) | each environment's pinned chart version |
| ACR | `oci://<acr>/helm/launchpad-app-chart` | published versions |

Reference: [`../chart.md`](../chart.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Run says "already in ACR" | bump `version` in `chart/Chart.yaml` |
| `helm lint` fails | fix the template; nothing was published |
| `unauthorized` on push | the token comes from `az acr login --expose-token`; check the CI identity still has Contributor |
