# Security checks (secrets, dependencies, Terraform, images)

> **In one sentence:** every push and pull request in every Launchpad repo is
> scanned for leaked secrets, insecure Terraform and vulnerable dependencies,
> and every image is scanned after it is built.

## Executive summary

The repos are private, so GitHub's free secret scanning and branch protection
aren't available yet (public-readiness finding S6). These checks fill that
gap at no cost, using the scanners' release binaries checked against their
sha256 instead of third-party actions that run code from a movable tag.
**gitleaks** scans each repo's full history for secrets. **Dependabot**
proposes dependency updates weekly into `develop`. **tflint** and **checkov**
check the Terraform. **Trivy** scans each image after the build and stops the
deploy if a CRITICAL vulnerability has a fix available. Terraform findings
that already existed on 2026-11-20 are recorded in a baseline and triaged
below, so CI fails only on new ones.

## Workflow

```mermaid
flowchart LR
  P[push / PR / weekly] --> S[gitleaks<br/>full history]
  P --> I[tflint + checkov<br/>Terraform repos]
  P --> T[typecheck, tests, npm audit<br/>platform-api]
  B[image built in ACR] --> V[Trivy<br/>HIGH+CRITICAL listed]
  V -->|fixable CRITICAL| X[build fails, no deploy]
  V -->|otherwise| D[deploy]
  W[Dependabot, weekly] --> R[PRs into develop]
```

## Run it

Nothing to run: the checks start on every push and PR, plus Mondays 06:17 UTC.
To run them now in one repo:

```fish
gh workflow run security.yml -R EclecticCurmudgeon/launchpad-platform-infra
gh run list -R EclecticCurmudgeon/launchpad-platform-infra --workflow security.yml -L 1
```

| Repo | Secrets | Terraform | Code / dependencies | Image |
|---|---|---|---|---|
| launchpad-platform-infra | gitleaks | tflint, checkov (baseline) | Dependabot (Actions, Terraform, npm) | Trivy in the app build templates (`wf-build-and-deploy.yml`, `pipelines/templates/build-and-deploy.yml`) |
| launchpad-platform-api | gitleaks | — | CI on PRs: typecheck, tests, `npm audit` (high and above); Dependabot (npm ×2, Actions, Docker) | Trivy in `build-deploy.yml` |
| launchpad-app-infra-template | gitleaks | tflint, checkov | Dependabot (Actions, Terraform) | — |
| launchpad-dotnet-app-template | gitleaks | — | Dependabot (NuGet, Docker, Actions) | Trivy runs in each app's build (above) |
| launchpad-gitops | gitleaks | — | — | — |

## Automated vs manual

Fully automated. What still needs a person:

* **Dependabot PRs** land in `develop` for review and merge, like any other PR.
* **Baselined Terraform findings** (below) need a decision. Each fix changes
  live infrastructure and goes through a reviewed cluster apply.
* **Turning on GitHub secret scanning, push protection and branch protection**
  becomes possible (and free) once a repo is public.

## Terraform findings accepted on 2026-11-20 (checkov baseline)

`launchpad-platform-infra/.checkov.baseline` holds the 85 findings that
existed when the check was turned on. They are grouped below with a
recommendation; none has been changed. To act on one: fix the Terraform,
remove its entry from the baseline, and apply through the normal reviewed
plan. Regenerate the whole baseline only on purpose (`checkov -d .
--framework terraform --create-baseline`, then review the diff).

