# Workflow lint (log hygiene)

> **In one sentence:** every change to a workflow is checked automatically
> for mistakes that would leak secrets into logs.

## Executive summary

GitHub masks registered secrets in logs, but not everything derived from
them, and a single `set -x` prints every value. **Lint Workflows** runs on
each push touching workflows or scripts: a log-hygiene check (no `set -x`,
no printed secrets, no sensitive `terraform output`, masked Key Vault reads)
and `actionlint` (syntax, expressions, shellcheck). A reviewed exception is
marked on its line with `# hygiene: allow <reason>`.

## How it works

```mermaid
flowchart LR
  A[push or PR touching<br/>workflows or scripts] --> B[check-log-hygiene.sh]
  B --> C[actionlint]
  C --> D{pass?}
  D -- no --> E[annotations on<br/>the offending lines]
```

1. **A push or PR touches** `.github/workflows/` or `scripts/`.
2. **The log-hygiene check runs**: no `set -x`, no printed secrets, no
   sensitive `terraform output`, Key Vault reads masked.
3. **actionlint runs**: syntax, expressions and shellcheck.
4. **Failures are annotated** on the lines. A reviewed exception is marked
   on its line with `# hygiene: allow <reason>`.

## Run it

Locally: `./scripts/check-log-hygiene.sh [files or dirs]` (defaults to `.github/workflows`).

## Automated vs manual

Automated.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `.github/workflows/lint-workflows.yml` | the workflow |
| | `scripts/check-log-hygiene.sh` | the hygiene rules (run locally: `./scripts/check-log-hygiene.sh [paths]`) |

Rule background: [archive/v2-build/09-platform-v2-design.md](../archive/v2-build/09-platform-v2-design.md) §5.4.
