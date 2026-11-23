# 15 — Phase 7 plan: live operation logs, tidy-ups, hardening, demo guide

**Status:** decisions accepted 2026-11-01, all as recommended (L1 GitHub +
cluster, L2 nothing stored, H1 apply-only-the-reviewed-plan, N1 chart-owned
namespace); `<app>-infra` kept (7.12). **Done and verified live 2026-11-01, release
v0.7.0.** 7.6 needed nothing: the old caller
secret was already gone (checked 2026-11-01). Locally verified: cluster
Terraform validates (imports, ClusterRole, chart 0.3.0), chart lints and
renders the Namespace, API typecheck + 26 tests (log-tail test new), portal
build, workflow hygiene.

## Executive summary

Four things. **(1) Live logs:** while an operation runs, the portal's Jobs
page shows what it's doing right now: each GitHub workflow job and step with
its status and timing, the log output of each job, and, for anything that
deploys, the environment's ArgoCD sync and its pods coming up (events such as
"pulling image", "started", "unhealthy"). The same view is an MCP tool, so
agents get it too. **(2) Tidy-ups:** the last hand-made Entra apps come under
Terraform, the old hand-made caller secret is deleted, and destroyed
environments stop leaving empty namespaces. **(3) Hardening:** Apply Cluster
only applies exactly the plan you reviewed; the SQL region restriction gets
documented steps to lift it. **(4)** The demo guide is rewritten for v2.

## Workflow (live logs)

```mermaid
flowchart LR
  P[portal Jobs page<br/>polls every 5 s] --> T[MCP tool get_job_activity]
  T --> G[GitHub API: runs → jobs → steps<br/>+ each job's log tail]
  T --> K[Kubernetes API, read-only:<br/>Application sync/health,<br/>pods + events in the env namespace]
```

## Work items

