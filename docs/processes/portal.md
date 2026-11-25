# The portal (forms for every platform operation)

> **In one sentence:** `https://portal.launchpad.grot.io` gives you a form
> for every platform operation, a live view of every app and its
> environments, and a jobs page, after an Entra sign-in that only you pass.

## Executive summary

The portal is the browser face of the same operations agents use over MCP.
It asks the API for its tool list and builds a form from each tool's input
schema, so dropdowns, required fields and validation come from the tools
themselves and a new tool gets a form without portal work. The **Apps** page
shows each environment's live ArgoCD health, image, resources and pending
removals, with buttons that open a prefilled form (deploy, promote, change
resources, confirm a removal, destroy), and an **ArgoCD ↗** link per
environment (also in each job's Activity panel). **Change resources** opens
with the app's current resource types ticked (from `descriptor.yaml`), so
you only add or untick. The **Jobs** page follows long
operations step by step, with links to their pipeline runs (Azure DevOps or
GitHub Actions). Destructive forms
need the app name typed before Run.

## How it works

```mermaid
flowchart LR
  A[browser] --> B[oauth2-proxy:<br/>Entra sign-in]
  B --> C[platform-api<br/>serves /portal/]
  C --> D[forms built from<br/>tools/list]
  D --> E[Run: tools/call<br/>with your token]
```

1. **You open `https://portal.launchpad.grot.io`.** oauth2-proxy sends you
   to Entra; only users assigned to the portal app get through.
2. **oauth2-proxy forwards your requests** to platform-api with your access
   token (scope `Platform.Operate`).
3. **The portal asks for the tool list** and builds a form from each tool's
   input schema, so every operation has a form and a new tool gets one
   automatically.
4. **The Apps page** shows each environment's live health, image, resources
   and pending removals, with buttons that open prefilled forms; the
   **Jobs** page follows long operations.
5. **Run calls the same MCP tool** an agent would, with your token. The API
   checks it is the portal app, the scope, and that your user or group is
   allowed. Destructive forms need the name typed first.

## Run it

Open https://portal.launchpad.grot.io (your IP must be on the allowlist,
see [ingress allowlist](./ingress-allowlist.md)). Sign in with your Entra
account.

## Automated vs manual

All automated by **Apply Cluster** (`cluster/portal.tf`: Entra app
`launchpad-portal`, the `Platform.Operate` scope on `launchpad-platform-api`
with the portal pre-authorized, so no consent prompt; oauth2-proxy; the
Ingress) and platform-api's own build (the React app is built into its
image). Adding another person: put them in the Entra group
`launchpad-platform-admins` ([platform admins](./platform-admins.md); one
command, no apply).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `portal/` (React + Vite): `src/SchemaForm.tsx` (form from a tool schema), `src/mcp.ts` (MCP calls), `src/EnvironmentPanel.tsx`, `src/Activity.tsx` | the portal |
| | `src/http/app.ts` | serves `/portal/` |
| | `src/auth/authorize.ts` | user-token rules (portal client, scope, allowed users and groups) |
| `launchpad-platform-infra` | `cluster/portal.tf` | the portal Entra app, scope `Platform.Operate`, oauth2-proxy (Helm) and its Secret |
| | `scripts/add-platform-admin.sh` | gives a person access ([platform admins](./platform-admins.md)) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Entra says you're not assigned, or 403 after sign-in | Not in `launchpad-platform-admins` (or signed in before being added: sign out and in) ([platform admins](./platform-admins.md)) |
| Page loads, every action says 403 | Your object id isn't in `PLATFORM_API_ALLOWED_USERS`, or the token lacks `Platform.Operate`; API logs show `rejected token` with the reason |
| "Your sign-in expired" | Reload the page |
| Switch account | **Sign out** (top right) ends the portal and the Entra session, then sign in with the other account |
| Sign-in ends in HTTP 500 | oauth2-proxy logs; "could not get claim groups … Invalid audience" means `skip_claims_from_profile_url` is missing (ledger 53) |
| Login loops | oauth2-proxy logs (`kubectl logs deploy/oauth2-proxy -n launchpad-platform`); redirect URI must be `https://portal.launchpad.grot.io/oauth2/callback` |
| A new app shows "creating… view job", or isn't listed yet | Normal while `scaffold_service` runs (~10 min): the app gets its own card only when its deployment record is committed (the last step). Follow the job |
| Health "waiting for ArgoCD"; the app's address says "no available server" | Normal for up to ~3 minutes after the deployment record is committed: ArgoCD polls Git, and until it creates the Application there's no route (that message is Traefik's). If it lasts longer, check that `applications/{app}/{env}/application.yaml` exists in `launchpad-gitops` and the root Application `launchpad-apps-root` is Synced (ArgoCD UI or `kubectl get application -n argocd`) |
| Health "waiting for ArgoCD" on every environment, for a long time | The API can't read ArgoCD Applications (Role `platform-api-read-applications`) |
| Cost "no data yet" | Azure cost data is ~1 day behind: a new environment shows from the day after it's created. Cost queries can also take a few seconds ("…") |