| Area | Checks | Recommendation |
|---|---|---|
| **AKS hardening** | network policy (CKV_AZURE_7), auto-upgrade channel (171), Azure Monitor logs (4), Azure Policy add-on (116), API server authorized IP ranges (6) | **Worth doing next.** Each is a cluster apply; network policy may need a node pool rebuild. Owner approval per item. |
| **Key Vault secret metadata** | `content_type` (CKV_AZURE_114, 12), expiry date (41, 12) | `content_type`: **done 2026-11-22 for the six secrets whose value Terraform manages** (Cloudflare token, agent-caller and orchestrator id/secret, ArgoCD OIDC secret). **Not** for secrets seeded by hand behind `ignore_changes = [value]` (the three `argocd-gitops-repo-*`, each app's named secrets and `db-connection-string`): changing `content_type` writes a new secret version with the placeholder value in state, overwriting the real one (ledger 86). Expiry: only together with a rotation process, or secrets would just expire. |
| **Storage resilience** | soft delete (CKV2_AZURE_38), Queue/Blob logging (33, CKV2_AZURE_21), SAS expiry policy (CKV2_AZURE_41) | Soft delete **done 2026-11-22 for the chat storage account** (7 days, blobs and containers); `modules/storage` follows with the next module release. Logging and SAS policy: low value (shared-key access is off everywhere). |
| **SQL module** | auditing (CKV_AZURE_23, 24), vulnerability assessment (CKV2_AZURE_2), firewall allows Azure services (CKV2_AZURE_34), public network (113), ledger (224) | Auditing: candidate for the next module release (costs a storage account or Log Analytics). The firewall rule is how apps reach SQL without private networking; it stays until there is private networking. Ledger: not needed. |
| **Network isolation** | private endpoints / no public access for Key Vault, Storage, SQL, Service Bus, ACR (CKV2_AZURE_32, 33, 45; CKV_AZURE_59, 109, 113, 139, 189, 190, 204; CKV2_AZURE_47), private AKS (115) | **Accepted for the POC.** Needs a VNet design, private DNS and a way for GitHub/Azure DevOps runners to reach the resources. Revisit before any production use. |
| **Premium-SKU features** | geo-replication, zone redundancy, dedicated data endpoints, content trust, quarantine (ACR 165, 233, 237, 164, 166, 167); paid AKS SLA (170); customer-managed keys and double encryption (CKV2_AZURE_1, CKV_AZURE_117, 201, 199, 227); storage replication (206); SQL zone redundancy (229) | **Accepted for the POC** (cost). |
| **Deliberate choices** | ACR anonymous pull (CKV_AZURE_138): the shared Helm chart is pulled anonymously to avoid an ArgoCD OCI-auth bug (`launchpad-gitops/docs/bootstrap.md`). Key Vault purge protection and recoverability (110, 42): destroying an environment purges its vault (the azurerm provider's default `purge_soft_delete_on_destroy`), so a re-created environment can reuse the name; purge protection would block that for the whole retention period. | **Accepted**, documented where the choice is made. |
| **Other** | AKS ephemeral OS disks, system-pool taint, minimum 50 pods per node, Azure CNI (226, 232, 168, CKV2_AZURE_29); Service Bus managed identity (202); GitHub OIDC trust (CKV_AZURE_249: the credential pins one repo and branch by numeric IDs, which the check doesn't recognise) | Low value for this cluster size or false positives; accepted. |

## Where things live

| What | Where |
|---|---|
| Workflows | `.github/workflows/security.yml` in platform-infra, platform-api (plus `ci.yml`) and gitops; `template-security.yml` in the two templates. Those, and the templates' `.github/dependabot.yml`, stay in the template: scaffold deletes them from new app repos (`TEMPLATE_ONLY_FILES` in platform-api `src/appPipelines.ts`), `bump-platform-ref.sh` skips `template-*.yml`, and the workflow only runs when the repo is a template |
| Scanner versions and sha256 | `env:` at the top of each `security.yml`, and in each Trivy step |
| tflint rules | `.tflint.hcl` (terraform `recommended` preset + azurerm ruleset) |
| checkov baseline | `launchpad-platform-infra/.checkov.baseline` |
| Dependabot | `.github/dependabot.yml` in each repo (target branch `develop`) |
| gitleaks false positives | `launchpad-gitops/.gitleaks.toml` (`secretProviderClassName:` lines name a SecretProviderClass, not a secret) |
| Accepted checkov skips | inline `#checkov:skip=` with a reason, e.g. `launchpad-app-infra-template/main.tf` (CKV_TF_1: modules pinned by release tag) |
| Plan and findings | [`../evolution/05-public-readiness.md`](../archive/evolution/05-public-readiness.md) S6, [`../evolution/06-implementation-plan.md`](../archive/evolution/06-implementation-plan.md) N5 |

## Troubleshooting

| Symptom | Fix |
|---|---|
| gitleaks fails | A secret-looking string was committed. If it's real: rotate it first, then remove it. A history rewrite needs owner approval. If it's a false positive: add a `.gitleaksignore` entry (the fingerprint gitleaks prints) with a comment saying why. |
| checkov fails on a PR | A new resource or setting breaks a check. Fix it, or, if accepted on purpose, add `#checkov:skip=<ID>: <reason>` inside the resource. |
| tflint fails | Usually a missing `required_version` or provider version, or an unused variable or local. |
| Build stops at *Scan the image (Trivy)* | A CRITICAL vulnerability with a fix is in the image (the table above the error names the package). Update the base image or package, then push a new commit; the image for the old commit is never deployed. |
| `sha256sum: WARNING: 1 computed checksum did NOT match` | The download changed. Don't just update the hash: check the scanner's release page. When upgrading on purpose, take the digest from the release (`gh api repos/<owner>/<repo>/releases/tags/<tag>`, field `digest`). |
| Dependabot opens many PRs | Minor and patch updates are grouped per ecosystem; close a PR to skip that version. |
