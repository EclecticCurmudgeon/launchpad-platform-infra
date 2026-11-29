# GitOps pattern 1: App-of-Apps (CURRENT)

> **Status: CURRENT.** Launchpad deploys every app this way today (since
> v0.12.0). The alternative is [one ApplicationSet](./applicationset.md).

> **In one sentence:** one "root" ArgoCD Application reads a folder of
> files in the GitOps repo, one file per app environment, and creates an
> Application from each, so every environment is a real file that can be
> read, reviewed and changed on its own.

Part of the [GitOps patterns](./README.md).

## The idea

Picture a binder with one page per environment. The root Application is
the person who reads the binder: every page it finds becomes a deployed
environment, and a page torn out means that environment is removed. Each
page says exactly what to deploy for that one environment, so one page can
be different from the others (a newer chart version, say) without touching
the rest.

## How it works

```mermaid
flowchart LR
  A[Pipeline writes the<br/>environment's folder] --> B[(GitOps repo)]
  B --> C[Root Application<br/>reads every folder]
  C --> D[Application<br/>orders-service-qa]
  D --> E[Chart + settings<br/>deployed to the cluster]
```

1. **Creating an environment**, the pipeline writes three files into
   `applications/<app>/<env>/`: the Application itself, its settings
   (`values.yaml`), and some platform notes (`instance.yaml`).
2. **The root Application** (`launchpad-apps-root`) sees the new file and
   creates the `<app>-<env>` Application.
3. **That Application deploys** the shared chart with the environment's
   settings into its own namespace.
4. **Later changes** (a new version of the code, a settings change) only
   change `values.yaml`.
5. **Deleting the folder** removes the Application and everything it
   deployed.

## What it is good at, and what it costs

