# Jobs: following long operations

> **In one sentence:** long platform operations return a job id at once;
> `get_job` shows their progress and result, and `get_job_activity` (the
> portal's Jobs page) shows live what they're doing: pipeline steps and
> logs, and the rollout in the cluster.

## Executive summary

Scaffolding an app, deploying, creating, promoting or destroying an
environment, changing resources or settings, and decommissioning all take
minutes, longer than most MCP clients wait for a reply. So each returns a
**job id** immediately and keeps working in the background. `get_job` shows
the job's status (running, succeeded, failed), the steps so far, links to
the pipeline runs it started (Azure DevOps or GitHub Actions, wherever the
app's pipelines are), and the result or error. Jobs are kept in the API's
memory: a restart forgets the tracking, not the work, and
`get_service_status` always shows the outcome. One scaffold or decommission
runs per app at a time.

`get_job_activity` adds, for each run, its jobs and steps (done / running /
waiting, with timings) and the last lines of each job's log, and for
operations on an environment, its ArgoCD sync/health, pods (ready, waiting
reason such as `ImagePullBackOff`, restarts, image) and recent Kubernetes
events. The portal's **Jobs** page shows this under **Activity**, refreshed
every 5 seconds while the job runs. Nothing is stored: it's read live from
Azure DevOps or GitHub and the cluster.

## Workflow

```mermaid
sequenceDiagram
  participant C as MCP client or portal
  participant API as platform-api
  participant P as Azure DevOps or GitHub Actions
  C->>API: scaffold_service / create_environment / ...
  API-->>C: jobId
  API->>P: run the app's pipeline(s)
  loop until done
    C->>API: get_job (jobId)
    API-->>C: status, steps, run links
    C->>API: get_job_activity (jobId)
    API->>P: run, jobs, steps, logs
    API->>API: ArgoCD Application, pods, events (read-only)
    API-->>C: live detail
  end
```

## Run it

`get_job {"jobId":"…"}`; `get_job {}` lists recent jobs, `get_job {"appName":"x"}`
an app's. `get_job_activity {"jobId":"…","logLines":80}` for the live detail,
or portal → **Jobs** → click a job.

## Automated vs manual

Automated.

## Where things live

| What | Where |
|---|---|
| Jobs | `launchpad-platform-api/src/jobs.ts` |
| Live detail | `src/activity.ts`; Azure DevOps runs `src/azureDevOps/activity.ts`; portal `portal/src/Activity.tsx` |
| Cluster read access | ClusterRole `platform-api-rollout-read` (`cluster/platform-api.tf`) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| GitHub: "GitHub shows this job's log once the job finishes" | normal: GitHub serves a job's log only after it finishes (ledger 56); the steps update live meanwhile |
| Azure DevOps: a run sits "waiting" | the free tier runs one job at a time, or another run holds the environment's lock |
| No cluster section | not an environment operation, or the API isn't in the cluster |
| "No live detail (the API restarted…)" | jobs are in memory; follow the run links, or `get_service_status` |
| "already has a running … job" | one scaffold or decommission per app at a time |
