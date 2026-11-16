# 3. Target architecture

An evolution of v0.8.1, not a rewrite. What stays the same: the platform repo
on GitHub as the source of truth, the platform API and its MCP tools, the
Azure subscription, identities, Terraform backend and state keys, the shared
Helm chart and ArgoCD. What changes is where the per-app logic lives, where
app repos are hosted, and how ArgoCD discovers apps.

```mermaid
flowchart LR
  subgraph GH["GitHub: core platform (unchanged home)"]
    PI["launchpad-platform-infra<br/>modules/app-environment + resource modules<br/>chart · render-values · wf-* (GitHub runs)<br/>tags vX.Y.Z"]
    API["launchpad-platform-api<br/>MCP · portal · chat"]
    GO["launchpad-gitops<br/>clusters/&lt;cluster&gt;/root-app.yaml<br/>applications/&lt;app&gt;/&lt;instance&gt;/"]
  end
  subgraph ADO["Azure DevOps (existing org/project)"]
    ST["shared-templates<br/>pipeline templates @ tag"]
    AR["&lt;app&gt; repo<br/>src/ · infrastructure/ · pipelines/"]
  end
  API -- "Terraform (azuredevops provider) provisions repo, policies, pipelines" --> AR
  AR -- "extends: templates @tag" --> ST
  AR -- "infrastructure/main.tf: module source ?ref=vX" --> PI
  AR -- "pipelines commit values + application.yaml" --> GO
  GO -- "root app discovers applications/*/*/application.yaml" --> K["ArgoCD → AKS"]
```

## 1. Core platform (no move)

`launchpad-platform-infra` and `launchpad-platform-api` stay on GitHub; the
cluster Terraform, release tags, process docs and the platform API's
deployment are unchanged. The platform gains:

* `modules/app-environment` (the shared environment module, §2),
* an Azure DevOps provisioning path (§4), and
* the App-of-Apps root application in `cluster/argocd.tf` (§5).

## 2. Terraform

### 2.1 Module layout

| Module | Owner | Purpose |
|---|---|---|
| `modules/app-environment` (new) | platform | Everything in today's per-app `main.tf`: resource group, managed identity, federated credential to the pod's service account, the five conditional resource modules. Same inputs and outputs as today's root, so the values renderer and workflows don't change. Declares `required_providers` only; no provider or backend blocks. |
| `modules/storage`, `keyvault`, `sql`, `servicebus`, `redis` | platform | unchanged; called by `app-environment` with relative sources (`../storage`), so one `?ref=` pins the whole set consistently |

Versioning stays on the platform's release tags (`vX.Y.Z`, git source
`git::https://github.com/…/launchpad-platform-infra.git//modules/app-environment?ref=vX.Y.Z`).
Compatibility rule: inputs and outputs of `app-environment` only change in a
minor release when additive with defaults; anything that renames, removes or
changes an address without a `moved` block is a major release with an upgrade
note in `docs/processes/release-platform.md`.

### 2.2 The app's root module (`infrastructure/`)

```text
infrastructure/
├── main.tf          # template-owned: module "environment" { source = …?ref=vX; …pass-through }
├── variables.tf     # template-owned: same 14 inputs as today
├── outputs.tf       # template-owned: re-exports module outputs (renderer contract)
├── providers.tf     # template-owned: providers + empty azurerm backend (unchanged)
├── custom.tf        # APP-OWNED: extra resources; may read module.environment outputs
├── modules/         # APP-OWNED: optional local modules called from custom.tf
├── environments/    # APP-OWNED: <env>.tfvars, <env>.k8s.yaml (unchanged)
└── README.md
```

* **Customization** happens in `custom.tf` (and any local modules). Terraform
  only reads `.tf` files in the root directory, so app-owned code is either in
  root files with an app-owned name or in local modules under `modules/`. The
  release bump re-syncs only the four template-owned files and never touches
  `custom.tf`, `modules/` or `environments/`.
* **Supported overrides** of shared defaults are the existing variables
  (`location`, SKUs, SQL options, `namespace`) set from `environments/<env>.tfvars`.
* **State is unchanged:** same backend, same key `<app>/<env>.tfstate`, same
  apply identity. Custom resources join that state, so they share the
  environment's lifecycle (destroyed with it).

## 3. Application repository consolidation

One repository per app in Azure DevOps, replacing `<app>-src` + `<app>-infra`:

