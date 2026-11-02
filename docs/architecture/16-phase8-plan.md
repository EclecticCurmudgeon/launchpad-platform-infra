# 16 — Phase 8 plan: app logs, cost view, named secrets, region, housekeeping

**Status:** decisions G1, K1, S1 and E1, E2, E3 accepted 2026-11-02 (all as
recommended); 8.9 added. **Done and verified live 2026-11-02, release
v0.8.0** (+ 8.10 platform admins group). Locally verified: chart 0.4.0 lints and
renders probes/autoscaler; renderer 9 tests (settings caps, named secrets);
cluster and template Terraform validate (template against the local
modules); API typecheck + 29 tests (costs grouping, settings pruning); all
16 MCP tools convert to Claude tool definitions (set_secret excluded from
chat); portal build; apply-settings env detection tested (push, first push,
manual). Actions: every workflow on current majors (Node 24);
create-github-app-token v3 takes the numeric App ID as `client-id`
(ledger 40), to confirm on the first run. Scope from the owner (2026-11-02): app runtime visibility if cheap;
all housekeeping; named secrets and region (no new resource types: testing
cost); cost view if cheap. Built together, one release, one rollout round.
The ~10-app federated-credential limit stays (fine for the POC).

## Executive summary

Five things in one release. **App logs:** the portal shows what each
environment's app is printing (its recent container output) and whether it
has been restarting, next to the ArgoCD link, at no cost. **Cost view:** the
Apps page shows what each app environment and the shared platform cost
yesterday and this month, from Azure's own cost data (free to read; about a
day behind). **Named secrets:** an app lists the secrets it needs in
`descriptor.yaml` (e.g. `stripe-api-key`); each environment's Key Vault gets
them and the app reads them as files, and you set their values from the
portal without ever seeing them again. **Region:** choose an app's Azure
region when scaffolding. **Housekeeping:** GitHub Actions moved to current
versions before Node 20 is switched off, a half-finished scaffold can be
resumed instead of torn down, and the backlog list is brought up to date.

## Work items

