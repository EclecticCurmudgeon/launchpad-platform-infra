# Build status and how to pick this back up

**Last updated:** 2026-09-28. Update this section (and only this
section, generally) as the project progresses — it's meant to always
reflect current reality, not the state at some past milestone.

## What's actually done

All 5 repos exist on GitHub with real, committed code — not
placeholders — and each has its own `docs/` folder:

- `launchpad-platform-infra` — cluster Terraform, `storage`/`keyvault`
  modules, the generic Helm chart with Workload Identity support,
  `docs/runbook.md` (the full apply-through-demo sequence), and this
  `docs/architecture/` directory. `cluster/` has a GitHub Actions path to
  apply it (`.github/workflows/apply-cluster.yml` +
  `docs/cluster.md#ci-driven-apply`): OIDC-federated login (an Entra app
  registration + federated credential, no stored client secret), remote
  state, a two-stage apply scripted as explicit steps, and a typed
  confirmation gate (with a documented but not-yet-wired-up GitHub
  Environment approval gate as a further hardening step).
  **`cluster/` has now actually been applied via this workflow** —
  see below, this is real infrastructure now, not just a runnable path.
- `launchpad-dotnet-app-template` — the minimal .NET app, Dockerfile,
  `descriptor.yaml`, build-only GitHub Actions workflow.
- `launchpad-app-infra-template` — per-app Terraform (resource group,
  workload identity, conditional `storage`/`keyvault` module calls),
  `workflow_dispatch`-triggered plan/apply workflow that uploads
  `terraform output -json` as a workflow artifact.
- `launchpad-gitops` — the ApplicationSet manifest (git generator,
  multi-source Application combining the OCI chart with this repo's
  values files), empty `manifests/` ready for the first instance.
- `launchpad-platform-api` — the Node/TypeScript MCP server
  (`scaffold_service`, `get_service_status`), Entra ID auth middleware,
  the GitHub orchestration client, and the pure-function generic
  renderer. **`npm install` and `npm run typecheck` both pass clean** as
  of the last fix (see below).

## What has been run against real infrastructure — and what hasn't yet

**The cluster is live.** `launchpad-platform-infra//cluster` has been
applied via `.github/workflows/apply-cluster.yml` (OIDC login, remote
state) — a real resource group (`launchpad-rg`), AKS cluster
(`launchpad-aks`), ACR (`launchpadacrk3ms0a`), the AcrPull role
assignment, and ArgoCD are all running on Azure. The one-time identity
setup this needed (Entra app registration, federated credential,
Contributor + **User Access Administrator** — Contributor alone can't
create the AcrPull role assignment — + Storage Blob Data Contributor on
the state storage account, six GitHub repo Variables) is done and
documented in `docs/cluster.md#ci-driven-apply`, including two gotchas
hit and fixed along the way: GitHub's ID-based OIDC subject-claim format
(some accounts present `owner@id/repo@id` instead of plain
`owner/repo` — see "Gotcha" in that doc), and the missing
User Access Administrator grant. **Not yet verified**: nobody has run
`kubectl get nodes` / `kubectl get pods -n argocd` against it yet to
confirm the cluster is healthy, not just that `terraform apply` exited 0.

**The chart is published.** `launchpad-app-chart:0.1.0` is pushed to
`launchpadacrk3ms0a.azurecr.io/helm` (repo tagged `v0.1.0`). Hit one more
environment gotcha along the way: `az acr login`'s default path shells out
to Docker and fails with `DOCKER_COMMAND_ERROR` when Docker isn't
installed — worked around with `az acr login --expose-token` +
`helm registry login` instead (documented in `docs/chart.md`'s publish
section and `docs/runbook.md` step 2). That's runbook step 2 done.

Everything from here down in the runbook is still untouched:

- The ApplicationSet has never been applied to a real ArgoCD instance.
- No Entra ID app registrations exist yet (neither the shared
  generated-app workflow identity nor the platform API's own resource/
  caller apps).
- The *separate* Terraform state backend for generated app infra repos
  (runbook step 3 — a different storage account from the one the cluster
  itself uses) hasn't been created yet.
- `launchpad-platform-api` has never actually been started with real
  config, and `scaffold_service` has never been called — successfully or
  otherwise.
- Neither `orders-service` nor `catalog-service` exist anywhere.

