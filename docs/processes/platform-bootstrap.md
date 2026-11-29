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

## How it works

```mermaid
flowchart LR
  A[you: az login,<br/>gh auth login] --> B[bootstrap-platform.sh<br/>--check]
  B --> C[bootstrap-platform.sh:<br/>creates what's missing]
  C --> D[state storage, identities,<br/>roles, GitHub settings]
  D --> E[Apply Cluster<br/>bootstrap=true]
```

1. **You sign in** to Azure and GitHub on your machine.
2. **`--check` lists what's missing** without changing anything.
3. **The script creates the missing pieces**, checking each first:
   - Terraform state storage (account, container, lock);
   - `launchpad-cluster-apply`, the identity the cluster workflows use, with
     its roles and OIDC trust for `main` and `develop`;
   - `launchpad-app-workflows`, the shared identity apps' pipelines use;
   - the repo's GitHub variables and secrets.
4. **The first cluster apply builds the cluster** (`bootstrap=true`, two
   stages because the cluster must exist before Kubernetes can be planned).
5. **Run the script once more** to grant `AcrPush` on the new registry. On a
   working platform it changes nothing.

<details><summary>Detailed flow</summary>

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

</details>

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

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `scripts/bootstrap-platform.sh` | creates everything the cluster Terraform can't |
| | `.github/workflows/apply-cluster.yml` (`bootstrap=true`) | the first, two-stage cluster apply |
| | `cluster/` | the platform root it applies ([core platform Terraform](../patterns/terraform/core-platform.md)) |
| Azure | `launchpad-tfstate-rg` (state), Entra apps `launchpad-cluster-apply`, `launchpad-app-workflows` | what the script creates |

Cluster reference: [`../cluster.md`](../cluster.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Insufficient privileges" creating apps or the directory role | P0: you need Entra admin rights |
| `--check` reports a role missing that you know exists | role assignments take a minute to list; re-run |
| AcrPush reported "later" | expected before the first apply; re-run after it |

Verified 2026-10-30: `--check` against the live environment recognised every
existing item.