| # | Item | Where |
|---|---|---|
| 8.1 | **App logs**: tool `get_app_logs(app, env, lines?, previous?)` (last N lines of each pod's container, or of its previous container after a crash) and a Logs panel per environment in the portal; read-only `pods/log` added to platform-api's ClusterRole | platform-api, portal, cluster/platform-api.tf |
| 8.2 | **Cost view**: tool `get_costs(app?)` querying Azure Cost Management by resource group (yesterday, month to date) for `<app>-<env>-rg` and the shared `launchpad-rg`; Apps page shows it per environment plus a platform total; "Cost Management Reader" on the subscription for platform-api's identity | platform-api, portal, cluster |
| 8.3 | **Named secrets**: `descriptor.yaml` `secrets: [name, ...]` → each env's Key Vault gets a placeholder per name (never overwritten), the chart mounts each as a file `/mnt/secrets/<name>` (CSI); tool `set_secret(app, env, name)` + portal form (write-only, value never returned or logged) (S1) | modules/keyvault, infra template, chart, renderer, platform-api, portal |
| 8.4 | **Region**: `scaffold_service` and `create_environment` take `location` (eastus, eastus2, centralus, westus2, westus3, canadacentral); `environments/<env>.tfvars` still wins; SQL stays in `sql_location` | platform-api, wf-create-environment (already accepts it) |
| 8.5 | **Actions upgrade**: every workflow to current major versions (checkout v7, create-github-app-token v3, azure/login v3, setup-terraform v4, setup-node v7, upload-artifact v7, download-artifact v8), checking each one's changed inputs | platform-infra, templates, platform-api, gitops? |
| 8.6 | **Scaffold resume**: `scaffold_service` on a name whose repos already exist continues where it stopped (reuses repos, re-applies settings and credentials, re-runs create-environment ci) instead of failing; still refuses if the app is complete | platform-api |
| 8.7 | **Backlog tidy**: handoff §10 rewritten: done items marked, open ones current | docs |
| 8.8 | Docs: process pages `app-logs.md`, `costs.md`, `secrets` section in `resources.md`; release v0.8.0; bump orders-service | docs |

## Decisions (G1, K1, S1 accepted 2026-11-02, all as recommended)

* **G1. App logs.** *Recommended:* free: read the containers' recent output
  live from Kubernetes (what the container runtime keeps: roughly the last
  few MB per container, gone when the pod is replaced). *Alternative:* Azure
  Container Insights: searchable history, about $2.30 per GB ingested
  (estimated a few dollars a month here; inferred, not measured).
* **K1. Cost view.** *Recommended:* include it: $0 to run (Cost Management
  is free for Azure usage), one read-only role; numbers are about a day
  behind. *Alternative:* leave it out.
* **S1. Setting secret values.** *Recommended:* a write-only **Set secret**
  form in the portal (and MCP tool): the value goes once through the API
  into that environment's Key Vault and is never shown or logged; the API's
  identity gets "Key Vault Secrets Officer" on app vaults (granted by each
  environment's Terraform). *Alternative:* you set values yourself with
  `az keyvault secret set` or the Azure portal (documented); the API never
  touches secret values.

## Addition 8.10: platform admins as an Entra group (owner, 2026-11-02)

The owner added a second person and asked for group-based access. This
tenant has no Entra ID P1, so groups can't be *assigned* to the portal or
ArgoCD apps; instead the apps put group ids in their tokens
(`group_membership_claims`) and every gate checks membership: oauth2-proxy
`allowed_groups`, ArgoCD RBAC (`policy.default` none), the API
(`PLATFORM_API_ALLOWED_GROUPS`); AKS cluster admin and platform Key Vault
read are Azure role assignments to the group. The CI identity can't create
groups (deliberately), so the owner creates it once (prerequisite P11) and
sets `PLATFORM_ADMINS_GROUP_ID`; until then nothing changes (per-user
assignment stays). The operator keeps direct grants (break-glass). People
are added with `scripts/add-platform-admin.sh` (also GitHub invitations;
`PLATFORM_GITHUB_COLLABORATORS` makes platform-api invite them to new app
repos). Process page: `../processes/platform-admins.md`.

## Proposed addition 8.9: per-environment Kubernetes settings

Today an environment's `values.yaml` in `launchpad-gitops` is regenerated
by the renderer on every create-environment, so hand edits don't last; the
chart has replicas, resources, env vars, ingress and a (non-enforced)
NetworkPolicy switch, but **no health probes and no autoscaling**.

Proposal: `environments/<env>.k8s.yaml` (replicas, resources, probes,
autoscaling, plain env vars), validated by a chart values schema (POC caps:
<= 3 replicas, <= 1 CPU / 1 GiB per pod), merged by the renderer; a push to
it (or the portal **Settings** form, which commits it as the user) runs a
render-only workflow (no Terraform) that commits the values; ArgoCD rolls
out in about a minute. Settings are per environment (not promoted); builds
and promotes change only the image tag. Needs chart 0.4.0 (probe + HPA
templates, `values.schema.json`), renderer merge, a reusable workflow, MCP
tool `update_environment_settings`, portal form.

* **E1.** File location: *recommended* `<app>-infra/environments/<env>.k8s.yaml`
  (infra sourced separately from code); *alternative* `<app>-src/deploy/<env>.yaml`
  (travels with code; every change triggers a ci build).
* **E2.** Default probes: *recommended* readiness + liveness on `/healthz`
  for template apps; *alternative* off unless set.
* **E3.** Autoscaling: *recommended* included, capped at 3 replicas;
  *alternative* fixed replicas only.

## Rollout (needs you)

1. Answer G1, K1, S1.
2. One push round; Plan + Apply Cluster (two read-only roles); tag v0.8.0;
   bump orders-service; re-run its environments (new Key Vault grants).
3. Try in the portal: Logs on ci; costs on the Apps page; add a secret to
   orders-service, set its value, see the file in the pod.

## Verify items

* [verify] Each action's breaking changes between the versions in use and
  the latest (inputs renamed, e.g. app token `app-id`).
* [verify] Cost Management query by resource group returns data for this
  subscription type (some offers restrict the API).
* [verify] CSI driver mounts multiple named secrets and picks up a new value
  on rotation (default poll interval) or needs a pod restart.

## Live proof (2026-11-02)

| Check | Result |
|---|---|
| Plan / Apply Cluster (gate) | "Change list matches the reviewed plan (13 changes)" → 3 added, 10 changed, 0 destroyed (cost reader, pods/log, chart 0.4.0, admins group grants, group gating, sign-out) |
| Actions on Node 24 | every run today; `create-github-app-token@v3` works with the numeric App ID as `client-id` too (kept `app-id` for actionlint, ledger 57) |
| Admins group (8.10) | second person in `launchpad-platform-admins`: portal (after Sign out / in), API, ArgoCD; the API had refused her before the apply ("not an allowed user or in the platform admins group") |
| orders-service ci/qa re-run on current images | each `1 added` (platform-api Secrets Officer on the env vault); default `/healthz` readiness + liveness probes live, 1/1 ready, 0 restarts |
| App logs | `get_app_logs` ci: pod ready, restarts, recent output |
| Costs | platform $7.96 month to date, $3.12 latest day; fixed: `launchpad-tfstate-rg` was read as an app environment (every `launchpad-*` group is now the platform's) |
| Settings | `update_environment_settings` qa replicas 2 → `qa.k8s.yaml` committed, apply-settings run, 2/2 ready |
| Named secret | `update_service secrets [test-api-key]` → build handed ci to create-environment (placeholder) → `not set` → `set_secret` → `set` → after ~2.5 min `/mnt/secrets/test-api-key` in the pod with exactly the value set, no restart |
| Region | `regtest` scaffolded with `location: westus2`: resource group in westus2, `APP_LOCATION=westus2`; decommissioned, all gone |
| Resume | scaffolding the complete orders-service is refused ("already scaffolded"); the resume path itself (half-finished app) not exercised live |

Known: environments created before v0.8.0 show the platform's
`db-connection-string` as "set" (their placeholder predates the
placeholder tag).
