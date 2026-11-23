# Jobs: following long operations

> **In one sentence:** long platform operations return a job id at once;
> `get_job` shows their progress and result, and `get_job_activity` (the
> portal's Jobs page) shows live what they're doing: GitHub steps and logs,
> and the rollout in the cluster.

## Executive summary

Scaffolding an app, creating, promoting or destroying an environment and
decommissioning all take minutes, longer than most MCP clients wait for a
reply. So each returns a **job id** immediately and keeps working in the
background. `get_job` shows the job's status (running, succeeded, failed),
the steps so far, links to the GitHub workflow runs it started, and the
result or error. Jobs are kept in the API's memory: a restart forgets the
tracking, but not the work, and `get_service_status` always shows the outcome.

**Live activity (Phase 7):** `get_job_activity` adds, for each GitHub run,
its jobs and steps (done / running / waiting, with timings) and the last
lines of each job's log, and for operations on an environment, that
environment's ArgoCD sync/health, its pods (ready, waiting reason such as
`ImagePullBackOff`, restarts, image) and recent Kubernetes events. The
portal's **Jobs** page shows this under **Activity** and refreshes it every
5 seconds while the job runs. Nothing is stored: it's read live from GitHub
(which keeps run logs 90 days, secrets masked) and the cluster.

## Workflow

```mermaid
sequenceDiagram
  participant C as MCP client
  participant API as platform-api
  participant GH as GitHub Actions
  C->>API: scaffold_service / create_environment / ...
  API-->>C: { jobId }
  API->>GH: dispatch workflow(s)
  loop until done
    C->>API: get_job { jobId }
    API-->>C: status, steps, run links
    C->>API: get_job_activity { jobId }
    API->>GH: run → jobs → steps, job logs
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

`launchpad-platform-api/src/jobs.ts`, `src/activity.ts` (live detail),
`portal/src/Activity.tsx`; read-only cluster access: ClusterRole
`platform-api-rollout-read` (`cluster/platform-api.tf`). Decisions J1 in
[`../architecture/10-phase3-plan.md`](../archive/v2-build/10-phase3-plan.md), L1/L2 in
[`../architecture/15-phase7-plan.md`](../archive/v2-build/15-phase7-plan.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "GitHub shows this job's log once the job finishes" | Normal: GitHub serves a job's log only after it finishes (verified; ledger 56). The steps update live meanwhile |
| No cluster section | Not an environment operation, or the API isn't in the cluster |
| "No live detail (the API restarted…)" | Jobs are in memory; follow the GitHub run links, or `get_service_status` |
