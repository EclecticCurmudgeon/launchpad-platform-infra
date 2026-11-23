# 14 — Phase 6 plan: chat panel (draft, then you confirm)

**Status:** decisions accepted 2026-10-31: **C1 alternative
(`claude-sonnet-5`, cost)**, **C2 alternative (every tool call, lookups
included, needs a click)**, **C3 alternative (conversations saved per user,
30-day retention)**, C4 as recommended (streaming). Effort `medium` (chat;
cost). Refusal fallbacks dropped: that default is for Opus/Fable; refusals
are shown in the panel. **Done and verified live 2026-11-01** (storage fix: ledger 54).
Process page: [`../processes/chat.md`](../../processes/chat.md). Design: [`09-platform-v2-design.md` §8.2](09-platform-v2-design.md).
Needs prerequisite **P9** (Anthropic API key).

## Executive summary

A chat panel in the portal: you write what you want in plain language
("create a qa environment for orders-service", "what's running in qa?",
"roll ci back to yesterday's build") and Claude answers. When an answer
needs a platform operation, Claude **drafts** it: the panel shows the same
prefilled form the Run page would, and nothing happens until you check it
and click **Run**. The result goes back into the conversation so Claude
can follow up ("qa is healthy on 7e58b88"). Claude never holds your
credentials and can never start a change by itself; the operations still
go through the same API, token check and audit log as the forms.

## Workflow

```mermaid
sequenceDiagram
  participant U as You (portal)
  participant A as platform-api /portal/chat
  participant C as Claude API
  participant M as MCP tools (same API)
  U->>A: message + conversation so far
  A->>C: system prompt + tool definitions (from the MCP tools) + messages
  C-->>A: text and/or tool_use
  alt read-only tool (C2)
    A->>M: run it (list_apps, get_service_status, get_job)
    M-->>A: result
    A->>C: tool_result, continue
  end
  A-->>U: streamed text; a write tool comes back as a DRAFT
  U->>U: prefilled form, edit, click Run (typed confirm if destructive)
  U->>M: tools/call (your token, audit-logged)
  M-->>U: result / job id
  U->>A: tool_result into the conversation
  A->>C: Claude summarizes / suggests next step
```

## Work items

| # | Item | Where |
|---|---|---|
| 6.1 | P9: Anthropic API key seeded to Key Vault `anthropic-api-key` (prerequisite already written); platform-api reads it like its other secrets; chat is off (panel hidden) without it | prerequisites, platform-api config |
| 6.2 | `POST /portal/chat`: user callers only (same token check as `/mcp`); `@anthropic-ai/sdk` streaming request; tool definitions generated from the registered MCP tools' schemas (one source of truth); fixed system prompt (what Launchpad is, draft-don't-act, ask when unsure, never invent app/env names: look them up); server-side **refusal fallbacks** on (`fallbacks: "default"`) and `stop_reason` handled; prompt caching on tools + system prompt | platform-api `src/chat/` |
| 6.3 | ~~Read-only tools run server-side~~ (C2 alternative): every tool call ends the turn as a draft; Run or Skip each, then the results go back to Claude | platform-api |
| 6.7 | Conversation storage (C3 alternative): storage account `launchpadchat<suffix>`, container `chat`, Entra-only (shared keys off), Blob Data Contributor for platform-api's identity on the container only, lifecycle rule deletes blobs idle 30 days | cluster/chat.tf, platform-api `src/chat/store.ts` |
| 6.4 | Chat panel (React): streamed text, draft cards that open the existing `SchemaForm` prefilled, Run → existing MCP call → result appended as `tool_result`; conversation kept append-only (required for thinking blocks) | platform-api `portal/` |
| 6.5 | Limits: max tokens per turn, max read-only rounds, conversation length cap with a "start over" button; usage (tokens) logged per turn, never message text | platform-api |
| 6.6 | Docs: process page `chat.md`; P9 status; data-sent-to-Anthropic note | platform-infra |

## Decisions (accepted 2026-10-31; see Status for the choices)

* **C1. Model.** *Recommended:* **`claude-opus-5`** (most capable current
  Opus; $5 / $25 per million input/output tokens) with adaptive thinking.
  *Alternative:* `claude-sonnet-5` ($2 / $10), cheaper and faster, a
  little less careful on multi-step requests. Either is one config value
  (`CHAT_MODEL`) you can change later. Rough POC cost either way: cents per
  conversation (inferred; the tool list and system prompt are cached).
* **C2. Read-only tools without a click.** *Recommended:* Claude may run
  `list_apps`, `get_service_status` and `get_job` itself, so it can answer
  "what's in qa?" and fill drafts with real names; **every other tool is a
  draft you must Run**. *Alternative:* every tool call, including reads,
  waits for a click.
* **C3. Where conversations live.** *Recommended:* only in your browser tab
  (gone on reload or "start over"); the API stores nothing. *Alternative:*
  saved server-side per user (needs storage the platform doesn't have).
* **C4. Streaming replies.** *Recommended:* stream Claude's text as it's
  written (thinking can take several seconds; you see progress).
  *Alternative:* show the whole reply at once (simpler, feels slower).

## What leaves the cluster

Sent to Anthropic's API: your messages, the tool definitions, and the
results of the read-only tools (app and environment names, image tags,
resource types, health, job steps and GitHub links). No secrets: no tool
returns credentials, and the API key itself stays in Key Vault and the
API's memory.

## Rollout (needs you)

1. Answer C1–C4.
2. P9: create the key and seed it (`prerequisites.md` P9).
3. Push; platform-api redeploys (no cluster or template change expected,
   so no new platform tag unless something in the workflows changes).
4. Prove it in the browser: "what's running in qa?" (answers from live
   status), "promote ci to qa" (a draft appears; Run it), "destroy qa"
   (draft with typed confirmation; cancel it).

## Verify items

* [verify] Tool definitions generated from the MCP tools' zod schemas are
  accepted as Claude tool `input_schema`s (JSON Schema shape, `strict`
  where possible).
* Locally verified: cluster Terraform validates; API typecheck + 25 tests
  (5 new for the turn logic); the 10 MCP tools convert to Claude tool
  definitions (~9 KB, cached); portal build; with chat off the API starts,
  `/portal/api/chat/status` needs a token and the chat routes don't exist.
* [verify] `azurerm_storage_container` via `storage_account_id` creates the
  container through ARM with shared keys off.
* [verify] The browser-held conversation replays thinking blocks
  unchanged (append-only; no edits to earlier turns).

## Live proof (2026-11-01)

| Check | Result |
|---|---|
| Apply Cluster | first attempt failed (provider's storage availability check used a key; ledger 54); after the fix: 7 added, 2 changed, 1 destroyed (the tainted account) |
| Storage | `launchpadchatsgpsa0`, shared keys off, lifecycle rule deletes blobs not modified for 30 days |
| API | restarted with `claude-sonnet-5`, effort `medium`; no "chat panel off" |
| Owner in the browser | lookup drafted (`list_apps`), run, answered; `promote` drafted and handled; owner: "everything looks good" |
| Token use (API log, 6 turns) | first turn writes ~4.2K tokens to the cache (tools + system prompt); later turns read 4.2-5K cached and write only the new turn (52-362); output 38-239. Estimated cost for the whole session ≈ $0.02 at Sonnet 5 rates (inferred from the token counts) |
