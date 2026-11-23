# Cluster apply

> **In one sentence:** one GitHub workflow builds or updates the whole shared
> platform (AKS, ACR, Key Vault, ArgoCD, ingress, identities) from Terraform.

## Executive summary

Everything shared lives in `launchpad-platform-infra/cluster/` as Terraform.
**Plan Cluster Infrastructure** shows what would change; **Apply Cluster
Infrastructure** applies **only that reviewed plan**: you give it the plan
run's id, and it refuses unless its own fresh plan has exactly the same
change list (same commit, under 24 hours old). Both sign in to Azure with
OIDC (no stored credential) and to Kubernetes through Entra. A brand-new
cluster uses `bootstrap=true` instead, the original two-stage apply,
because a full plan isn't possible before the cluster exists.

## Workflow

```mermaid
flowchart LR
  P[You: Plan Cluster] --> S[Run summary: plan + fingerprint<br/>+ the apply command]
  S --> R{You review it}
  R -- ok --> A[Apply Cluster plan_run_id=...]
  A --> C{same commit, < 24 h,<br/>same change list?}
  C -- yes --> T[terraform apply of that plan]
  C -- no --> X[refused, nothing applied]
  B[Brand-new cluster: bootstrap=true] --> B2[stage 1: RG, ACR, AKS → stage 2: the rest]
```

## Run it

1. Plan (changes nothing):
   ```fish
   gh workflow run plan-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra --ref main
   ```
   (`--ref develop` previews what the next release would change.)
2. Open the run page (Actions → Plan Cluster Infrastructure → latest), read
   the plan in its summary. The summary ends with the exact apply command,
   including this run's id.
3. Apply exactly that:
   ```fish
   gh workflow run apply-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra -f confirm=apply -f plan_run_id=<plan run id>
   ```

From scratch only: `-f confirm=apply -f bootstrap=true` (no plan run).

The `launchpad-cluster-apply` identity trusts only `main` and `develop`
(a feature branch fails with AADSTS700213). Plans run from either; the apply
uses a plan made from `main`, so a cluster change is reviewed as a PR,
merged to `main`, planned, reviewed and applied. Expected diffs that appear
in every plan are listed in the ledger (34, 87, 88).

(The apply still has a one-time step from v0.12 that handed the old
ApplicationSet's Applications to the root Application; it does nothing now.)

## Automated vs manual

Automated once [bootstrap](./platform-bootstrap.md) and prerequisites
P0–P2 are done; reviewing the plan is the deliberate manual step (decision
H1: GitHub's required-reviewer Environments need a paid plan for private
repos, so the gate is "apply only what was reviewed"). It shares a
concurrency group with **Update Ingress Allowlist** (which applies only the
allowlist), so they never overlap.

## Where things live

`.github/workflows/plan-cluster.yml` (uploads the change list as artifact
`plan-changes`: addresses and actions only, no values),
`.github/workflows/apply-cluster.yml`, `cluster/*.tf`; reference
[`../cluster.md`](../cluster.md), [`../edge.md`](../edge.md).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "Give plan_run_id" | run Plan Cluster first and pass its run id (or `bootstrap=true` on a brand-new cluster) |
| "planned commit X, but main is now Y" | something was pushed since the plan: plan again |
| "This plan differs from the one you reviewed" | the diff in the log shows what changed since (`-` reviewed, `+` now); plan again and review |
| "No value for required variable" | a GitHub variable/secret is missing; run `bootstrap-platform.sh --check` |
| Kubernetes `Unauthorized` | the CI identity lost "Azure Kubernetes Service RBAC Cluster Admin" ([Kubernetes access](./kubernetes-access.md)) |
| AKS shows "1 changed" every run | harmless `upgrade_settings` drift (handoff ledger 34) |
| Plan from a feature branch fails AADSTS700213 | plan from `develop` or `main` |
