# Pattern: an MCP/API platform service and its tooling

> **In one sentence:** one small service exposes a workload's operations as
> MCP tools that agents call, a portal builds forms from the same tools for
> people, and every operation hands the real work to pipelines and Git, so
> the same pattern can front any workload (apps here; databases, data
> pipelines, tenants or ML models elsewhere).

## Summary

You have a workload that people repeatedly ask a platform team to do things
to: create one, change it, promote it, delete it. This pattern turns those
requests into **tools**: named operations with a validated input, a written
description and a guard rail. The tools live in one service. Agents (Claude
Code, any MCP client) call them over MCP with a machine token; people use a
portal whose forms are generated from the tool definitions; a chat tab lets
a model draft a call that a person then runs. There is **one implementation
per operation**, whichever way it's called.

The service is an orchestrator, not a worker. It checks the request, then
dispatches a pipeline, commits to a GitOps repo or calls a cloud API, and
tracks the work as a **job** the caller can follow. Because the durable
state lives in those systems (pipeline runs, Terraform state, Git), every
operation is written to be **re-runnable**, and the service itself stays
simple and stateless enough to restart at any time.

Launchpad's `launchpad-platform-api` is the worked example: 17 tools that
scaffold, deploy, promote, configure and decommission apps.

## How it works

```mermaid
flowchart LR
  subgraph callers[Callers]
    AG[Agent or MCP client<br/>machine token]
    PO[Portal forms<br/>signed-in user]
    CH[Chat: model drafts,<br/>user clicks Run]
  end
  subgraph svc[Platform service]
    AU[verify token,<br/>check caller]
    TO[tool: validate input,<br/>guard rails]
    JO[job: steps,<br/>runs, result]
  end
  subgraph work[Where the work happens]
    PI[pipelines<br/>Terraform]
    GI[GitOps repo<br/>ArgoCD]
    CL[cloud and<br/>cluster APIs]
  end
  AG --> AU
  PO --> AU
  CH --> PO
  AU --> TO --> JO
  JO --> PI
  JO --> GI
  JO --> CL
```

1. **A caller asks.** An agent sends `tools/call create_environment` with a
   token for a registered caller app. A person fills in the portal's form
   for the same tool, or accepts a draft the chat model proposed.
2. **The service checks who's asking.** Every request carries an Entra
   token; the service verifies it and checks the caller against allow
   lists (machine client ids, or user and group ids for the portal).
3. **The tool checks the request.** The input schema rejects bad shapes;
   cheap rule checks (name rules, "does this app exist", typed
   confirmation for anything destructive) fail immediately with a message
   saying what to do.
4. **Long work becomes a job.** The tool returns a job id at once and runs
   the steps in the background: dispatch a pipeline, wait for it, commit to
   Git, read back the result.
5. **The real systems do the work.** Pipelines run Terraform with their own
   identity; ArgoCD deploys what Git says; nothing is changed by hand.
