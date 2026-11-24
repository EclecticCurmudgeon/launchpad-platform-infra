# Connect an MCP client (Claude Code, Inspector, an agent)

> **In one sentence:** mint a one-hour token with one command and point any
> MCP client at `https://api.launchpad.grot.io/mcp`.

## Executive summary

The platform's tools (`scaffold_service`, `create_environment`, `promote`,
`deploy`, `get_service_status`, `decommission_service`, ...; full list in
launchpad-platform-api `docs/mcp-api/tools.md`) are an MCP server hosted in
AKS. A client proves who it is with an Entra token for the
`launchpad-agent-caller` app; `scripts/get-caller-token.sh` mints one from a
Terraform-managed secret in Key Vault, so nobody handles the secret. The
endpoint is behind the IP allowlist, so it works from your machine.

## How it works

```mermaid
flowchart LR
  A[get-caller-token.sh] --> B[Key Vault:<br/>caller id and secret]
  B --> C[Entra: 1-hour<br/>access token]
  C --> D[MCP client<br/>Bearer token]
  D --> E[api.launchpad.grot.io/mcp<br/>tools/list, tools/call]
```

1. **You run `scripts/get-caller-token.sh`.** It reads the
   `launchpad-agent-caller` app's id and secret from Key Vault (Terraform
   created and rotates them), so you never handle the secret.
2. **Entra issues a one-hour token** for the platform API.
3. **You point the client at the endpoint** with that token: transport
   Streamable HTTP, URL `https://api.launchpad.grot.io/mcp`.
4. **The API checks every request**: a valid token from an allowed caller.
5. **You call tools.** Long ones return a job id; follow with `get_job`.

The design behind this, reusable for other workloads: [MCP/API platform
service pattern](../patterns/mcp-platform-service.md).

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
set -x TOKEN (./scripts/get-caller-token.sh)
```

Client settings: transport **Streamable HTTP**, URL
`https://api.launchpad.grot.io/mcp`, header `Authorization: Bearer $TOKEN`.
Long operations return a job id at once; follow them with `get_job`
([jobs](./jobs.md)).

## Automated vs manual

The caller secret and its rotation are Terraform-managed. Manual: the two
Entra apps on a fresh tenant ([prerequisites](../prerequisites.md) P3), being
on the allowlist, and re-minting the token hourly.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `scripts/get-caller-token.sh` | mints the token |
| | `cluster/entra-apps.tf`, `cluster/identity.tf` | the API and caller apps; the caller secret in Key Vault, rotated by Terraform |
| `launchpad-platform-api` | `src/auth/entraAuth.ts`, `src/auth/authorize.ts` | token check and caller allow list (`PLATFORM_API_ALLOWED_CLIENTS`) |
| | `docs/mcp-api/tools.md` | every tool and its inputs (generated) |
| | `docs/auth.md` | setting up the Entra apps |

Hosting: [`../platform-api-hosting.md`](../platform-api-hosting.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `401 invalid_token` | the token expired (1 hour): mint a new one |
| Connection times out | your IP changed: [update the allowlist](./ingress-allowlist.md) |
| Calls after the first fail with a session error | send the `mcp-session-id` header the server returned on `initialize` |