| Good at | Costs |
|---|---|
| Each environment is a file you can read and review | One more file per environment |
| An environment can differ from the rest (its own chart version, roll an upgrade out one at a time) | Upgrading every environment means editing every file (a script does it) |
| Deleting the root by mistake doesn't take every app down with it | When the file format changes, old files keep the old format until edited |

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/argocd.tf` | the root Application and its locked-down project |
| | `tools/render-values/` | writes each environment's Application and settings |
| | the environment pipelines (`wf-*-environment.yml`, `pipelines/templates/*-environment.yml`) | write and delete the folders |
| `launchpad-gitops` | `applications/<app>/<env>/` | one folder per environment |
| | `docs/app-of-apps.md`, `docs/instance-metadata.md` | the folder layout and fields |
| `launchpad-platform-api` | `src/gitopsPaths.ts`, `src/decommission.ts`, `src/environments.ts` | reads the notes, deletes folders when an app is removed |

## Technical detail

For engineers. Each section opens on click.

<details>
<summary><b>How to build it</b></summary>

### 1. The root Application and its project

```yaml
apiVersion: argoproj.io/v1alpha1
kind: AppProject
metadata: { name: launchpad-root, namespace: argocd }
spec:
  sourceRepos: [https://github.com/<owner>/<gitops-repo>.git]
  destinations: [{ server: https://kubernetes.default.svc, namespace: argocd }]
  clusterResourceWhitelist: []
  namespaceResourceWhitelist: [{ group: argoproj.io, kind: Application }]
---
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: launchpad-apps-root
  namespace: argocd
  # no finalizers, on purpose
spec:
  project: launchpad-root
  source:
    repoURL: https://github.com/<owner>/<gitops-repo>.git
    targetRevision: main
    path: applications
    directory:
      recurse: true
      include: "*/*/application.yaml"
  destination: { server: https://kubernetes.default.svc, namespace: argocd }
  syncPolicy:
    automated: { prune: true, selfHeal: true, allowEmpty: true }
```

Launchpad ships both as `extraObjects` on the argo-cd Helm release in
cluster Terraform, so the cluster apply owns them and a from-scratch
cluster has them after one apply (no CRD-at-plan-time problem).

### 2. One instance's Application (generated)

```yaml
apiVersion: argoproj.io/v1alpha1
kind: Application
metadata:
  name: orders-service-qa
  namespace: argocd
  finalizers: [resources-finalizer.argocd.argoproj.io]
spec:
  project: default
  sources:
    - repoURL: <acr>.azurecr.io/helm          # no oci:// scheme
      chart: launchpad-app-chart
      targetRevision: 0.4.0
      helm:
        ignoreMissingValueFiles: true
        valueFiles:                           # later wins
          - $values/applications/orders-service/shared/defaults.yaml
          - $values/applications/orders-service/qa/values.yaml
          - $values/applications/orders-service/qa/overrides/values.yaml
    - repoURL: https://github.com/<owner>/<gitops-repo>.git
      targetRevision: main
      ref: values
  destination:
    server: https://kubernetes.default.svc
    namespace: orders-service-qa
  syncPolicy:
    automated: { prune: true, selfHeal: true }
    syncOptions: [CreateNamespace=true]
```

### 3. The pipeline's part

* On create: render all three files; write `application.yaml` **only if it
  doesn't exist** (it belongs to the instance after that).
* On deploy or settings change: rewrite `values.yaml` only.
* On destroy or decommission: delete the folder and commit, then destroy
  the Azure resources with Terraform; the root prunes the Application (and
  its finalizer the workloads) on its next sync.

</details>

<details>
<summary><b>Rules</b></summary>

* **The root has no finalizer.** Deleting or breaking the root never
  deletes an app. The instances keep `resources-finalizer`, so deleting one
  folder does remove that environment's workloads.
* **The root's project may only create Applications in `argocd`, from the
  GitOps repo.** A bad commit to `applications/` can't create a Deployment,
  a ClusterRole or anything else directly.
* **`allowEmpty: true`.** Without it ArgoCD refuses an automated sync that
  would leave the root with nothing, so removing the **last** app left its
  Application and pods running. *Failure seen:* ledger 82.
* **Include only `*/*/application.yaml`.** Everything else in the tree is
  Helm values or metadata; letting the root read it would try to apply
  `values.yaml` as a manifest.
* **Keep an empty `applications/.gitkeep`** so the path exists with no apps.
* **Escape `{{` if a templating tool renders the root** (the argo-cd chart
  runs `extraObjects` through `tpl`). The root has none today; keep it so.
* **Helm OCI sources have no `oci://` scheme** in ArgoCD 2.x (ledger 9).
* **Chart upgrades are per instance.** A new chart version reaches new
  instances automatically; an existing one moves when its `application.yaml`
  `targetRevision` is changed. Roll out deliberately, one environment first.

</details>

<details>
<summary><b>Moving from an ApplicationSet</b></summary>

Launchpad did this once (v0.12.0, 2026-11-21) with no pod restart: 5 pod
UIDs and 2 Application UIDs were unchanged. The trick is to hand the
existing Applications to the root **by name** instead of deleting and
re-creating them.

```mermaid
flowchart LR
  A[pipelines write both<br/>manifests/ and applications/] --> B[backfill application.yaml<br/>for existing instances]
  B --> C[delete ApplicationSet<br/>with cascade=orphan]
  C --> D[apply: root Application<br/>adopts by name]
  D --> E[stop writing manifests/,<br/>delete it]
```

1. **Dual write.** A platform release makes the pipelines write
   `applications/<app>/<env>/` (with `application.yaml` matching what the
   ApplicationSet generates, field for field) as well as the old
   `manifests/<app>/<env>/`.
2. **Backfill** `application.yaml` for every existing instance in one
   scripted commit (Launchpad: `tools/render-values/application-cli.mjs`).
3. **Orphan the old owner.** `kubectl delete applicationset <name> -n argocd
   --cascade=orphan`: the Applications stay, with the owner reference
   removed and their workloads untouched. Check none is still owned by an
   ApplicationSet before going on. Never delete it normally: that
   garbage-collects every Application and their finalizers delete every
   workload (ledger 83).
4. **Apply the root** (same cluster apply, after a reviewed plan). The root
   finds Applications with the same names and adopts them; ArgoCD sees the
   workloads already match. Launchpad ran steps 3 and 4 as consecutive
   steps of `apply-cluster.yml`, only when the reviewed plan removed the
   ApplicationSet (removed again in v0.15.0 once done).
5. **Stop writing `manifests/`** in the next release, then delete it.

Rehearse on a throwaway app first, recording pod UIDs before and after.
Rollback before step 5: re-apply the previous cluster commit; the
ApplicationSet returns and re-adopts `manifests/`.

History and the original plan: [evolution phase 4](../../archive/evolution/08-phase4-plan.md).

</details>
