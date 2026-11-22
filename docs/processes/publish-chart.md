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

## Workflow

```mermaid
flowchart LR
  A[edit chart/ + bump Chart.yaml version] --> B[push to main]
  B --> C[Publish Chart: helm lint]
  C --> D{version already in ACR?}
  D -->|yes| E[skip]
  D -->|no| F[helm package + push oci://acr/helm]
  F --> G[set app_chart_version, Apply Cluster]
  G --> H[ArgoCD re-renders every app env]
```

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

## Where things live

`chart/`, `.github/workflows/publish-chart.yml`; reference
[`../chart.md`](../chart.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| Run says "already in ACR" | bump `version` in `chart/Chart.yaml` |
| `helm lint` fails | fix the template; nothing was published |
| `unauthorized` on push | the token comes from `az acr login --expose-token`; check the CI identity still has Contributor |