| # | Item | Where |
|---|---|---|
| 7.1 | `get_job_activity(jobId)`: for each GitHub run of the job, its jobs and steps (status, start/end), the last ~200 log lines of each job (secrets are already masked by GitHub), and for env operations the env's Application sync/health and pods/events | platform-api |
| 7.2 | Jobs page: live panel (steps as a checklist, expandable log per job, cluster panel), auto-refresh while running, follows the job until done | portal |
| 7.3 | Finer API job steps (e.g. "waiting for image", "terraform", "SQL user", "gitops commit") come from the GitHub step names, so no workflow changes needed | — |
| 7.4 | Read-only cluster access for platform-api: ClusterRole `get/list/watch` on pods, events, deployments, replicasets (no secrets, no writes) | cluster/platform-api.tf |
| 7.5 | P3 apps `launchpad-platform-api` + `launchpad-agent-caller` (and their service principals) imported into Terraform with `import` blocks; the Platform.Operate scope / pre-authorization stay separate resources (`ignore_changes` on the app's api block); no change to the apps themselves | cluster/identity.tf |
| 7.6 | Old hand-made caller secret (`be51e0c6…`) deleted (one command **you** run: my earlier attempt was blocked by the session's permission policy) | prerequisites P3 |
| 7.7 | Namespace cleanup (N1) | chart, ApplicationSet |
| 7.8 | Apply Cluster gate (H1) | plan-cluster.yml, apply-cluster.yml |
| 7.9 | SQL region: exact Azure support-request steps; `sql_location` stays `centralus` until it's lifted | docs/resources.md, prerequisites |
| 7.10 | GitHub PAT: **no change** (a GitHub App can't reliably create repos in a personal account; revisit only if the owner moves to an organization). Recorded as a decision | docs |
| 7.12 | `<app>-infra` stays (owner, 2026-11-01: infrastructure is sourced and tagged separately from code). Fix: an app-specific README (what's here: `main.tf`, `.github/workflows/`, `environments/<env>.tfvars` overrides with the list of settings) replacing the stale v1 template text; `bump-platform-ref.sh` also re-syncs `README.md`/`docs/` so they stay current; fix `location` in an env tfvars being silently overridden by the workflow's `-var location=` (the workflow passes it only when given) | infra template, bump script, wf-create-environment |
| 7.11 | `poc-demo-guide.md` rewritten for v2: scaffold → resources → promote → deploy → update an app → portal → chat → decommission, with timings and costs | docs |

## Decisions (accepted 2026-11-01, all as recommended)

* **L1. What the live view shows.** *Recommended:* GitHub steps + job logs
  **and** the cluster side (ArgoCD sync/health, pods and their events), which
  needs read-only cluster access for platform-api (7.4).
  *Alternative:* GitHub steps and logs only (no new cluster access; you don't
  see the rollout itself).
* **L2. Keeping logs.** *Recommended:* nothing stored: the view reads GitHub
  (which keeps run logs 90 days) and the cluster live. *Alternative:* save a
  copy of each job's logs with the job (needs storage; jobs are in memory
  today and vanish on API restart).
* **H1. Approval gate on Apply Cluster.** GitHub's "required reviewers" on a
  private repo needs a paid plan (GitHub Pro, $4/month). *Recommended (free):*
  **apply only what you reviewed**: Plan Cluster saves a fingerprint of the
  change list (resource addresses and actions, no values, so no secrets);
  Apply Cluster takes that plan run's id, re-plans, and refuses unless the
  change list is identical, then applies that exact plan. *Alternative:*
  upgrade to GitHub Pro and add an Environment with you as required
  reviewer (plus a federated credential for the environment).
* **N1. Empty namespaces after destroy.** *Recommended:* the shared chart
  creates the env's Namespace itself, so ArgoCD deletes it with the
  Application (existing namespaces are adopted; no app downtime expected,
  inferred). *Alternative:* platform-api deletes the namespace after a
  destroy, which needs cluster-wide namespace delete rights (broad).

## Rollout (needs you)

1. Answer L1, L2, H1, N1.
2. Delete the old caller secret (command given then).
3. Push, Plan + Apply Cluster (RBAC, Entra imports), tag a release (chart /
   workflows), bump orders-service.
4. Watch a deploy live in the portal; destroy a test env and see its
   namespace go.

## Verify items

* Verified: GitHub serves a job's log **only once the job finishes** (404
  while in progress, ledger 56); the view shows live steps meanwhile and the
  log the moment the job ends.
* Verified: the imports planned no change to the apps (`2 to import`, no
  "and updated").
* Verified: adopting existing namespaces restarted nothing (qa's pod kept
  running, 8 h old).

## Live proof (2026-11-01)

| Check | Result |
|---|---|
| Plan Cluster | `2 to import, 4 to add, 3 to change, 0 to destroy` (apps imported unchanged, SPs adopted/created, rollout ClusterRole, chart 0.3.0 in the ApplicationSet and config map, usual AKS drift) |
| Apply Cluster through the gate | "Reviewed plan: run 41338167663 on fcb0ccf, 33 min ago" → "Change list matches the reviewed plan (7 changes, fingerprint 97764392571d)" → `2 imported, 4 added, 3 changed, 0 destroyed` |
| Namespaces adopted | `orders-service-ci`/`-qa` labelled `app.kubernetes.io/part-of=launchpad`; qa's pod not restarted; all Applications Synced/Healthy |
| Agents after the import | caller token + `list_apps` work; platform-api's service principal now visible (`51c49a27…`) |
| Live activity (promote ci → new `tmp`) | steps updated live (checkout → Terraform apply → done); log shown when the job finished; cluster: `OutOfSync/Missing` → `Synced/Healthy`, pod ready, 6 events |
| Destroy `tmp` | resource group deleted; **namespace deleted** (Terminating, then gone) and the Application removed |
| Old empty namespaces | 8 v1/pre-fix leftovers (catalog-service, gabage-ci, inventory-service, my-service, orders-service, orders-service-staging, probe-app-ci, probe-res-ci) checked empty and deleted once by hand (one-time; new destroys clean up themselves) |
| Log tail polish | ends before GitHub's "Post job cleanup." so the tail is the job's own output |