In short: **the codebase is complete and internally consistent; the
cluster and the chart (runbook steps 1–2) are real and live against
Azure.** `launchpad-platform-infra/docs/runbook.md` is the ordered
sequence for everything else — next up is step 3 (the app-infra state
backend), then step 4 (three more Entra app registrations) and step 5
(apply the ArgoCD ApplicationSet).

## Known issues already found and fixed (don't rediscover these)

1. **Workload Identity vs. shared kubelet identity** — the chart's
   `SecretProviderClass` originally authenticated via the cluster's
   shared kubelet identity, contradicting the per-app isolation the docs
   promised. Fixed by adding real Azure Workload Identity end to end
   (see `05-identity-and-security.md`). This is why the cluster Terraform
   has `oidc_issuer_enabled`/`workload_identity_enabled`, the chart has a
   `serviceaccount.yaml` template, and `launchpad-app-infra-template`
   creates a federated identity credential per app.
2. **Terraform outputs weren't retrievable from CI** — the infra
   template's workflow originally only echoed `terraform output -json`
   into the GitHub Actions step summary, which has no stable public API
   for programmatic retrieval. Fixed by writing outputs to a file and
   uploading it as a named workflow artifact (`tf-outputs`), which
   `launchpad-platform-api` downloads via the Actions API.
3. **`req.auth` naming collision** — `launchpad-platform-api`'s custom
   Express auth middleware originally attached its own payload to
   `req.auth`, which collides with a type the MCP SDK's own `Request`
   typing reserves for OAuth-style `AuthInfo`. Fixed by renaming the
   custom field to `req.launchpadAuth`. This was the fix that produced
   the two `npm run typecheck` errors seen during initial validation —
   if you ever see those same two errors again, this is almost certainly
   why (e.g. a fresh clone that predates the fix commit).

## Environment note: this codebase was never compiled where it was written

`launchpad-platform-api` was originally written in a sandboxed environment
whose network egress blocked `registry.npmjs.org` entirely, so `npm
install`/`tsc` could not be run there. It was hand-reviewed (bracket/brace
balance, careful reading against each dependency's documented API) but
**first actually compiled on the machine referenced in this handoff** —
where `npm run typecheck` passed clean after the `req.auth` fix above.
If you're setting this up on yet another new machine, `npm install &&
npm run typecheck` in `launchpad-platform-api` is still worth running
early, simply as a sanity check that nothing about a different Node
version or platform changes the result.

## How to pick this project back up on a new computer

Three separate things persist independently of any one computer — know
which is which:

1. **The design documents** (the real organization's current-state
   analysis, the production target design, the master roadmap, and the
   POC plan) live in the user's Claude project, "Agentic Platform
   Engineering." Project docs are tied to the Claude **account**, not to
   any device — they're already available from any computer the moment
   you sign in and open that project. Nothing to do here.
2. **The code** — all 5 repos — lives on GitHub once pushed. This is the
   durable source of truth for everything in `04-repository-map.md`
   onward. **Before switching computers, confirm every repo is actually
   pushed** (`git status` in each — clean working tree, "up to date with
   origin/main"), not just committed locally. A repo with local-only
   commits or uncommitted changes does not follow you to a new machine
   automatically.
3. **This Claude conversation/session** — if you're using Cowork,
   opening the same conversation from the new computer (via your Claude
   account) continues it with full history and context. What does *not*
   carry over automatically is the **device link**: the link giving
   Claude direct file access to `/home/grot/code/launchpad` is specific
   to this machine. On the new computer, you'll clone the 5 repos to
   wherever you want them, then use "Link to this computer" (or start a
   new task with that computer selected) and grant folder access to the
   new clone location — after that, Claude can pick up exactly where this
   document leaves off.

## Recommended next action

If the cluster's health hasn't actually been checked yet (see
`docs/cluster.md#verify`), do that first — `terraform apply` exiting 0
confirms Azure accepted the resources, not that ArgoCD and the CSI driver
came up correctly inside them. Otherwise continue
`launchpad-platform-infra/docs/runbook.md` at Step 3 (the one-time
Terraform state backend for generated app infra repos — a separate
storage account from the cluster's own backend), then Step 4 (three Entra
app registrations) and Step 5 (apply the ArgoCD ApplicationSet from
`launchpad-gitops`, carrying forward the chart version and ACR login
server from step 2). Update the "last updated" line and status list at
the top of this document as real progress happens (ApplicationSet
applied, platform-api running, first instance bootstrapped, etc.) —
that's what keeps this file useful as a handoff across time, not just
across computers.
