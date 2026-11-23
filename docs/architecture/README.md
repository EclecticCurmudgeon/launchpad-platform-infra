# Architecture and project context

For how Launchpad works today, read [how-launchpad-works.md](../how-launchpad-works.md).
This folder holds the background and the working notes:

| Page | Read it for |
|---|---|
| [01-project-context.md](./01-project-context.md) | why the project exists: the real organization's problem and the decisions that shaped everything |
| [02-production-target-architecture.md](./02-production-target-architecture.md) | the production-scale design this POC proves |
| [08-claude-code-handoff.md](./08-claude-code-handoff.md) | picking up the work: current state, rules of engagement, tooling quirks, name catalog, backlog, the gotcha ledger |

Each repo also has a `CLAUDE.md`; the canonical one is
`launchpad-platform-infra/CLAUDE.md`.

Older material (the v1 design, the v2 build plans, the build log) is in
[archive/](../archive/README.md).

## Documentation in the other repos

- `launchpad-platform-api/docs/`: the API, MCP tools, portal, chat
  (`docs/mcp-api/` for the MCP architecture and tool reference).
- `launchpad-app-infra-template/docs/`, `launchpad-dotnet-app-template/docs/`:
  the two app templates.
- `launchpad-gitops/docs/`: the App-of-Apps layout (`applications/<app>/<env>/`).
