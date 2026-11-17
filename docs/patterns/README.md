# Reusable patterns

Patterns developed in Launchpad, written so another project can adopt them
without reading the rest of this repo. Each page explains the pattern in
general terms, gives rules with the reasons behind them and the failures
that taught them, and uses Launchpad's real files as the worked example.

| Pattern | Page | Status |
|---|---|---|
| Layered Terraform: bootstrap, platform root, versioned modules, one state per app environment, keyless auth | [terraform.md](./terraform.md) | written 2026-11-17 |
| Pipelines as thin callers of versioned templates (GitHub reusable workflows, Azure DevOps `extends:`), provisioned as code | — | candidate |
| GitOps for many apps (ApplicationSet, then App-of-Apps) | — | candidate |
| MCP/API platform service (tools, jobs, auth) | `launchpad-platform-api/docs/mcp-api/` (evolution Phase 5) | planned |
