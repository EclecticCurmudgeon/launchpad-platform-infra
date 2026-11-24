# Environment settings (Kubernetes)

> **In one sentence:** change how an environment runs on Kubernetes
> (pods, CPU and memory, health probes, autoscaling, env vars) by editing
> one file or one portal form, and it's validated and rolled out in about a
> minute.

## Executive summary

Each environment can have its own Kubernetes settings in
`environments/{env}.k8s.yaml` in the infra repo (`{app}-infra`, or
`infrastructure/` in the single layout). Save the portal's **Settings** form
(Apps → an environment's **Details** → Settings) or call
`update_environment_settings`: platform-api commits the file and runs the
app's apply-settings pipeline (`{app}-apply-settings` on Azure DevOps,
**apply-settings** on GitHub Actions), which checks it against the cluster's
limits, re-renders the environment's deployment (no Terraform, no new image)
and commits it to `launchpad-gitops`; ArgoCD rolls it out. Committing the
file yourself applies it automatically on GitHub Actions; on Azure DevOps,
run `{app}-apply-settings` afterwards.
Anything you don't set uses the platform defaults, which include health
checks on `/healthz`. Settings belong to the environment: promoting a build
doesn't copy qa's settings to staging.

## How it works

```mermaid
flowchart LR
  A[Settings form,<br/>MCP or a commit] --> B[environments/env.k8s.yaml<br/>in the infra repo]
  B --> C[apply-settings pipeline:<br/>validate against limits]
  C --> D[re-render values.yaml<br/>in launchpad-gitops]
  D --> E[ArgoCD rolls out]
```

1. **You change settings** (replicas, CPU and memory, probes, autoscaling,
   environment variables) in the portal's **Settings** form, with
   `update_environment_settings`, or by editing the file yourself.
2. **The file is committed**: `environments/{env}.k8s.yaml` in the infra
   repo.
3. **The apply-settings pipeline runs**: platform-api starts it; on GitHub a
   push to the file also starts it. On Azure DevOps a hand-made commit needs
   `{app}-apply-settings` run by hand.
4. **It validates** the file against the cluster's limits and merges it
   with the platform defaults; a bad value fails the run with the reason.
5. **It re-renders** the environment's `values.yaml` in
   `launchpad-gitops`: no Terraform, no new image.
6. **ArgoCD rolls out** the change.

## Run it

Portal: **Apps → Details → Settings**, change, **Save and apply** (the job's
Activity shows the run). Or commit the file, e.g.
`orders-service-infra/environments/qa.k8s.yaml` (on Azure DevOps, then run
`{app}-apply-settings` with `env`):

```yaml
replicas: 2
resources:
  requests: { cpu: 100m, memory: 128Mi }
  limits:   { cpu: 500m, memory: 512Mi }
probes:
  readiness: { path: /healthz, periodSeconds: 10 }
  liveness:  { path: /healthz, initialDelaySeconds: 20 }
  startup:   { enabled: false }
autoscaling: { enabled: true, minReplicas: 1, maxReplicas: 3, cpuPercent: 70 }
env:
  - { name: FEATURE_X, value: "on" }
```

MCP: `get_environment_settings`, `update_environment_settings`.

| Setting | Allowed (POC cluster) | Default |
|---|---|---|
| `replicas` | 1-3 (ignored while autoscaling) | 1 |
| `resources` | up to 1 CPU / 1Gi per pod; requests <= limits | requests 50m / 64Mi, limits 250m / 256Mi |
| `probes.readiness` / `liveness` / `startup` | `path`, `port`, `initialDelaySeconds` (0-600), `periodSeconds` (1-300), `timeoutSeconds` (1-60), `failureThreshold` (1-60), or `enabled: false` | readiness + liveness on `/healthz` |
| `autoscaling` | `enabled`, `minReplicas`/`maxReplicas` 1-3, `cpuPercent` 10-95 | off |
| `env` | up to 30 plain `name`/`value` pairs; not the platform's own names (`KEYVAULT_URI`, `SQL_*`, `AZURE_*`, ...) | none |

Anything else (unknown keys, privileged options, extra Kubernetes objects)
is refused.

## Automated vs manual

Automated. Deciding the settings is yours.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| App infra repo (`{app}-infra`, or `{app}/infrastructure/`) | `environments/{env}.k8s.yaml` | the settings, one file per environment |
| | `pipelines/apply-settings.yaml`, `.github/workflows/apply-settings.yml` | the pipeline caller |
| `launchpad-platform-api` | `src/envSettings.ts` | validates the form input, commits the file, runs the pipeline |
| `launchpad-platform-infra` | `pipelines/templates/apply-environment-settings.yml`, `.github/workflows/wf-apply-environment-settings.yml` | shared steps |
| | `tools/render-values/settings.mjs` | limits, defaults and merge |
| | `chart/templates/_helpers.tpl` (`launchpad.probes`), `chart/templates/hpa.yaml` | how settings become probes and an autoscaler |
| `launchpad-gitops` | `applications/{app}/{env}/values.yaml` | the re-rendered deployment values |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Run fails "Kubernetes settings: …" | The message names the field and the allowed range; fix and save again |
| Pods stuck Pending after more replicas or memory | The 2-node cluster is full; lower the numbers (Details → Logs shows the pod state; Jobs → Activity shows events) |
| Pods restart repeatedly after adding a liveness probe | The path doesn't answer 200 in time: check it, raise `initialDelaySeconds`, or turn the probe off |
| Azure DevOps: committed the file, nothing happened | run `{app}-apply-settings` (or save through the portal) |
| GitHub: "predates platform v0.8.0" | `./scripts/bump-platform-ref.sh <current tag> --repo {app}-infra --push` |
