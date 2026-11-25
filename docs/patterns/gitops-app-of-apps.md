# Pattern: GitOps for many apps with App-of-Apps

> **In one sentence:** one root ArgoCD Application syncs a folder of
> generated `application.yaml` files from the GitOps repo, one per app
> environment, so every environment's Application is a real file that can
> be read, reviewed and changed on its own.

This is how Launchpad deploys apps **today** (since v0.12.0). The other
available pattern is [one ApplicationSet](./gitops-applicationset.md),
which Launchpad used before; this page includes how to move from it.

## At a glance

**In plain words:** the platform creates one ArgoCD Application by hand
(in Terraform): the **root**. Its only job is to read
`applications/*/*/application.yaml` in the GitOps repo and create the
Applications it finds there. Each of those files is the Application for
one environment of one app (`orders-service-qa`), written by the
environment pipeline when the environment is created. It points ArgoCD at
the shared chart and at that environment's values. Adding a folder deploys
an environment; deleting the folder removes it.

```mermaid
flowchart LR
  A[pipeline writes<br/>applications/app/env/] --> B[(GitOps repo)]
  B --> C[root Application<br/>reads */*/application.yaml]
  C --> D[Application app-env<br/>from its own file]
  D --> E[chart from registry<br/>+ values files]
  E --> F[namespace app-env]
```

1. **Creating an environment**, the pipeline renders three files into
   `applications/<app>/<env>/`: `application.yaml` (the Application),
   `values.yaml` (chart values) and `instance.yaml` (platform metadata).
2. **The root Application** (`launchpad-apps-root`) syncs: it creates the
   new `<app>-<env>` Application in the `argocd` namespace.
3. **That Application deploys** the shared chart from the registry with the
   environment's values into namespace `<app>-<env>`.
4. **Later changes** (a new image tag, settings) only change `values.yaml`;
   `application.yaml` is written once and then belongs to the instance.
5. **Deleting the folder** makes the root prune the Application; its
   resources finalizer removes the workloads. Azure resources are never
   touched by ArgoCD; Terraform removes those.

### Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/argocd.tf` (`local.launchpad_root_project`, `local.launchpad_apps_root`, in the argo-cd release's `extraObjects`) | the root Application and its locked-down AppProject |
| | `tools/render-values/` (`render.mjs` `buildApplication`, `cli.mjs`, `application-cli.mjs`) | renders `application.yaml` and `values.yaml` |
| | `.github/workflows/wf-create-environment.yml`, `pipelines/templates/create-environment.yml` (and destroy, promote) | write and delete the folders |
| | `cluster/variables.tf` (`app_chart_version`) | the chart version for **new** instances (kept equal to render-values' `APP_CHART_VERSION` by a test) |
| `launchpad-gitops` | `applications/<app>/<env>/application.yaml`, `values.yaml`, `instance.yaml`, `overrides/values.yaml`; `applications/<app>/shared/defaults.yaml` | one folder per environment |
| | `docs/app-of-apps.md`, `docs/instance-metadata.md` | the layout and fields in detail |
| `launchpad-platform-api` | `src/gitopsPaths.ts`, `src/decommission.ts`, `src/environments.ts` | reads `instance.yaml`, deletes folders on decommission |
| Registry (ACR) | `helm/launchpad-app-chart` | the shared chart |

## How to build it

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

## Rules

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

## When to pick it

| Pick App-of-Apps when | Pick the [ApplicationSet](./gitops-applicationset.md) when |
|---|---|
| instances sometimes need their own chart version, values files or sync options | every instance is the same shape and differs only in values |
| you want each Application as a reviewable file | you want the fewest files |
| a chart upgrade should roll out instance by instance | one variable should move every instance at once |
| you want deleting the top-level object to be harmless | you're fine guarding a single owning object (`preserveResourcesOnDeletion`) |

Cost: one more generated file per environment, and something (a test, a
script) has to keep the generated files' shape in step with the renderer
when it changes; old files keep the old shape until edited.

## Moving from an ApplicationSet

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

History and the original plan: [evolution phase 4](../archive/evolution/08-phase4-plan.md).
