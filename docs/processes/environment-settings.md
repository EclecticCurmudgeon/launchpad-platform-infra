# Environment settings (Kubernetes)

> **In one sentence:** change how an environment runs on Kubernetes
> (pods, CPU and memory, health probes, autoscaling, env vars) by editing
> one file or one portal form, and it's validated and rolled out in about a
> minute.

## Executive summary

Each environment can have its own Kubernetes settings in
`<app>-infra/environments/<env>.k8s.yaml`. Save the portal's **Settings**
form (Apps → an environment's **Details** → Settings) or commit that file,
and the infra repo's **apply-settings** workflow checks it against the
cluster's limits, re-renders the environment's deployment (no Terraform, no
new image) and commits it to `launchpad-gitops`; ArgoCD rolls it out.
Anything you don't set uses the platform defaults, which include health
checks on `/healthz`. Settings belong to the environment: promoting a build
doesn't copy qa's settings to staging.

## Workflow

```mermaid
flowchart LR
  F[Portal Settings form] -->|commits| K[app-infra/environments/env.k8s.yaml]
  C[You: git commit] --> K
  K -->|push to main| W[apply-settings workflow]
  W --> V{valid, within limits?}
  V -- no --> E[run fails with the reason]
  V -- yes --> R[re-render deployment values]
  R --> G[launchpad-gitops] --> A[ArgoCD rolls out]
```

## Run it

Portal: **Apps → Details → Settings**, change, **Save and apply** (the job's
Activity shows the run). Or commit, e.g. `orders-service-infra/environments/qa.k8s.yaml`:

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

Automated once the infra repo is on platform v0.8.0 (apply-settings
workflow). Deciding the settings is yours.

## Where things live

| What | Where |
|---|---|
| Settings file | `<app>-infra/environments/<env>.k8s.yaml` |
| Caller workflow | `<app>-infra/.github/workflows/apply-settings.yml` (push to the file, or run with an `env`) |
| Validation and merge | `launchpad-platform-infra/tools/render-values/settings.mjs` |
| Rendering (probes, autoscaler) | shared chart 0.4.0: `templates/_helpers.tpl` (`launchpad.probes`), `templates/hpa.yaml` |
| Reusable workflow | `wf-apply-environment-settings.yml` |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Run fails "Kubernetes settings: …" | The message names the field and the allowed range; fix and save again |
| Pods stuck Pending after more replicas or memory | The 2-node cluster is full; lower the numbers (Details → Logs shows the pod state; Jobs → Activity shows events) |
| Pods restart repeatedly after adding a liveness probe | The path doesn't answer 200 in time: check it, raise `initialDelaySeconds`, or turn the probe off |
| "predates platform v0.8.0" | `./scripts/bump-platform-ref.sh v0.8.0 --repo <app>-infra --push` |
