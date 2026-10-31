# 12 — Phase 4b plan: update an app

**Status:** proposed 2026-10-31; decisions U1–U3 need the owner's answer
before building. Design: [`09-platform-v2-design.md` §6.8](./09-platform-v2-design.md).

## Executive summary

An app's resource types (`storage`, `sql`, `redis`, …) live in
`descriptor.yaml` in its `<app>-src` repo, next to its code. Phase 4b makes
changing that list **change the app's Azure resources**, safely:

* **Adding** a resource is automatic. On `ci` it happens on the push that
  edits the descriptor; on other environments, when that build is
  **promoted** to them. The resource is created *before* the code that
  needs it is deployed.
* **Removing** a resource never happens by accident. The new code is
  deployed first; the resource (and its data) is deleted only when someone
  confirms that exact removal for that environment, and only once the
  environment is healthy on code that no longer uses it.

One path does all of it: today's `create-environment` workflow, run with
"the resources this environment should have". Re-running it is already safe
(it only applies differences), so the new work is mostly *deciding that
list* and *refusing deletions that weren't confirmed*.

## Workflow

```mermaid
flowchart TD
  D[descriptor.yaml changes<br/>developer push, or update_service] --> B[build-and-deploy in app-src]
  B --> C{ci resources differ<br/>from ci's instance.yaml?}
  C -- no --> T[bump ci image tag<br/>as today]
  C -- yes --> R[dispatch create-environment ci<br/>resources = applied + added]
  R --> E[terraform: create additions<br/>SQL user step, render, deploy]
  E --> P{anything removed?}
  P -- no --> Done[done]
  P -- yes --> W[ci shows 'pending removal: X'<br/>old resource still there]
  W --> U[update_service confirmRemove=X env=ci<br/>API checks ci is Healthy on new image]
  U --> X[create-environment ci<br/>resources = descriptor, confirm_remove=X<br/>terraform destroys X]
  PR[promote ci → qa via API] --> Q[same as R/E for qa,<br/>removals wait for confirmation]
```

## Work items

| # | Item | Where |
|---|---|---|
| 4b.1 | `wf-create-environment`: input `confirm_remove`; refuses to drop a type the env has applied (from `instance.yaml`) unless listed there; records `resources` + `pendingRemoval` + descriptor SHA in `instance.yaml` | platform-infra |
| 4b.2 | `wf-build-and-deploy`: compare the pushed descriptor with ci's `instance.yaml`; same → bump tag (today); different → dispatch `create-environment ci` with *applied ∪ descriptor* and this image (U1) | platform-infra |
| 4b.3 | `promote` (API job): read the descriptor at the image's SHA; same resources → today's tag copy; different → `create-environment <to>` with *applied ∪ descriptor* and `image_from` | platform-api |
| 4b.4 | `update_service(app, resources?, env?, confirmRemove?)`: changes the descriptor (commit to `<app>-src` main) and/or confirms a pending removal on one env after checking that env is Healthy on its current image (U2) | platform-api |
| 4b.5 | `get_service_status`: per env, applied resources and `pendingRemoval` | platform-api |
| 4b.6 | Removal safety: storage blob soft delete (7 days); Key Vault soft-deleted, not purged, on a resource removal (full teardown still purges); the removal job prints the per-type recovery note (SQL point-in-time restore command; Service Bus/Redis contents are lost) | modules, workflows |
| 4b.7 | Backfill: existing envs' `instance.yaml` get `resources` (render already writes it; verify) | gitops |
| 4b.8 | Docs: process page `update-an-app.md`; prerequisite P10 if U1 = new app | platform-infra |

## Decisions (need your answer)

* **U1. How a push in `<app>-src` starts a Terraform run in `<app>-infra`.**
  The src build can't dispatch another repo's workflow with its own token.
  *Recommended:* a third GitHub App, **`launchpad-env-dispatcher`**
  (Actions: read & write only), installed on **selected repositories**;
  platform-api adds each new `<app>-infra` to the installation at scaffold
  (its PAT can do that), so the key can dispatch workflows only in app infra
  repos, never in `launchpad-platform-infra`. One manual prerequisite (P10:
  create the app, like P6/P7). *Alternative:* no new app; a build whose
  descriptor changed **skips** the ci deploy and tells you to run
  `update_service`/`create_environment`, so not automatic.
* **U2. Where the "is it healthy before deleting" check runs.** *Recommended:*
  in platform-api (it already reads ArgoCD in-cluster), as part of
  `update_service confirmRemove`. CI never needs cluster access, and the
  removal itself is the same `create-environment` run. *Alternative:* CI
  waits for health, which needs a new AKS read role for
  `launchpad-app-workflows`.
* **U3. Promote from the GitHub UI** (the `promote.yml` button in
  `<app>-infra`) when the resources differ. *Recommended:* it fails with
  "resources differ; promote via the API" (the button keeps working for
  plain image promotions). *Alternative:* it reads the descriptor itself,
  which needs read access to `<app>-src` (another app permission).

## Rollout (needs you)

1. Answer U1–U3. If U1 is the app: create `launchpad-env-dispatcher` (steps
   will be in `prerequisites.md` P10) and seed its ID and key.
2. Push the repos; tag **v0.5.0**; bump `orders-service`.
3. Prove it on `orders-service`: add `redis` to its descriptor → `ci` gets
   Redis on that push, `qa` doesn't; promote → `qa` gets it; remove it →
   both show "pending removal"; confirm on `ci` → `ci`'s Redis deleted,
   `qa`'s still there; confirm on `qa`.

## Verify items

* [verify] Adding a repo to an app installation with a classic PAT
  (`PUT /user/installations/{id}/repositories/{repo_id}`) works for a
  personal-account installation.
* [verify] Blob soft delete and Key Vault soft delete settings in azurerm 4.x.
* [verify] SQL point-in-time restore of a *deleted* database needs the
  server to still exist (a removal deletes the server too in our module).
