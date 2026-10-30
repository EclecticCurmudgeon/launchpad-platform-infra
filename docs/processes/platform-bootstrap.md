# Platform bootstrap

> **In one sentence:** one idempotent script creates everything that must
> exist before the first cluster apply, then optionally runs it.

## Executive summary

Before GitHub Actions can build the cluster, a few things have to exist that
the cluster's own Terraform can't create: somewhere to keep Terraform state,
the identity the workflow logs in as (with its roles), the shared identity
generated apps use, and the repo's GitHub settings.
`scripts/bootstrap-platform.sh` creates all of it, checking each item first,
so it is safe to run on a fresh subscription or on a working one (where it
changes nothing). `--check` reports without changing anything.

## Workflow

```mermaid
flowchart TD
  A[You: az login, gh auth login] --> B[bootstrap-platform.sh --check]
  B -->|missing items listed| C[bootstrap-platform.sh]
  C --> C1[1. state storage]
  C --> C2[2. launchpad-cluster-apply + roles + OIDC]
  C --> C3[3. launchpad-app-workflows + roles]
  C --> C4[4. GitHub variables/secrets]
  C4 --> D{--apply?}
  D -->|yes| E[Apply Cluster Infrastructure]
  E --> F[re-run once: AcrPush on the new ACR]
```

## Run it

```fish
cd ~/code/launchpad/launchpad-platform-infra
./scripts/bootstrap-platform.sh --check   # report only
./scripts/bootstrap-platform.sh           # create what's missing
./scripts/bootstrap-platform.sh --apply   # ...and run Apply Cluster
```

Names already set as GitHub variables are reused; an environment variable of
the same name (e.g. `APP_TF_STATE_SA=...`) overrides both.

## Automated vs manual

| Automated by the script | Manual (see [prerequisites](../prerequisites.md)) |
|---|---|
| state RGs/accounts/containers; both CI identities, their OIDC credential, Azure roles, the Application Administrator directory role; GitHub variables; `ALLOWED_CIDRS` (your current IP) | P0 rights, P1 tools, P2 Cloudflare token (the script prompts for it), P4 admin consent (printed at the end), P5–P7 external secrets |

## Where things live

`scripts/bootstrap-platform.sh`; cluster identity reference: [`../cluster.md`](../cluster.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Insufficient privileges" creating apps or the directory role | P0: you need Entra admin rights |
| `--check` reports a role missing that you know exists | role assignments take a minute to list; re-run |
| AcrPush reported "later" | expected before the first apply; re-run after it |

Verified 2026-10-30: `--check` against the live environment recognised every
existing item.
