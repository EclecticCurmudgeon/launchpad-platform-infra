# Reusable patterns

Patterns developed in Launchpad, written so another project can adopt them
without reading the rest of this repo. Each page explains the pattern in
general terms, gives rules with the reasons behind them and the failures
that taught them, and uses Launchpad's real files as the worked example.

| Pattern | Page | Status |
|---|---|---|
| Terraform for the core platform: bootstrap, platform root, reviewed plan/apply, SaaS roots, releasing modules | [terraform-platform.md](./terraform-platform.md) | split out 2026-11-23 (first written 2026-11-17) |
| Terraform for app environments: state per app environment, `app-environment` module, resource modules, consuming releases | [terraform-apps.md](./terraform-apps.md) | split out 2026-11-23 |
| Terraform for app environments, own-`main.tf` pattern: each app repo carries its full environment (RG, identity, a block per resource type) and pins the resource modules; how to choose between the two app patterns and switch | [terraform-apps-own-root.md](./terraform-apps-own-root.md) | 2026-11-25, available (the app template uses the shared module by default) |
| How the two Terraform patterns meet | [terraform.md](./terraform.md) (overview) | 2026-11-23 |
| Pipelines as thin callers of versioned templates (GitHub reusable workflows, Azure DevOps `extends:`), provisioned as code | — | candidate |
| GitOps for many apps (ApplicationSet, then App-of-Apps) | — | candidate |
| MCP/API platform service and its tooling: tools for agents, portal and chat on one implementation, jobs, guard rails, identity, hosting, how to duplicate it for another workload | [mcp-platform-service.md](./mcp-platform-service.md) (code recipe: `launchpad-platform-api/skills/mcp-service/`) | 2026-11-24 |
