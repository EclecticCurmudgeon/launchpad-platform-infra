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

## How it works

```mermaid
flowchart LR
  A[push, PR,<br/>weekly] --> B[gitleaks:<br/>secrets in history]
  A --> C[tflint, checkov:<br/>Terraform]
  A --> D[tests, npm audit:<br/>platform-api]
  E[image built] --> F[Trivy: fixable<br/>CRITICAL blocks deploy]
  G[Dependabot weekly] --> H[update PRs<br/>into develop]
```

1. **Every push, PR and a weekly run** scan each repo's full history for
   secrets (gitleaks).
2. **Terraform repos** are checked by tflint and checkov. Findings that
   existed on 2026-11-20 are in a baseline, so only new ones fail.
3. **platform-api** runs typecheck, tests and `npm audit`.
4. **Every image build is scanned** by Trivy: HIGH and CRITICAL are listed,
   and a CRITICAL with a fix available stops the deploy.
5. **Dependabot** opens weekly update PRs into `develop`.
6. Scanners are downloaded as release binaries checked against their
   sha256, not third-party actions on a movable tag.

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

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `.github/workflows/security.yml`, `.tflint.hcl`, `.checkov.baseline` | scans, lint rules, accepted findings |
| `launchpad-platform-api` | `.github/workflows/security.yml`, `.github/workflows/ci.yml` | scans; typecheck, tests, audit |
| `launchpad-gitops` | `.github/workflows/security.yml`, `.gitleaks.toml` | scans; known false positives |
| `launchpad-app-infra-template`, `launchpad-dotnet-app-template` | `.github/workflows/template-security.yml`, `.github/dependabot.yml` | template-only checks: scaffold deletes them from new app repos (`TEMPLATE_ONLY_FILES` in platform-api `src/appPipelines.ts`) |
| `launchpad-platform-infra`, `launchpad-platform-api`, both templates | `.github/dependabot.yml` | weekly updates into `develop` |
| Build steps | `pipelines/templates/build-and-deploy.yml`, `.github/workflows/wf-build-and-deploy.yml` (Trivy step) | image scan before deploy |

Accepted checkov skips are inline (`#checkov:skip=` with a reason), e.g.
`launchpad-app-infra-template/main.tf` (CKV_TF_1). Scanner versions and
sha256 are in each workflow's `env:`.

## Troubleshooting

| Symptom | Fix |
|---|---|
| gitleaks fails | A secret-looking string was committed. If it's real: rotate it first, then remove it. A history rewrite needs owner approval. If it's a false positive: add a `.gitleaksignore` entry (the fingerprint gitleaks prints) with a comment saying why. |
| checkov fails on a PR | A new resource or setting breaks a check. Fix it, or, if accepted on purpose, add `#checkov:skip=<ID>: <reason>` inside the resource. |
| tflint fails | Usually a missing `required_version` or provider version, or an unused variable or local. |
| Build stops at *Scan the image (Trivy)* | A CRITICAL vulnerability with a fix is in the image (the table above the error names the package). Update the base image or package, then push a new commit; the image for the old commit is never deployed. |
| `sha256sum: WARNING: 1 computed checksum did NOT match` | The download changed. Don't just update the hash: check the scanner's release page. When upgrading on purpose, take the digest from the release (`gh api repos/<owner>/<repo>/releases/tags/<tag>`, field `digest`). |
| Dependabot opens many PRs | Minor and patch updates are grouped per ecosystem; close a PR to skip that version. |
