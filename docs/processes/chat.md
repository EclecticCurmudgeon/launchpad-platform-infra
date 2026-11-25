# Chat (Claude drafts, you run)

> **In one sentence:** in the portal's **Chat** tab you ask in plain
> language, Claude drafts the platform operation as a prefilled form, and
> nothing happens until you click Run.

## Executive summary

Chat is a second way into the same operations as the Run page. You write
"promote orders-service from ci to qa" or "what's running in qa?"; Claude
(model `claude-sonnet-5`) replies and, where an operation is needed,
proposes it as a **draft**: the usual form, prefilled, with the usual typed
confirmation for anything destructive. You can edit it, **Run** it or
**Skip** it; once every draft in a reply is answered, the results go back
to Claude so it can explain or suggest the next step. Every operation,
lookups included, waits for your click (owner decision C2), runs with your
own token and is logged under your name. Conversations are saved for you
and deleted after 30 days without activity.

## How it works

```mermaid
flowchart LR
  A[you write a request] --> B[platform-api<br/>sends it to Claude]
  B --> C[Claude replies,<br/>drafts tool calls]
  C --> D[draft forms<br/>in the chat]
  D -->|you click Run| E[same MCP tool,<br/>your token]
  E --> B
```

1. **You write in plain language** in the portal's Chat tab.
2. **platform-api sends the conversation to Claude** with the platform's
   tools as tool definitions (never `set_secret`).
3. **Claude replies and drafts** any operation it needs as a tool call. The
   server never runs it.
4. **Each draft appears as the usual form**, prefilled. You edit, **Run**
   or **Skip** it; Run calls the MCP tool with your own token.
5. **The results go back to Claude** so it can explain or suggest the next
   step. Conversations are saved for you and deleted after 30 days idle.

<details><summary>Detailed flow</summary>

```mermaid
sequenceDiagram
  participant U as You (Chat tab)
  participant A as platform-api /portal/api
  participant C as Claude API
  participant M as MCP tools
  U->>A: your message (+ results of drafts you ran)
  A->>C: system prompt + tool definitions + conversation (cached prefix)
  C-->>A: streamed text, tool calls
  A-->>U: text as it arrives, tool calls become draft cards
  A->>A: save conversation (blob, 30-day retention)
  U->>M: Run a draft (your token, audit log)
  M-->>U: result
  U->>A: results of every draft in the reply
```

</details>

## Run it

Portal → **Chat** → **New conversation**. Examples: "what's running in qa
for orders-service?" (Claude drafts `get_service_status`; Run it), "roll ci
back to commit d9c78e6", "add redis to orders-service".

## Automated vs manual

Automated after [prerequisite P9](../prerequisites.md#p9-anthropic-api-key-phase-6)
(the Anthropic API key) and the cluster apply that creates the
conversation storage. Running any operation is manual by design.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/chat/routes.ts`, `turn.ts`, `tools.ts`, `store.ts` | chat API: turns, streaming, which tools the model sees, saved conversations |
| | `portal/src/ChatPage.tsx`, `portal/src/chat.ts` | the Chat tab |
| `launchpad-platform-infra` | `cluster/chat.tf` | storage account `launchpadchat<suffix>`, container `chat` (`users/<your object id>/<id>.json`), 30-day policy |
| | `cluster/variables.tf` (`chat_model` = `claude-sonnet-5`, `chat_effort` = `medium`) → ConfigMap `platform-api-config` | model settings |
| Key Vault | `anthropic-api-key` ([prerequisite P9](../prerequisites.md)) | the API key |

**What leaves the cluster:** your messages, the tool definitions, and the
results of drafts you ran (app/env names, images, resources, health, job
steps, GitHub links) go to Anthropic's API. No credentials: no tool returns
any. The API logs token counts per turn, never message text.

## Troubleshooting

| Symptom | Fix |
|---|---|
| No Chat tab | Key not seeded or API not restarted since (P9); API log `chat panel off` says which part is missing |
| "The Anthropic API key was rejected" | Re-seed P9 and restart |
| "Claude is rate-limiting us" | Wait a minute; check the key's limits in the Anthropic console |
| "Claude declined this request" | A safety refusal; rephrase |
| Draft was cut off | Ask again, more specifically |
| "This conversation is too long" | Start a new conversation (80-message cap) |
