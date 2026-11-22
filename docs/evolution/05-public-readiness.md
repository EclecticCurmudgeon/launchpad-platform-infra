# 5. Public readiness and security report

> **Re-run 2026-11-22:** see [09 Phase 6 readiness report](./09-phase6-readiness.md)
> for the current status of every finding below.

Audit date 2026-11-16. Scope: the five Launchpad repos (current tree and all
refs of their history), Terraform state storage settings, the live ingress
configuration, container builds and dependencies. Generated app repos
(`<app>-src`, `<app>-infra`) inherit the templates' content and were not
scanned individually. No values are reproduced in this report; findings name
files and setting names only.

## Summary

| Severity | Count | Headline |
|---|---|---|
| Critical | 0 | No committed secrets anywhere, tree or history |
| High | 3 | Ingress open to the internet; state storage without recovery and with TLS 1.0 allowed; critical/high npm advisories in platform-api |
| Medium | 4 | Tenant-specific identifiers in tracked files; personal email in commit metadata; no branch protection possible on the current plan; no automated security scanning |
| Low | 3 | `.gitignore` gaps; classic non-expiring PAT for platform-api; stale reference ApplicationSet in the GitOps repo |

## Method

* Pattern scan of every tracked file and of every commit on every ref
  (`git log --all -G`) for private keys, GitHub tokens, Anthropic keys, Entra
  client-secret shapes, storage account keys, SAS/Service Bus keys, JWTs,
  password assignments and SQL connection strings with passwords.
* History scan for risky files ever added (`*.tfstate`, `*.tfplan`, `.env`,
  `*.pem`/`*.pfx`/`*.key`, kubeconfigs, `terraform.tfvars`, `.terraform/`).
* Counts of environment identifiers (GUIDs, domain, IPs, registry name,
  account name, personal emails).
* Read-only settings checks: state storage account, live Traefik source
  ranges, branch protection, Dependabot, Dockerfiles, `npm audit`.
* Limitation: no gitleaks/trufflehog binary could be installed locally. The
  pattern set covers the credential types this platform uses; Phase 6 adds
  gitleaks in CI for an independent pass over full history.

## Findings

### S1. Ingress allowlist open to the internet

**High · live · needs owner action (decision D1).** `ALLOWED_CIDRS` and
Traefik's `loadBalancerSourceRanges` have been `["0.0.0.0/0"]` since the
2026-11-03 dry run. The portal, ArgoCD and the API still require Entra
sign-in or a token, but the apps (`orders-service`, `event-service`) and every
sign-in page are reachable from anywhere. Restore, in
`launchpad-platform-infra` (fish), from the network you use:

```fish
./scripts/allow-my-ip.sh          # replaces the list with this network's IP
```

### S2. Terraform state storage has no recovery and weak transport settings

**High · protected infrastructure · needs approval (decision D2).** The state
account in `launchpad-tfstate-rg`:

| Setting | Now | Target |
|---|---|---|
| Blob versioning | off | on (point-in-time state recovery; prerequisite for the Phase 2 migration) |
| Blob soft delete | off | on, 30 days |
| Container soft delete | off | on |
| Minimum TLS | 1.0 | 1.2 |
| Shared key access | allowed (default) | disabled (every backend uses Entra auth since v0.8.2; `bootstrap-platform.sh` enforces it, 2026-11-17) |
| Network default action | Allow | keep Allow (GitHub-hosted runners have no fixed IPs) but rely on Entra-only data access |
| Delete lock | none | `CanNotDelete` lock on the resource group |

State holds sensitive values (resource IDs, placeholder secret values, SQL
server names), so it must never be committed; all repos' `.gitignore` files
already exclude `*.tfstate`.

### S3. Dependency advisories in platform-api

**High.** `npm audit --omit=dev` reports 12 advisories: 1 critical
(`proxy-addr`, transitive via Express), 5 high (`@azure/identity`,
`@azure/msal-node`, `body-parser`, `@modelcontextprotocol/sdk`, `zod`), 5
moderate, 1 low. All have fixes; `zod` 4 is a major upgrade. The portal has
none. Remediate in a dedicated PR with the 30 tests plus a portal smoke test.

