# Launchpad demo guide (v2)

> **In one sentence:** a 45-60 minute walk through Launchpad from the
> portal: create an app, ship code to it, add an environment and a database,
> roll back, ask the chat to do things, and remove it all again.

## Executive summary

Launchpad turns "I need a new service" into a running, monitored app on
Azure in about 10 minutes, without tickets: its own GitHub repos, its own
Azure resources per environment (storage, Key Vault, SQL, Service Bus,
Redis, all passwordless), a URL with TLS, continuous deployment to `ci`,
and promotion of the exact same build to other environments. Everything is
done from one portal (forms, live status, a live view of each operation,
and a chat that drafts operations for you to run) or by an AI agent over
MCP, with every action checked against your identity and logged. This guide
is the demo script; the platform itself is set up once (see "Fresh
platform" at the end). Presenting to a room instead? The
[demo kit](./demo-kit/README.md) has the slides, talk track and handouts.

```mermaid
flowchart LR
  P[Portal / chat / agent] --> API[platform-api]
  API --> GH[GitHub: the app's repos]
  GH --> PL[Pipelines: Azure DevOps or GitHub Actions]
  PL --> AZ[Azure: per-env resources via Terraform]
  PL --> GO[launchpad-gitops: applications/app/env/]
  GO --> CD[ArgoCD root app] --> K[AKS: app-env namespace]
  K --> U[https://app-env.launchpad.grot.io]
```

## 0. Before the demo (5 minutes)

1. **Reachability:** the portal must answer from your network. If the
   ingress allowlist has been narrowed (GitHub variable `ALLOWED_CIDRS`), add
   your network from `launchpad-platform-infra` (fish); note that it replaces
   the list with your current IP:
   ```fish
   cd ~/code/launchpad/launchpad-platform-infra; ./scripts/allow-my-ip.sh
   ```
2. **Platform healthy:** open https://portal.launchpad.grot.io, sign in, and
   check **Apps**: every environment Synced / Healthy. (ArgoCD itself:
   https://argocd.launchpad.grot.io.)
3. **Pick a demo app name** that doesn't exist yet, e.g. `demo-<date>`
   (lowercase, letters/digits/hyphens). Names are reused safely only after
   a decommission.
4. **Costs:** an app environment with storage + Key Vault is cents per day;
   SQL (serverless, auto-pauses), Service Bus Basic and Redis B0 add about
   $1-2/day together while they exist; a chat turn is a fraction of a cent.
   Decommission at the end (section 10).

## 1. Scaffold an app (about 10 minutes)

Portal → **Apps → New app** (or **Run → scaffold_service**): `appName` =
your demo name, `resources` = `storage`, `keyvault`. Two choices worth
showing (defaults in brackets):
* `pipelines` (`azure-devops`) or `github`: where the app's build and
  environment pipelines run. The repos are on GitHub either way.
* `repoLayout` (`split`: `<app>-src` + `<app>-infra`) or `single`: one repo
  `<app>` with the infrastructure in `infrastructure/`.

**Run**. The **Jobs** page opens on the job. Under **Activity** you watch it
live: the first build (`az acr build`), `create-environment` (Terraform, then
the gitops commit), and the `ci` namespace's pods starting, with their
events. With Azure DevOps the runs also appear in the `grot-launchpad`
project under Pipelines.

Show: `https://<app>-ci.launchpad.grot.io/` (JSON hello),
`/health/dependencies` (storage and Key Vault reached as the environment's
own identity), on GitHub the new repos (`<app>-src` / `<app>-infra`, or
`<app>`), and in `launchpad-gitops` the deployment record
`applications/<app>/ci/` (`application.yaml`, `values.yaml`,
`instance.yaml`): ArgoCD's root Application `launchpad-apps-root` turned that
file into the `<app>-ci` Application.

## 2. Ship a change (about 3 minutes)

Edit the message in `src/Program.cs` (in `<app>-src`, or `<app>` for the
single layout) and push to `main` (any Git client, or GitHub's web editor).
The build pipeline builds the image once
and deploys it to `ci`; the Apps page shows the new image tag, Synced /
Healthy, within a few minutes.

## 3. Promote to a new environment (about 5 minutes)

**Apps → ci row → Promote from here**, `to` = `staging`. `staging` doesn't
exist, so it's **created** with ci's exact image (same commit, no rebuild).
Watch the Activity panel; then open `https://<app>-staging.launchpad.grot.io/`.

## 4. Add a database (about 10 minutes)

**Apps → Change resources**: tick `sql` as well. The platform commits the
change to `descriptor.yaml`; that build creates the SQL database in `ci`
**before** deploying the code, including a database user for ci's own
identity (no passwords anywhere). `staging` is untouched until you promote
to it again, which adds its own database. Show `/health/dependencies`:
`sql: connected as <ci's identity>`.

## 5. Roll back (1 minute)

**Run → deploy**: `appName`, `commit` = an earlier commit of `<app>-src`
(GitHub → Commits). The image already exists, so there's no rebuild: ci is
back on that commit in about 30 seconds.

## 6. Ask the chat (3 minutes)

**Chat → New conversation**:
* "What's running in staging for `<app>`?" Claude drafts a status lookup;
  **Run** it, and it summarises.
* "Promote ci to staging." A promote draft appears, prefilled; Run or Skip.
* "Destroy staging." The draft shows the typed confirmation: **Skip**.

Every draft runs only on your click, with your identity, logged by name.

## 7. Remove the database again (5 minutes)

**Change resources**: untick `sql`. Nothing is deleted yet: each
environment shows **pending removal: sql**. On the ci row, **Confirm
removal…**: the platform checks ci is healthy on code that no longer uses
it, then deletes it. Show that `staging` still has its database until you
confirm there too.

## 8. Show the guard rails (2 minutes)

* Destructive forms need the app name typed.
* `decommission_service` does a **dry run** by default.
* Cluster changes: Plan Cluster, then Apply Cluster only applies that
  exact reviewed plan ([cluster apply](./processes/cluster-apply.md)).

## 9. Agents (optional, 3 minutes)

The same operations over MCP: see
[connect an MCP client](./processes/connect-mcp-client.md) (e.g. Claude Code
or MCP Inspector with a token from `scripts/get-caller-token.sh`).

## 10. Clean up (about 10 minutes)

**Apps → Decommission…** (dry run first: it lists repos, environments,
credentials, pipelines and the gitops folders), then again with `dryRun` off and the
name typed. Each environment's resource group and namespace are deleted,
then the repos.

## Timings and what can go wrong

| Step | Typical time | If it fails |
|---|---|---|
| Scaffold | 8-12 min (SQL/Redis add ~8 min) | Jobs → Activity shows the failing step and its log; [scaffold](./processes/scaffold-service.md) |
| Push → ci | 3-5 min | [continuous deployment](./processes/continuous-deployment.md) |
| Promote (new env) | 4-6 min | [promote](./processes/promote.md) |
| Add SQL | 8-10 min | [update an app](./processes/update-an-app.md), [resources](./resources.md) (SQL region) |
| Deploy existing commit | < 1 min | [deploy](./processes/deploy.md) |
| Portal sign-in | instant | [portal](./processes/portal.md) troubleshooting |

## Fresh platform (one-time, not part of the demo)

[Prerequisites](./prerequisites.md) P0-P12, then
[platform bootstrap](./processes/platform-bootstrap.md) and
[cluster apply](./processes/cluster-apply.md) with `bootstrap=true`. The
v1 guide (manual, laptop-hosted API) is kept in
[`archive/poc-demo-guide-v1.md`](archive/v1/poc-demo-guide-v1.md).
