# 2. Terraform duplication analysis

## 2.1 What is already shared

| Piece | Shared how | Duplicated per app? |
|---|---|---|
| Resource modules (`storage`, `keyvault`, `sql`, `servicebus`, `redis`) | `modules/*` in `launchpad-platform-infra`, git source `?ref=vX` | no (referenced) |
| The apply logic (inputs, resource decisions, `terraform init/apply`, render, GitOps commit) | `wf-create-environment.yml` / `wf-destroy-environment.yml`, `uses: …@vX` | no (referenced) |
| Deployment template | one Helm chart in ACR | no |

## 2.2 What is copied into every `<app>-infra`

| File | Lines | Content | Varies per app? |
|---|---|---|---|
| `main.tf` | 106 | locals (instance name, namespace, SA subject, vault name), resource group, managed identity, federated credential, five conditional module calls | **no** |
| `variables.tf` | 90 | 14 inputs (app, env, location, enabled_resources, OIDC issuer, namespace, SKUs, SQL options, secret names, API principal) | no |
| `outputs.tf` | 71 | 16 outputs read by the values renderer | no |
| `providers.tf` | 38 | azurerm/random/time provider pins, empty `azurerm` backend, client config data source | no |
| `.github/workflows/*.yml` | 152 (4 files) | thin callers of `wf-*` | no (only the `@vX` pin) |
| `environments/*.tfvars`, `*.k8s.yaml` | — | per-environment overrides | **yes (app-owned)** |

**305 lines of Terraform** are byte-identical in every app (for a given
release), and `main.tf` has changed in 15 commits of the template's history.
Every one of those changes had to be re-copied into every app by
`bump-platform-ref.sh`. Nothing an app owns lives in those files, so there is
also no supported place for an app to add its own infrastructure: today an app
can only choose from the five resource types.

## 2.3 Risk this creates

* **Silent divergence.** Nothing prevents an edit to one app's `main.tf`; the
  next release bump silently overwrites it. The README says the files are
  template-owned, but Terraform doesn't enforce it.
* **No extension point.** An app that needs, say, an extra storage container
  or a role assignment has to either change the platform for everyone or edit
  a file that will be overwritten.
* **Release cost grows with apps.** Every platform release rewrites N repos.
  The bump is scripted, but the diff reviewers see is the whole copied file.
* **Misleading story.** The architecture says "logic referenced, not copied";
  the copied root contradicts it.

## 2.4 What is duplicated outside Terraform (for completeness)

| Item | Duplication | Target |
|---|---|---|
| Workflow callers (5 files across the two app repos) | thin, only the pin differs | stay thin; become Azure DevOps pipeline files, still in the GitHub repo, that `extends:` shared templates (Phase 3) |
| `descriptor.yaml` | per app by design (data) | unchanged |
| GitOps `values.yaml` | generated per environment (data) | unchanged; App-of-Apps adds `application.yaml` per instance (Phase 4) |

## 2.5 Conclusion

The duplication worth removing is exactly one thing: the per-app Terraform
root. Moving `main.tf`/`variables.tf`/`outputs.tf` into a versioned
`modules/app-environment` module, and leaving each app a ~40-line root that
calls it, removes it while keeping the state key, backend, providers,
workflows and resource ownership unchanged. See
[03 §2](./03-target-architecture.md#2-terraform) and
[04 §1](./04-migration-compatibility.md#1-terraform-root-to-shared-module).
