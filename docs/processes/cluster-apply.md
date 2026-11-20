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
   gh workflow run plan-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra
   ```
2. Open the run page (Actions → Plan Cluster Infrastructure → latest), read
   the plan in its summary. The summary ends with the exact apply command,
   including this run's id.
3. Apply exactly that:
   ```fish
   gh workflow run apply-cluster.yml -R EclecticCurmudgeon/launchpad-platform-infra -f confirm=apply -f plan_run_id=<plan run id>
   ```

From scratch only: `-f confirm=apply -f bootstrap=true` (no plan run).

To plan and apply a branch (a reviewed change before it reaches `main`, as
in the App-of-Apps cut-over), add `--ref <branch>` to both commands. The
gate still requires the same commit, so `main` and the cluster differ until
the branch is merged: don't apply from `main` in between.

Between the plan check and the apply, the run hands the old
`launchpad-apps` ApplicationSet's Applications over to the root
Application (`kubectl delete --cascade=orphan`; evolution Phase 4 G5). It
does nothing when there is no ApplicationSet or the commit still defines
one.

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
