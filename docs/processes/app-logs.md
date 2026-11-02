# App logs

> **In one sentence:** see what an environment's app is printing right now,
> and what it printed before it last crashed, from the portal.

## Executive summary

Apps → an environment's **Details** → **Logs** shows, for each of the
environment's pods, its recent container output, whether it's ready, how
often it has restarted and why it last stopped. Tick "crashed container" to
see the output of the container that failed before the current one: usually
the fastest way to see why an app keeps restarting. It reads straight from
Kubernetes and stores nothing, so it costs nothing (decision G1): it shows
what the cluster keeps (the last few MB per container), and a pod's output
is gone once the pod is replaced (e.g. by a deploy).

## Workflow

```mermaid
flowchart LR
  P[Portal Logs / get_app_logs] --> A[platform-api]
  A -->|read-only pods/log| K[Kubernetes API]
  K --> A --> P
```

## Run it

Portal: Apps → **Details** → Logs (Refresh to update). MCP:
`get_app_logs {"appName":"orders-service","env":"ci","lines":200}`; add
`"previous": true` for the crashed container.

## Automated vs manual

Automated. History beyond what the cluster keeps would need Azure Container
Insights (paid, not set up).

## Where things live

`launchpad-platform-api/src/appLogs.ts`; read-only access: ClusterRole
`platform-api-rollout-read` (`cluster/platform-api.tf`, `pods/log` get).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "No previous container" | It hasn't restarted |
| Empty output | The app writes nothing to stdout/stderr, or just started |
| Forbidden | Apply Cluster hasn't granted `pods/log` yet |
