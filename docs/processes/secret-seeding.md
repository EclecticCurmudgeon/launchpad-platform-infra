# Seed platform secrets

> **In one sentence:** values that only a website can issue (GitHub,
> Anthropic) go into the platform Key Vault once, by workflow or by script.

## Executive summary

Terraform generates every secret Azure can (app passwords, OIDC client
secrets). The few that come from outside, like a GitHub token or a GitHub
App's private key, are put into the platform Key Vault once, and everything
reads them from there. There are two equivalent ways: store the value as a
`SEED_*` GitHub secret and run **Seed Platform Secrets**, or run
`scripts/seed-platform-secrets.sh` with hidden prompts. Values never appear
in logs or on a command line.

## How it works

```mermaid
flowchart LR
  A[GitHub secret SEED_NAME<br/>then Seed Platform Secrets] --> KV[(platform<br/>Key Vault)]
  B[seed-platform-secrets.sh<br/>hidden prompts] --> KV
  KV --> C[platform-api, ArgoCD,<br/>pipelines read it]
```

1. **Terraform creates every secret it can** (app passwords, OIDC client
   secrets). Only values from outside (a GitHub token, a GitHub App's
   private key, the Anthropic key) need seeding.
2. **You put a value in the platform Key Vault once**, either way:
   - store it as a `SEED_<NAME>` GitHub secret and run **Seed Platform
     Secrets**; or
   - run `scripts/seed-platform-secrets.sh`, which prompts with hidden input
     and grants itself Secrets Officer only while it writes.
3. **Everything reads it from Key Vault**: platform-api at startup, ArgoCD
   through the CSI driver, Azure DevOps through the linked variable group.
   Values never appear in logs or on a command line.

## Run it

```fish
# workflow path (example: the gitops-writer key)
gh secret set SEED_GITOPS_WRITER_PRIVATE_KEY -R EclecticCurmudgeon/launchpad-platform-infra < key.pem
gh workflow run seed-platform-secrets.yml -R EclecticCurmudgeon/launchpad-platform-infra
```

Supported names: `github-token`, `module-reader-app-id`/`-private-key`,
`gitops-writer-app-id`/`-private-key`, `anthropic-api-key`,
`argocd-gitops-repo-username`/`-password`, `argocd-auth-token`. Unset ones are
skipped. Values that consumers load at startup need a restart afterwards
(e.g. `kubectl rollout restart deploy/platform-api -n launchpad-platform`).

## Automated vs manual

Creating each value at its source is manual ([prerequisites](../prerequisites.md)
P5–P9); getting it into Key Vault is automated.

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `.github/workflows/seed-platform-secrets.yml` | workflow path |
| | `scripts/seed-platform-secrets.sh` | script path |
| | `cluster/keyvault.tf` | the platform Key Vault and who may read it |
| | `docs/secrets.md` | inventory: every secret, where it lives, who reads it |

## Troubleshooting

| Symptom | Fix |
|---|---|
| A value shows `skip` | its `SEED_*` secret isn't set on `launchpad-platform-infra` |
| Script path `Forbidden` | grant yourself Key Vault Secrets Officer first (see [`../secrets.md`](../secrets.md)) |
