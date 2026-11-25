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

## How it works

```mermaid
flowchart LR
  A[portal Logs or<br/>get_app_logs] --> B[platform-api]
  B -->|read-only| C[Kubernetes API:<br/>pods and their logs]
  C --> B --> A
```

1. **You open an environment's Logs** in the portal (Apps → Details →
   Logs) or call `get_app_logs`.
2. **platform-api reads the environment's pods** from Kubernetes, with a
   read-only role: status, restarts, last stop reason, recent output.
3. **Tick "crashed container"** to read the previous container's output,
   usually why a pod keeps restarting.
4. Nothing is stored: you see what the cluster still keeps (a few MB per
   container, gone when the pod is replaced).

## Run it

Portal: Apps → **Details** → Logs (Refresh to update). MCP:
`get_app_logs {"appName":"orders-service","env":"ci","lines":200}`; add
`"previous": true` for the crashed container.

## Automated vs manual

Automated. History beyond what the cluster keeps would need Azure Container
Insights (paid, not set up).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/appLogs.ts` | reads pods and logs |
| | `portal/src/EnvironmentPanel.tsx` | the Logs tab |
| `launchpad-platform-infra` | `cluster/platform-api.tf` (ClusterRole `platform-api-rollout-read`: `pods/log` get) | read-only access |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "No previous container" | It hasn't restarted |
| Empty output | The app writes nothing to stdout/stderr, or just started |
| Forbidden | Apply Cluster hasn't granted `pods/log` yet |
