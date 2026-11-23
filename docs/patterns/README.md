# Reusable patterns

Patterns developed in Launchpad, written so another project can adopt them
without reading the rest of this repo. Each page explains the pattern in
general terms, gives rules with the reasons behind them and the failures
that taught them, and uses Launchpad's real files as the worked example.

| Pattern | Page | Status |
|---|---|---|
| Terraform for the core platform: bootstrap, platform root, reviewed plan/apply, SaaS roots, releasing modules | [terraform-platform.md](./terraform-platform.md) | split out 2026-11-23 (first written 2026-11-17) |
| Terraform for app environments: state per app environment, `app-environment` module, resource modules, consuming releases | [terraform-apps.md](./terraform-apps.md) | split out 2026-11-23 |
| How the two Terraform patterns meet | [terraform.md](./terraform.md) (overview) | 2026-11-23 |
| Pipelines as thin callers of versioned templates (GitHub reusable workflows, Azure DevOps `extends:`), provisioned as code | — | candidate |
| GitOps for many apps (ApplicationSet, then App-of-Apps) | — | candidate |
| MCP/API platform service (tools, jobs, auth) | `launchpad-platform-api/docs/mcp-api/` (evolution Phase 5) | planned |
