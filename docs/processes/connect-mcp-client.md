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

## Workflow

```mermaid
sequenceDiagram
  participant You
  participant KV as Key Vault
  participant Entra
  participant API as api.launchpad.grot.io
  You->>KV: get-caller-token.sh reads caller id/secret
  You->>Entra: client-credentials grant
  Entra-->>You: access token (1 hour)
  You->>API: POST /mcp, Authorization: Bearer
  API-->>You: tools/list, tools/call ...
```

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

## Where things live

`scripts/get-caller-token.sh`; API auth: `launchpad-platform-api/docs/auth.md`;
hosting: [`../platform-api-hosting.md`](../platform-api-hosting.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `401 invalid_token` | the token expired (1 hour): mint a new one |
| Connection times out | your IP changed: [update the allowlist](./ingress-allowlist.md) |
| Calls after the first fail with a session error | send the `mcp-session-id` header the server returned on `initialize` |
