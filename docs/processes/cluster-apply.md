# Cluster apply

> **In one sentence:** one GitHub workflow builds or updates the whole shared
> platform (AKS, ACR, Key Vault, ArgoCD, ingress, identities) from Terraform.

## Executive summary

Everything shared lives in `launchpad-platform-infra/cluster/` as Terraform.
**Apply Cluster Infrastructure** runs it from GitHub Actions, signing in to
Azure with OIDC (no stored credential) and to Kubernetes through Entra. It
applies in two stages (cluster first, then everything that talks to the
cluster), so the same workflow works on an empty subscription and on the
running platform, where it only changes what differs.

## Workflow

```mermaid
flowchart LR
  A[You: gh workflow run apply-cluster.yml -f confirm=apply] --> B[Azure login OIDC]
  B --> C[Stage 1: RG, ACR, AKS]
  C --> D[One-time migration step]
  D --> E[Stage 2: Key Vault, identities, ingress, ArgoCD, platform-api config]
  E --> F[Outputs: ingress_ip, platform_api_url, ...]
```

## Run it

For a risky change (provider upgrade, AKS settings), **plan first**: it
shows what would change and changes nothing; the summary is on the run page.

```fish
gh workflow run plan-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra
```

Then apply:

```fish
gh workflow run apply-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra -f confirm=apply
gh run watch -R EclecticCurmudgeon/launchpad-platform-infra (gh run list -R EclecticCurmudgeon/launchpad-platform-infra -w apply-cluster.yml -L 1 --json databaseId -q '.[0].databaseId')
```

## Automated vs manual

Fully automated once [bootstrap](./platform-bootstrap.md) and prerequisites
P0–P2 are done. It shares a concurrency group with **Update Ingress
Allowlist**, so the two never overlap.

## Where things live

`.github/workflows/apply-cluster.yml`, `cluster/*.tf`; reference
[`../cluster.md`](../cluster.md), [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "No value for required variable" | a GitHub variable/secret is missing; run `bootstrap-platform.sh --check` |
| Kubernetes `Unauthorized` in stage 2 | the CI identity lost "Azure Kubernetes Service RBAC Cluster Admin" ([Kubernetes access](./kubernetes-access.md)) |
| AKS shows "1 changed" every run | harmless `upgrade_settings` drift (handoff ledger 34) |
