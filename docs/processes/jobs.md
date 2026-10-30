# Jobs: following long operations

> **In one sentence:** long platform operations return a job id at once;
> `get_job` shows their progress, workflow runs and result.

## Executive summary

Scaffolding an app, creating, promoting or destroying an environment and
decommissioning all take minutes, longer than most MCP clients wait for a
reply. So each returns a **job id** immediately and keeps working in the
background. `get_job` shows the job's status (running, succeeded, failed),
the steps so far, links to the GitHub workflow runs it started, and the
result or error. Jobs are kept in the API's memory: a restart forgets the
tracking, but not the work, and `get_service_status` always shows the outcome.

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
  end
```

## Run it

`get_job {"jobId":"…"}`; `get_job {}` lists recent jobs, `get_job {"appName":"x"}`
an app's.

## Automated vs manual

Automated.

## Where things live

`launchpad-platform-api/src/jobs.ts`; decision J1 in
[`../architecture/10-phase3-plan.md`](../architecture/10-phase3-plan.md).
