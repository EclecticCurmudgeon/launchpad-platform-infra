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

## Workflow

```mermaid
flowchart LR
  A[push / PR touching .github/workflows or scripts] --> B[check-log-hygiene.sh]
  B --> C[actionlint container]
  C --> D{pass?}
  D -->|no| E[annotations on the offending lines]
```

## Run it

Locally: `./scripts/check-log-hygiene.sh [files or dirs]` (defaults to `.github/workflows`).

## Automated vs manual

Automated.

## Where things live

`.github/workflows/lint-workflows.yml`, `scripts/check-log-hygiene.sh`;
rules: [`../architecture/09-platform-v2-design.md`](../archive/v2-build/09-platform-v2-design.md) §5.4.
