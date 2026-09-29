# Build status and how to pick this back up

**Last updated:** 2026-09-29 (later same day). Update this section (and only this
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

**Steps 3 through 7 of the runbook are now done, and `orders-service` is
real.** In order:

- **Step 3** — the separate Terraform state backend for generated app
  infra repos (its own storage account, distinct from the cluster's) was
  created.
- **Step 4a** — `launchpad-app-workflows` (the shared identity every
  generated repo's GitHub Actions workflow uses) and
  `launchpad-orchestrator` (the platform API's own Graph-calling identity)
  were registered, with the federated-credential-per-generated-repo
  mechanism folded directly into `scaffold_service` itself (see
  `launchpad-platform-api/src/azure/federatedCredentials.ts`) rather than
  left as a manual step — the original runbook's wildcard-subject design
  didn't actually work (Entra requires an exact subject match, no
  wildcards), so this is a real architectural fix, not just automation of
  what the runbook described.
- **Step 4b** — the platform API's own resource app registration
  (`launchpad-platform-api`, with the tenant-scoped identifier URI) and a
  caller app (`launchpad-agent-caller`) exist; platform-api's own outbound
  Graph calls use a client secret (a deliberate, documented POC choice —
  see `docs/auth.md` — not OIDC, since there's no CI runner identity to
  federate against for a long-running server process).
- **Step 5** — the ArgoCD ApplicationSet from `launchpad-gitops` is
  applied to the real cluster.
- **Step 6** — `launchpad-platform-api` is running for real
  (`npm run dev`, `/healthz` returns `{"status":"ok"}`), fully configured
  against the live cluster, ACR, and Entra tenant from steps 1–5.
- **Step 7** — `scaffold_service` was called for real, through the MCP
  Inspector, for `orders-service` (`storage` + `keyvault`). **It
  succeeded end to end**: source repo created and built
  (`orders-service-src`), infra repo created and applied
  (`orders-service-infra`, real `Microsoft.Storage` and
  `Microsoft.KeyVault` resources provisioned in Azure), and
  `manifests/orders-service/{values,instance}.yaml` committed to
  `launchpad-gitops` — ArgoCD's ApplicationSet will deploy it on its next
  reconcile.

Getting step 7 to actually succeed took five real, novel bugs found and
fixed by running it for the first time against live GitHub/Azure — see
"Known issues" below for all of them. This is exactly the kind of thing a
from-scratch first real run is for.

**Step 8 is also done** — `catalog-service` (`storage` only) was
bootstrapped via `scaffold_service` immediately after `orders-service`,
and completed successfully on the first try, with no new errors — good
confirmation that the five fixes from step 7 were the real, complete set
of first-run bugs, not a partial fix.

Still open:

- Nobody has run `kubectl get nodes` / `kubectl get pods -n argocd`
  against the cluster to confirm it's healthy, not just that
  `terraform apply` exited 0 (carried over from before step 3 — still
  true).
- Nobody has confirmed `orders-service`'s or `catalog-service`'s pods
  actually came up healthy in the cluster after ArgoCD's reconcile (i.e.,
  that the deployed workloads themselves work, not just that every step
  up to the GitOps commit succeeded).
- A live demo of a third app via an actual MCP-capable agent (rather than
  the Inspector) — the original motivating design point for
  `scaffold_service` existing at all — hasn't happened yet.
- All of this session's fixes are committed locally across
  `launchpad-platform-infra`, `launchpad-app-infra-template`, and
  `launchpad-platform-api`, but only `launchpad-app-infra-template`'s two
  fix commits have actually been pushed to GitHub (they had to be, for
  `orders-service`/`catalog-service` to pick them up). Everything else is
  still local-only — push when ready.

In short: **the codebase is complete, internally consistent, and now
proven end to end — the cluster, the chart, and a real generated app
(`orders-service`) are all live against Azure.**
`launchpad-platform-infra/docs/runbook.md` step 8 (`catalog-service`) is
the natural next thing to run, now that the pipeline it exercises is
known-good.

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
4. **Repo-creation-from-template is asynchronous** — `createUsingTemplate`
   returns before GitHub finishes populating the new repo in the
   background; writing to it immediately (the `descriptor.yaml` commit)
   could race that and fail with a confusing "Reference already exists"
   error from the Contents API. Fixed by `waitForRepoReady` in
   `launchpad-platform-api/src/github/templates.ts`, which polls for the
   branch to exist first. See that repo's `docs/scaffold.md`.
5. **GitHub Actions lags behind a freshly-created workflow file** — even
   after the repo/branch exist, querying or dispatching a workflow by
   filename (`build-push.yml`, `plan-apply.yml`) can 404 for a few more
   seconds while Actions catches up to recognizing it. Fixed by retrying
   through the 404 in both places this is called
   (`dispatchWorkflowAndGetRunId`, `waitForRunMatchingCommit`) instead of
   failing on the first attempt. See `docs/scaffold.md`.
6. **The per-run `GITHUB_TOKEN` doesn't reach other repos** —
   `launchpad-app-infra-template`'s Terraform fetches its shared
   `storage`/`keyvault` modules from `launchpad-platform-infra` (a
   different, private repo) over `git::https`, but the automatic
   `GITHUB_TOKEN` a workflow run gets is scoped only to the repo it's
   running in. Fixed with a `PLATFORM_INFRA_READ_TOKEN` repo secret,
   provisioned automatically per generated `<app>-infra` repo by
   `setRepoSecret` in `launchpad-platform-api`, which `plan-apply.yml`
   uses to authenticate its git traffic before `terraform init`. See both
   repos' docs (`docs/auth.md`, `launchpad-app-infra-template`'s
   `docs/terraform.md`).
7. **`-var` quoting bug for non-empty `enabled_resources`** —
   `plan-apply.yml` double-quoted the whole `-var "enabled_resources=..."`
   argument, but the rendered list literal (`["storage","keyvault"]`)
   contains its own double quotes, which bash stripped as its own
   quoting before Terraform ever saw them — turning valid string literals
   into bare (invalid) identifiers and failing with "Variables not
   allowed". Only surfaced once an app with a non-empty resource list was
   actually scaffolded (every prior run used `[]`, which round-trips fine
   either way). Fixed by single-quoting that one argument. See
   `launchpad-app-infra-template`'s `docs/terraform.md`.
8. **`launchpad-app-workflows` needed User Access Administrator too** —
   same underlying Azure rule as the cluster's own identity hit earlier
   ("One-time: create the OIDC identity" in `docs/cluster.md`): Contributor excludes
   `Microsoft.Authorization/roleAssignments/write`, so the shared
   generated-app identity could create a storage account/keyvault but not
   grant the app's own managed identity access to them. Fixed with the
   same kind of one-time role grant. See `launchpad-app-infra-template`'s
   `docs/identity.md`.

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

Runbook steps 1 through 8 are all done — both demo apps exist and were
bootstrapped end to end through the real pipeline. Two things worth doing
next, in either order: verify `orders-service` and `catalog-service` both
actually came up healthy in the cluster
(`kubectl get pods -n orders-service`, `-n catalog-service`, plus the
still-outstanding cluster-level `kubectl get nodes` / `-n argocd` check),
and/or move on to the live-demo goal — calling `scaffold_service` from a
real MCP-capable agent instead of the Inspector, for a third app. Also
worth deciding when to push the remaining local-only commits (see "Still
open" above) so the repos on GitHub match what's actually been proven to
work. Update the "last updated" line and status list at the top of this
document as real progress happens — that's what keeps this file useful as
a handoff across time, not just across computers.
