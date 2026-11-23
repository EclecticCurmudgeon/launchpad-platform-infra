# 13 — Phase 5 plan: portal (forms)

**Status:** decisions accepted 2026-10-31: P5-1, P5-2, P5-3, P5-5 as
recommended; **P5-4 alternative: React + Vite** (built in platform-api's
Dockerfile, served at `/portal`). **Rolled out 2026-10-31 as v0.6.0** (API fix
`fd068c0`, ledger 52); verified live, including the
owner's browser test (after the oauth2-proxy fix, ledger 53). Process pages: [`portal.md`](../../processes/portal.md),
[`deploy.md`](../../processes/deploy.md). Design: [`09-platform-v2-design.md` §8.1](09-platform-v2-design.md).
Chat (§8.2) is Phase 6.

## Executive summary

A browser front end at **`https://portal.launchpad.grot.io`** for everything
the MCP tools do today: scaffold an app, create/promote/destroy
environments, change resources and confirm removals, decommission, and two
new operations you asked for: **deploy a chosen version to `ci`** without a
push, and **promote to an environment that doesn't exist yet** (it gets
created). You sign in with your Entra account; only you (the operator) get
in. Forms are generated from the tools' own input schemas, so every tool,
including future ones, gets a form with dropdowns and validation for free;
an apps page shows each environment's live health, image, resources and
pending removals, and a jobs page follows long operations with links to
their GitHub runs.

## Workflow

```mermaid
flowchart LR
  B[browser] -->|Entra sign-in| O[oauth2-proxy<br/>portal.launchpad.grot.io]
  O -->|session cookie ok:<br/>your access token added| A[platform-api]
  A -->|/portal/* static page| B
  B -->|MCP tools/list, tools/call<br/>same-origin, via oauth2-proxy| O
  A -->|validates YOUR token:<br/>aud, scope, your oid| T[MCP tools]
  T --> G[GitHub workflows / gitops / ArgoCD]
```

## Work items

| # | Item | Where |
|---|---|---|
| 5.1 | Entra: scope **`Platform.Operate`** on `launchpad-platform-api` (Terraform `azuread_application_permission_scope`, on the hand-made app); app registration **`launchpad-portal`** (redirect `https://portal.launchpad.grot.io/oauth2/callback`, permission to that scope, assignment required, operator assigned), client secret + cookie secret to Key Vault | cluster/identity.tf |
| 5.2 | **oauth2-proxy** (Helm) for `portal.launchpad.grot.io`: Entra OIDC, scope `openid profile email api://…/launchpad-platform-api/Platform.Operate`, passes your access token upstream (`pass_authorization_header`), upstream = platform-api; Ingress (wildcard cert) | cluster/portal.tf |
| 5.3 | API auth: also accept **user** tokens: `aud` = API, `azp` = `launchpad-portal`, `scp` has `Platform.Operate`, `oid` in `PLATFORM_API_ALLOWED_USERS` (the operator); logs who did what. App tokens (agents) unchanged | platform-api `auth/entraAuth.ts` |
| 5.4 | Portal: **React + Vite** app in platform-api `portal/` (built in the Dockerfile, served by Express at `/portal` with a strict CSP); minimal MCP client (initialize, tools/list, tools/call over Streamable HTTP); JSON Schema → form (enum → dropdown, array of enum → multi-select, boolean → toggle, required); typed confirmation for destructive tools | platform-api `portal/` |
| 5.5 | Apps page (new tool **`list_apps`**: apps from gitops + per-env live status, image, resources, pendingRemoval; buttons prefill promote/update/destroy forms) and jobs page (`get_job` without an id already lists jobs; jobs stay in memory, J1) | platform-api |
| 5.6 | **`deploy`** tool (backlog 17): build + deploy a commit of `<app>-src` `main` (default latest) to `ci`; dispatches `build-push.yml` with input `commit`; the build is skipped when that image is already in ACR; descriptor changes follow Phase 4b | platform-api, `wf-build-and-deploy.yml`, dotnet template |
| 5.7 | **`promote` creates a missing target** (backlog 18): `to` absent → create-environment with `image_from`, resources from that image's descriptor | platform-api `environments.ts` |
| 5.8 | Docs: process pages `portal.md`, `deploy.md`. No P11: the portal is **pre-authorized** for the scope (`azuread_application_pre_authorized`), so there's no consent prompt | platform-infra |

