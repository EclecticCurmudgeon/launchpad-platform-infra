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

## Workflow

```mermaid
flowchart LR
  subgraph W[Workflow path]
    W1["gh secret set SEED_<NAME>"] --> W2[Seed Platform Secrets]
  end
  subgraph S[Script path]
    S1[seed-platform-secrets.sh<br/>hidden prompts] --> S2[temporary Secrets Officer]
  end
  W2 --> KV[(Platform Key Vault)]
  S2 --> KV
  KV --> API[platform-api, ArgoCD, ...]
```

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

## Where things live

`.github/workflows/seed-platform-secrets.yml`,
`scripts/seed-platform-secrets.sh`; inventory [`../secrets.md`](../secrets.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| A value shows `skip` | its `SEED_*` secret isn't set on `launchpad-platform-infra` |
| Script path `Forbidden` | grant yourself Key Vault Secrets Officer first (see [`../secrets.md`](../secrets.md)) |