6. **The caller follows it.** `get_job` and `get_job_activity` (or the
   portal's Jobs page) show steps, links to pipeline runs, live deployment
   health and the result or error.

## Repos and files involved (Launchpad)

| Repo | Files | Role in the pattern |
|---|---|---|
| `launchpad-platform-api` | `src/http/app.ts`, `src/mcp/server.ts`, `src/mcp/tools/*.ts` | the service: one port, `/mcp`, `/portal/`, chat API; tools registered per group |
| | `src/auth/entraAuth.ts`, `src/auth/authorize.ts` | verify tokens; pure "may this caller use it" decision |
| | `src/orchestrator.ts`, `src/environments.ts`, `src/decommission.ts`, … | operations: plain async functions, no MCP imports |
| | `src/jobs.ts`, `src/activity.ts` | job registry; live activity (pipeline runs, ArgoCD, pods) |
| | `src/github/`, `src/azureDevOps/`, `src/azure/`, `src/cluster.ts`, `src/argocd.ts` | backend clients, one per system |
| | `portal/` | React portal that builds forms from `tools/list` |
| | `src/chat/` | chat tab: the model drafts tool calls, never runs them |
| | `src/config.ts` | every setting validated at startup; secrets from Key Vault |
| | `docs/mcp-api/`, `scripts/gen-tool-docs.ts` | how the service works; generated tool reference |
| | `skills/mcp-service/` | the code recipe and starter templates, project-independent |
| | `.github/workflows/ci.yml`, `build-deploy.yml`, `security.yml`, `Dockerfile` | tests, image build and GitOps deploy, scans |
| `launchpad-platform-infra` | `cluster/entra-apps.tf`, `cluster/portal.tf`, `cluster/identity.tf` | Entra apps: the API (resource), the agent caller, the portal (delegated scope), the service's own identity |
| | `cluster/platform-api.tf` | namespace, service account with workload identity, ConfigMap of settings, RBAC, the ArgoCD Application |
| | `cluster/chat.tf` | chat storage (the only data the service keeps) |
| | `scripts/get-caller-token.sh`, `scripts/add-platform-admin.sh`, `scripts/allow-my-ip.sh` | tooling: mint an agent token, grant a person access, open the edge to your IP |
| `launchpad-gitops` | `platform/platform-api/` | Deployment, Service, Ingress and image tag ArgoCD deploys |

## The building blocks

Each block is a rule, the reason for it, and where Launchpad does it.

### 1. One service, three front doors, one implementation

Agents use MCP; people use a portal; a chat can draft for people. All three
end in the same tool call, so there is no second implementation to drift.
The portal reads the tool list and renders a form per input schema, so a
new tool gets a form with no portal work.
*Launchpad:* `portal/` builds forms from `tools/list`; `src/chat/tools.ts`
offers the same tools to the model (except `set_secret`).

### 2. Tools are thin; operations hold the logic

A tool handler validates input and calls one operation function. The
operation calls backend clients. Operations never import MCP code, so the
same function serves MCP, chat and tests.
*Launchpad:* [architecture](../../../launchpad-platform-api/docs/mcp-api/architecture.md#the-parts).

### 3. The service orchestrates; pipelines and Git do the work

The service doesn't run Terraform or `kubectl apply` itself. It dispatches
the workload's pipeline or commits to the GitOps repo, so every change has
a pipeline run or a commit behind it, uses the pipeline's identity, and can
be re-run by hand when the service is down.
*Launchpad:* `create_environment` runs `{app}-create-environment`
(Azure DevOps) or **Create environment** (GitHub); `deploy` commits an image
tag to `launchpad-gitops`.

### 4. Long operations are jobs, and every operation is re-runnable

Return a job id immediately; follow with `get_job`. Keep jobs in memory and
make operations detect what already exists and continue, so a restart (or a
failure halfway) is fixed by running the same call again. No workflow
engine needed at this scale.
*Launchpad:* `src/jobs.ts`; `scaffold_service` resumes for the same name;
every decommission step is idempotent.

### 5. Guard rails live in the tools

* Cheap checks run before the job starts, so mistakes fail fast.
* Destructive tools are a dry run by default or need a typed confirmation
  equal to the target's name; never a single boolean.
* Operations that change a whole target (create, decommission) don't
  overlap with anything else on it; per-environment pipeline runs are
  serialized by the pipeline system's lock.
* Reserved names are refused (`launchpad*`).
* Secrets go in, never come out: `set_secret` returns a confirmation only.
* The chat model never executes anything; each draft waits for a click.

*Launchpad:* `decommission_service` (`dryRun`, `confirm`), `src/jobs.ts`
(`APP_WIDE`), `src/naming.ts`.

### 6. Identity, not stored keys

| Who | How they prove it | Launchpad |
|---|---|---|
| Agents | client-credentials token for a caller app, on an allow list | `launchpad-agent-caller`, `PLATFORM_API_ALLOWED_CLIENTS` |
| People | sign in through a proxy to the portal app; delegated scope; user or group on an allow list | oauth2-proxy, `launchpad-portal`, scope `Platform.Operate`, platform admins group |
| The service itself | workload identity in the cluster (no client secret) | `launchpad-orchestrator`, `cluster/platform-api.tf` |
| Writes to Git | short-lived GitHub App tokens | `launchpad-gitops-writer`, `launchpad-module-reader` |

Every request is authenticated, not just the first. Long-lived secrets are
kept to what can't be avoided and live in Key Vault, seeded by script.

### 7. Hosted like any other workload

Terraform owns the identity and cluster pieces (namespace, service account,
ConfigMap, Entra apps, RBAC); GitOps owns the workload (Deployment, image
tag); CI builds the image and commits the tag. Settings come from a
Terraform-written ConfigMap, secrets from Key Vault at startup, and
`/healthz` is the only open route.
*Launchpad:* [deploy platform-api](../processes/platform-api-deploy.md),
[hosting](../platform-api-hosting.md).

### 8. Tooling around it

| Tool | What it's for | Launchpad |
|---|---|---|
| Token script | an agent or a person gets a 1-hour token without handling the secret | `scripts/get-caller-token.sh` |
| Access script | add a person to the group the API allows | `scripts/add-platform-admin.sh` |
| Generated tool reference | always matches the code; a test fails if stale | `npm run docs:tools` → `docs/mcp-api/tools.md` |
| Contract and auth tests | every tool listed, invalid inputs refused, tokens checked, with no network | `src/mcp/*.test.ts`, `src/auth/*.test.ts` |
| Local run against a branch | test unreleased changes end to end with real pipelines | [local dev](../../../launchpad-platform-api/docs/local-dev.md) (`TEMPLATE_REF=develop`) |
| MCP by hand | `initialize`, keep `mcp-session-id`, `tools/call` | [connect an MCP client](../processes/connect-mcp-client.md) |
| Security checks | secret scan, dependency and image scans on every push | `.github/workflows/security.yml` |

## Duplicating it for another workload

Example: a "data platform" service that provisions databases for teams.

1. **List the operations people ask for**, as verbs on one noun:
   `create_database`, `resize_database`, `grant_access`, `get_database`,
   `delete_database`. Keep each one something a pipeline or a Git commit
   can do.
2. **Make the work automatable first.** Each operation needs a pipeline
   (or GitOps change) that runs without the service: a Terraform root per
   database, a pipeline per operation. The [app Terraform
   pattern](./terraform/app-shared-module.md) is the model: state per instance, one
   module call, a pinned module release.
3. **Start the service from the skill.** Copy
   `launchpad-platform-api/skills/mcp-service/templates/`, follow
   [`SKILL.md`](../../../launchpad-platform-api/skills/mcp-service/SKILL.md):
   config, auth, operations, tools, jobs, tests.
4. **Write each operation** as: cheap checks → `startJob` → dispatch the
   pipeline → wait → read back. Make it re-runnable.
5. **Add the guard rails**: typed confirm on `delete_database`, one job per
   database at a time, reserved names refused.
6. **Register the identities** in Terraform: an Entra app for the API
   (resource), a caller app for agents, a portal app with a delegated
   scope if people use it, and a workload identity for the service.
7. **Host it** the way block 7 says: Terraform for identity and cluster
   pieces, GitOps for the Deployment, CI for the image.
8. **Add the tooling**: a token script, an access script, the generated
   tool reference, contract tests.
9. **Optional:** the portal (forms from `tools/list`) and chat (drafts
   only) come almost for free once the tools exist.

**Keep:** one implementation per operation, the service as orchestrator,
jobs and re-runnable operations, typed confirmations, identity over keys,
generated docs. **Change freely:** the backends, the pipeline system, the
front ends you need, the noun.

## When not to use it

* The operations are rare and a runbook is enough.
* The work can't be automated end to end yet: automate it first; the
  service is only a front door.
* You need a durable multi-day workflow with human approvals between steps:
  put that in the pipeline system (environments, approvals) or a workflow
  engine; the service still starts and tracks it.

## Lessons from Launchpad

* A new federated credential isn't usable for up to a minute: wait before
  triggering the pipeline it signs in ([scaffold notes](../../../launchpad-platform-api/docs/scaffold.md)).
* Creating a repo from a template returns before the files exist: poll
  before the first write (same page).
* Jobs in memory are fine only because operations are re-runnable; test
  the "run it again" path, not just the happy path.
* Concurrent operations on one target corrupt each other: one job per
  target (handoff ledger 85).
* Keep the tool descriptions written for an agent reading them cold; they
  are the agent's only documentation.