## Decisions (accepted 2026-10-31)

* **P5-1. Where the portal runs.** *Recommended:* inside **platform-api**
  (same image, served at `/portal`), reached only through oauth2-proxy on
  `portal.launchpad.grot.io`. One deployable, no new repo or pipeline, and
  Phase 6's chat backend fits there too. *Alternative:* a separate
  `launchpad-portal` repo and container, as the design first sketched.
* **P5-2. How the page talks to the API.** *Recommended:* **MCP itself**,
  from the browser (`tools/list` gives every tool's schema → forms;
  `tools/call` runs them). No second REST API to keep in sync; a new tool
  gets a form automatically. *Alternative:* a REST `/api/*` layer.
* **P5-3. Sign-in and authorization.** *Recommended:* oauth2-proxy with
  Entra; the browser only holds a session cookie, oauth2-proxy adds **your**
  access token to each API call, and the API checks it's you (operator oid)
  and logs your name per action. Only you are assigned to the portal app.
  *Alternative:* the API trusts oauth2-proxy's identity headers without a
  token (simpler, but a second auth model).
* **P5-4. Front end.** *Recommended:* **no build step**: plain HTML + ES
  modules, a small form generator and MCP client written here, **no
  third-party JavaScript loaded at runtime**. Enough for forms, two tables
  and a job log. *Alternative:* React + Vite (nicer to grow, adds a
  toolchain).
* **P5-5. What `deploy` can deploy.** *Recommended:* any commit **on
  `main`** (default: latest). Other branches would fail Azure sign-in,
  because each repo's federated credential trusts `main` only; supporting
  branches means a credential per branch (backlog 13, 20-credential cap).
  *Alternative:* also branches, with that credential work.

## Rollout (needs you)

1. Answer P5-1 to P5-5.
2. Push; **Apply Cluster** (Entra apps, oauth2-proxy, Ingress); platform-api
   redeploys on its push; tag **v0.6.0** (deploy input on the build
   workflow); bump `orders-service`.
3. Sign in at the portal (no consent prompt expected: pre-authorized).
4. Prove it in the browser: promote `orders-service` ci → a new `staging`
   (created), deploy an older commit to ci, change resources, follow the
   jobs; then destroy `staging`.

## Verify items

* [verify] Streamable HTTP (SSE responses) passes through oauth2-proxy
  unbuffered (`--flush-interval`, or JSON responses only).
* [verify] Entra issues the access token for the API scope alongside
  `openid` in one oauth2-proxy login (one resource per token; no Graph
  needed).
* [verify] `launchpad-cluster-apply` may add a scope and a pre-authorized
  client to the hand-made `launchpad-platform-api` app (it already manages
  `launchpad-agent-caller`'s password, so expected yes).
* Locally verified: cluster Terraform validates; API typecheck + 20 tests
  (5 new for user-token rules); portal typecheck + Vite build; HTTP smoke
  test (`/` → `/portal/`, page + assets with CSP, `/mcp` refuses missing
  or invalid tokens incl. a forged `X-Forwarded-Access-Token`).
* Capacity: oauth2-proxy is ~0.1 GB; the node pool is tight (no resize, per
  the owner). Watch for Pending pods after the apply.

## Live proof (2026-10-31)

| Check | Result |
|---|---|
| Apply Cluster | 11 added, 2 changed (Entra portal app + scope + pre-authorization, oauth2-proxy, config); no Pending pods |
| `https://portal.launchpad.grot.io/portal/` | 302 to Entra sign-in (oauth2-proxy) |
| `list_apps` | apps with per-env image, resources, live health |
| `deploy` orders-service `d9c78e6` (older commit) | build skipped ("already in ACR"), ci on `d9c78e6` in ~30 s |
| `deploy` orders-service (latest) | ci back on `7e58b88` |
| `deploy` unknown commit | refused ("has no commit") |
| `promote ci → staging` (no staging yet) | created `orders-service-staging` with ci's image; Synced/Healthy, `/healthz` 200 |
| Browser (owner): sign in | first attempt HTTP 500 (oauth2-proxy groups lookup, ledger 53); after `skip_claims_from_profile_url`, sign-in works, no consent prompt |
| Browser (owner): Destroy `staging` from the Apps page | job ran; 12 resources destroyed, RG and Application gone; API log: `portal action destroy_environment` with the user's name |