```text
<app>/
├── src/                     # application code
├── Dockerfile
├── descriptor.yaml          # resource types, port, secrets (unchanged contract)
├── infrastructure/          # §2.2
├── pipelines/
│   ├── build.yaml           # paths: src/**, Dockerfile → build image, deploy to ci
│   ├── infrastructure.yaml  # paths: infrastructure/**, descriptor.yaml → plan/apply per env
│   └── deploy.yaml          # manual/queued by the API: promote, deploy a commit, settings
└── README.md
```

Keeping infrastructure "sourced and tagged separately" inside one repo:
path-filtered triggers keep code and infra changes independent; tags use
separate prefixes (`app-vX` for images/releases, `infra-vX` for
infrastructure); branch policies can require different reviewers per path.
The source build never needs infra credentials, and infra runs never need to
build the app.

## 4. Azure DevOps integration

| Concern | Design | Status |
|---|---|---|
| Repo provisioning | Terraform with the `microsoft/azuredevops` provider: repo, default branch, branch policies (min reviewers, build validation, comment resolution), pipelines, permissions. One small state per app (`<app>/repo.tfstate`, same backend). Run by a new platform workflow that the API dispatches, replacing the GitHub "create from template" calls. | design; needs D4 |
| Pipeline templates | App pipelines are short files that `extends:` templates in the existing `shared-templates` repo at a tag, mirroring today's `uses: wf-*@vX`. The template content is ported from `wf-*.yml`. | design; needs access to `shared-templates` |
| Azure auth | Existing service connections with workload identity federation. One federated credential per service connection (subject `sc://<org>/<project>/<connection>`), not per repo, which removes the per-repo credential and its propagation race (ledger 58). *Inference: confirm against the existing connections' configuration.* | needs D4 |
| GitOps writes | Pipelines commit to `launchpad-gitops` with the existing gitops-writer GitHub App token (minted in-pipeline) | design |
| API changes | `naming.ts` (one repo name), `github/templates.ts` → an ADO provisioning client, `environments.ts` dispatch → ADO "run pipeline" REST call, status/activity from ADO runs | Phase 3 |

## 5. GitOps: App-of-Apps

```text
launchpad-gitops/
├── clusters/
│   └── launchpad-aks/
│       └── root-app.yaml            # reference copy; the live one is cluster Terraform
├── applications/
│   └── <app>/
│       ├── shared/defaults.yaml     # app-wide values (optional)
│       └── <instance>/              # today: an environment (ci, qa, …)
│           ├── application.yaml     # this instance's ArgoCD Application
│           ├── values.yaml          # rendered by the pipeline
│           ├── instance.yaml        # platform metadata (resources, pending removals)
│           └── overrides/*.yaml     # hand-written instance overrides (optional)
└── platform/                        # platform-api manifests (unchanged)
```

* **Root application** (one per cluster, created by `cluster/argocd.tf`, owned
  by the cluster apply): a directory source over `applications/` that includes
  only `*/*/application.yaml`, automated sync with prune and self-heal, in a
  dedicated AppProject that may only create `Application` objects in the
  `argocd` namespace (today apps use the `default` project).
* **Child applications** keep today's names (`<app>-<instance>`), namespaces
  and multi-source shape (chart from ACR + values from Git). Value precedence:
  chart defaults → `shared/defaults.yaml` → `<instance>/values.yaml` →
  `<instance>/overrides/*.yaml` (`ignoreMissingValueFiles: true`).
* **Lifecycle:** adding an instance folder deploys it; deleting it removes the
  child Application and, through its `resources-finalizer`, its workloads (the
  same effect as today's ApplicationSet). The root app carries no finalizer,
  so deleting the root app never cascades. The namespace has `Prune=false`
  (chart 0.4.0). ArgoCD never owns Azure resources, so removing a manifest can
  never delete infrastructure; that stays with Terraform and the destroy
  workflow.
* **Multiple instances:** an instance is any folder name (`ci`, `qa`,
  `qa-eu`); Terraform state key and Azure names follow the instance name, so
  instances are fully independent.

## 6. Security posture (target)

Covered in [05](./05-public-readiness.md): no environment-specific values in
public repos (parameterized via variables and repo/pipeline variables), state
storage with versioning, soft delete and a delete lock, secret scanning
(gitleaks) and dependency/container/IaC scanning in CI, least-privilege
pipeline identities.

## 7. MCP/API documentation and reusable skill (Phase 5)

A new `docs/mcp-api/` set in `launchpad-platform-api` (request lifecycle,
tool registration, auth, contracts, errors, logging, testing, walkthroughs)
and a project-independent agent skill (`skills/mcp-api-backend/SKILL.md` with
templates and a checklist), validated against a throwaway example project.
Independent of every other phase.
