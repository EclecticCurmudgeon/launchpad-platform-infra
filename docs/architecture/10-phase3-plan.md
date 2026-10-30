# 10 — Phase 3 plan: multi-environment core

**Status:** ✅ done 2026-10-30, released as platform **v0.3.0**. Implements §6 and §7 of
[`09-platform-v2-design.md`](./09-platform-v2-design.md).

## Executive summary

Today an app is a single deployment. After Phase 3, an app is a **set of
environments**: `ci` is created automatically when the app is scaffolded and
redeploys on every push, and more (`qa`, `staging`, …) are created, promoted
to and torn down with one call each. Every environment has its own namespace,
Azure resource group, identity, Terraform state and public hostname
(`<app>-<env>.launchpad.grot.io`), while sharing the cluster and platform.
The heavy lifting moves into **reusable GitHub workflows** kept in one place,
so a fix no longer has to be copied into every generated repo. Long
operations return a **job id** immediately instead of blocking for 8–10
minutes.

## Workflow (the target)

```mermaid
sequenceDiagram
  autonumber
  participant U as You / agent
  participant API as platform-api
  participant SRC as <app>-src
  participant INF as <app>-infra
  participant WF as platform-infra reusable workflows
  participant GO as launchpad-gitops
  participant A as ArgoCD
  U->>API: scaffold_service(app, resources)
  API-->>U: job id (seconds)
  API->>SRC: create, configure (build starts)
  API->>INF: create, configure, dispatch create-environment(ci)
  INF->>WF: create-environment
  WF->>WF: wait for first image; terraform apply (state app/ci)
  WF->>GO: commit manifests/app/ci/
  A->>A: deploy app-ci → https://app-ci.launchpad.grot.io
  Note over SRC,A: every push to app-src main
  SRC->>WF: build-and-deploy: image, then bump ci tag
  U->>API: create_environment(app, qa) / promote(app, ci→qa)
```

## Work items, in build order

| # | Item | Repo(s) | Done when |
|---|---|---|---|
| 3.1 | **Chart 0.2.0**: `Ingress` (host `<app>-<env>.<base_domain>`), default-deny `NetworkPolicy` (Traefik namespace allowed), small default requests; **`publish-chart.yml`** workflow (packages and pushes on tag/change; publishing was manual) | platform-infra | `helm pull …/launchpad-app-chart --version 0.2.0` works; chart publishing is automated |
| 3.2 | **Renderer CLI** `tools/render-values` (moved from platform-api, same tests) | platform-infra, platform-api | `node tools/render-values …` renders values identical to today's for the same inputs |
| 3.3 | **Reusable workflows** (`workflow_call`): `wf-create-environment`, `wf-destroy-environment`, `wf-promote`, `wf-build-and-deploy`; repo Actions access set to "accessible from repositories owned by the user" (one manual setting → prerequisite P10) | platform-infra | a test caller in a scratch repo runs them |
| 3.4 | **Infra template v2**: `env` variable; names `<app>-<env>-*`; namespace `<app>-<env>`; state key `<app>/<env>.tfstate`; `environments/<env>.tfvars`; thin callers for create/destroy environment | app-infra-template | `terraform validate`; caller workflows lint clean |
| 3.5 | **Source template v2**: `build-push.yml` becomes a thin caller of `wf-build-and-deploy` (build once, bump `ci`) | dotnet-app-template | lint clean |
| 3.6 | **GitOps layout** `manifests/<app>/<env>/`; ApplicationSet generator `manifests/*/*`, Application name/namespace `<app>-<env>` | platform-infra (ApplicationSet), gitops | ApplicationSet renders; no existing app is touched until 3.9 |
| 3.7 | **platform-api v2**: async jobs (`get_job`); `scaffold_service` = create repos + dispatch `create-environment ci`, returns a job; new tools `create_environment`, `promote`, `destroy_environment`; `get_service_status` per env; `decommission_service` destroys every env first; generated repos also receive the gitops-writer app id/key | platform-api | unit tests; MCP calls against the hosted API |
| 3.8 | **Bootstrap automation for P8** (platform-api repo settings) | platform-infra | `bootstrap-platform.sh --check` covers them |
| 3.9 | **Migrate apps** (D3, J2): decommission the three v1 apps (cost), scaffold one fresh sample on v2 | — | a v2 app reachable at `https://<app>-ci.launchpad.grot.io`; push redeploys; `qa` created and promoted |
| 3.10 | **Docs**: process pages for create environment, promote, destroy environment, continuous deployment to `ci`, async jobs; scaffold/decommission pages updated; prerequisite P10 | all | per the docs standard |

## Decisions already made (from 09)