### S4. Tenant-specific identifiers in tracked files

**Medium.** Not secrets, but specific to this tenant and owner:

| Repo | GUIDs | Domain | IPv4 /32 | Registry name | Account name |
|---|---|---|---|---|---|
| platform-infra | 16 (`cluster/entra-apps.tf`, `identity.tf`, `portal.tf`, `providers.tf`, `publish-chart.yml`, docs) | 87 | 4 (`apply-cluster.yml`, `cluster/variables.tf`, `docs/edge.md`; 1 commit in history) | 9 | 43 |
| platform-api | 10 (`.env.example`, docs) | 6 | 0 | 3 | 2 |
| gitops | 6 (generated `values.yaml`, docs) | 4 | 0 | 4 | 1 |
| app-infra-template | 0 | 0 | 0 | 0 | 9 |
| dotnet-app-template | 0 | 0 | 0 | 1 | 3 |

Remediation: move IDs, domain and IPs into variables and repo/pipeline
variables, with placeholders in examples and docs. The GitOps repo carries
workload-identity client IDs by design and should stay private.

### S5. Personal email in commit metadata

**Medium.** Most commits in every repo are authored with a personal address.
Publishing exposes it. Recommendation (D6): set the GitHub no-reply address
for future commits and accept the existing history; rewriting shared history
needs explicit approval and breaks every clone and pin.

### S6. No branch protection, no automated security scanning

**Medium.** GitHub returns "Upgrade to GitHub Pro or make this repository
public" for branch protection on these private repos, so "protected branches"
are a convention, not an enforced control. No repo has Dependabot, secret
scanning, IaC scanning or image scanning. Phase 6 adds, at no cost:

| Check | Tool | Where |
|---|---|---|
| Secrets | gitleaks (full history on schedule, diff on PR) | every repo |
| Dependencies | Dependabot (npm, NuGet, GitHub Actions, Terraform) | every repo |
| IaC | `terraform fmt -check`, `validate`, tflint, checkov | platform-infra, templates |
| Images | Trivy on built images | `wf-build-and-deploy`, platform-api build |
| Workflows | actionlint (exists) | platform-infra |

Once repos go public, GitHub secret scanning and push protection and branch
protection become available for free; turn them on then.

### S7. Low findings

* `.gitignore` gaps: no `*.tfplan`/`tfplan` in platform-infra or the infra
  template; platform-api ignores `.env` but not `.env.*`; the .NET template
  ignores no `.env`; gitops has no `.gitignore`.
* platform-api's `GITHUB_TOKEN` is a classic PAT with no expiry (known; a
  GitHub App can't create repos in a personal account). Moot for app repos
  if app repo creation moves to a GitHub App or an org owner; re-scope it
  either way (app repos stay on GitHub).
* `launchpad-gitops/applicationset.yaml` is a stale copy (`manifests/*`); the
  live one is in `cluster/argocd.tf`.

### Positive findings

* No secrets, state files, plans, keys or `.env` files ever committed.
* Placeholders only in `.env.example`; platform-api runs in Key Vault mode.
* Pipelines authenticate with OIDC federation; no stored cloud credentials.
* Containers run as non-root (`USER 1000:1000`, `USER 10001`); multi-stage builds.
* Terraform backend uses Entra auth, not account keys.

## Repository-by-repository readiness

| Repo | Ready for public? | Blocking items |
|---|---|---|
| `launchpad-platform-infra` | **No, not yet** | S4 parameterization; S5 decision; S6 scanning |
| `launchpad-platform-api` | **No, not yet** | S3; S4 (examples/docs); S5 |
| `launchpad-app-infra-template` | **Nearly** | owner name in sources (parameterize); S5 |
| `launchpad-dotnet-app-template` | **Nearly** | registry/owner names; S5 |
| `launchpad-gitops` | **Keep private** | carries live identifiers by design |
| generated app repos | **Keep private** | per-app identifiers |

No visibility was changed. Publishing any repo needs explicit approval.