Environment = namespace + own RG/identity/state (isolation); build once,
promote; workflows in `launchpad-platform-infra` (D2); long-lived named envs;
`ci` reserved and created automatically; promote in Phase 3 moves the
**image tag** (descriptor-driven infra reconcile is Phase 4b).

## Decisions J1–J2 (decided 2026-10-30)

* **J1. Async jobs are tracked in memory** by platform-api: the API's own
  steps plus the GitHub run ids it dispatched. A restart loses only the
  tracking (the work continues in GitHub/Azure; `get_service_status` still
  shows the outcome). Fine for one replica; persist later if it scales out.
* **J2. One sample app on v2.** The three v1 apps (`orders-service`,
  `catalog-service`, `my-service`) are decommissioned; 3.9 scaffolds one
  fresh sample (`orders-service`, storage + keyvault) with `ci`, then creates
  `qa` to prove promotion.

* **N1. No NetworkPolicy enforcement for now** (decided 2026-10-30): the
  cluster runs no policy engine, so the chart's NetworkPolicy ships **off**
  by default; environments are isolated by namespace and their own Azure RG
  and identity. Enabling Cilium or Calico is a later, separate change.

## Progress

* **3.1 chart 0.2.0** published (automated): Ingress per env, optional NetworkPolicy,
  `defaultResources` (found: the old per-component defaults never applied
  because the renderer replaces the whole list); **Publish Chart** workflow.
* **3.2** `tools/render-values` CLI (4 tests; output verified through chart 0.2.0).
* **3.3** reusable `wf-create-environment`, `wf-destroy-environment`,
  `wf-promote`, `wf-build-and-deploy`; repo Actions access set to `user`
  via the API (automated in bootstrap, so no prerequisite needed).
  Callers must grant `id-token: write` (a called workflow can't exceed its
  caller's permissions).
* **3.4** infra template v2: `env`; names `<app>-<env>-*`; Key Vault and
  storage names verified against Azure rules for edge cases; callers for
  create/destroy/promote; `environments/*.tfvars` un-ignored.
* **3.5** source template: `build-push.yml` calls `wf-build-and-deploy`.
* **3.6** ApplicationSet `manifests/*/*` → `<app>-<env>`; chart 0.2.0 default.
* **3.7** platform-api v2: in-memory jobs; scaffold → repos + `create-environment ci`;
  `create_environment`, `promote`, `destroy_environment`, `get_job`; per-env
  status; decommission destroys each env; renderer removed (10 tests).
* **3.8** bootstrap sets platform-api repo variables (P8 mostly automated).
* **3.10** process pages: create/promote/destroy environment, continuous
  deployment, jobs; scaffold/decommission/prerequisites updated.
* Callers reference the reusable workflows at `@main` while Phase 3 is
  built; pin to a tag (D2) at the end of Phase 3.
* **3.9 verified live (2026-10-30)** with `orders-service` (storage + keyvault):
  `scaffold_service` returned a job in 6 s; `ci` came up at
  https://orders-service-ci.launchpad.grot.io (HTTP 200, own RG, identity,
  storage, vault, secret mounted); a push redeployed `ci` with no other step;
  `create_environment qa` copied ci's exact image into an isolated `qa`;
  after a second push `ci` moved and `qa` did not; `promote ci → qa` moved
  `qa`. Found and fixed on the way: REST dispatch sends inputs as strings, so
  `port` is a string end to end (ledger 42); the .NET template commit had not
  been pushed; the scaffold job itself therefore failed once, and its last
  step was re-run by hand (a fresh scaffold end to end is not yet re-tested).
* **Fresh scaffold, unaided (2026-10-30):** a throwaway `probe-app` went from
  `scaffold_service` to a healthy `ci` (HTTP 200) in ~3.5 minutes with no
  manual step. Its `create-environment` hit `AADSTS700213` once (a new
  federated credential still unknown to some Entra replicas ~80 s after
  creation, even though `azure/login` had just succeeded with it); the new
  sign-in retry recovered after 30 s. `decommission_service` then destroyed
  its `ci` environment and repos as a job.
* **Released as v0.3.0:** tag on `4876527`; both templates and
  `orders-service`'s repos pinned (workflows, `platform_ref`, modules) via
  `scripts/bump-platform-ref.sh`; a pinned `promote` ran
  `wf-promote.yml@v0.3.0`. Release process: `docs/processes/release-platform.md`.

## Risks

* **Biggest change so far** to the generated-repo contract; existing v1 apps
  can't move in place, hence 3.9.
* Private reusable workflows on a personal account [verify in 3.3]: if the
  access setting is not available, fall back to a composite-action layout.
* `ci` creation must wait for the first image build; `wf-create-environment`
  polls the `<app>-src` run for the commit.
