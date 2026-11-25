# Pattern: GitOps for many apps with one ApplicationSet

> **In one sentence:** one ArgoCD ApplicationSet watches a folder tree in
> the GitOps repo and turns every `<app>/<env>/` folder into an ArgoCD
> Application from a single template, so adding a folder deploys an
> environment and deleting it removes one.

This was Launchpad's way of deploying apps **until v0.12.0**; today it uses
[App-of-Apps](./gitops-app-of-apps.md). Both are available patterns: this
page says how to build this one, when to pick it, and how to move to the
other. The rest of the GitOps flow (the shared chart in a registry, values
rendered by the pipelines, ArgoCD syncing from `main`) is the same in both.

## At a glance

**In plain words:** you write the shape of an Application once, as a
template inside an ApplicationSet. ArgoCD's Git generator lists the
folders that match `manifests/*/*` in the GitOps repo and stamps out one
Application per folder, filling in the name and namespace from the folder
path (`orders-service/qa` becomes Application and namespace
`orders-service-qa`). Each folder holds only a `values.yaml`. Pipelines
never write ArgoCD objects; they only add, change or delete values files.

```mermaid
flowchart LR
  A[pipeline writes<br/>manifests/app/env/values.yaml] --> B[(GitOps repo)]
  B --> C[ApplicationSet<br/>Git generator: manifests/*/*]
  C --> D[Application app-env<br/>from the one template]
  D --> E[chart from registry<br/>+ that values.yaml]
  E --> F[namespace app-env]
```

1. **A pipeline renders values** for one environment and commits
   `manifests/<app>/<env>/values.yaml` to the GitOps repo.
2. **The ApplicationSet's Git generator** sees a new (or changed) folder
   matching `manifests/*/*`.
3. **It generates an Application** named `<app>-<env>` from its template:
   the shared chart from the registry, plus this folder's `values.yaml`.
4. **ArgoCD syncs it** into namespace `<app>-<env>`.
5. **Deleting the folder** deletes the generated Application, and its
   resources finalizer deletes the workloads.

### Repos and files involved (Launchpad, up to v0.12.0)

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/argocd.tf` (`local.launchpad_apps_applicationset`, an `extraObjects` entry on the argo-cd Helm release); last version at commit `afdda9e` | the ApplicationSet: generator, template, sync policy |
| | `cluster/variables.tf` (`app_chart_version`) | the one chart version every instance used |
| | `.github/workflows/wf-create-environment.yml`, `pipelines/templates/create-environment.yml`, `tools/render-values/` | render and commit `values.yaml` |
| `launchpad-gitops` | `manifests/<app>/<env>/values.yaml` | one folder per environment, values only |
| Registry (ACR) | `helm/launchpad-app-chart` | the shared chart |

## How to build it

```yaml
apiVersion: argoproj.io/v1alpha1
kind: ApplicationSet
metadata:
  name: launchpad-apps
  namespace: argocd
spec:
  goTemplate: true
  goTemplateOptions: ["missingkey=error"]
  syncPolicy:
    preserveResourcesOnDeletion: true      # see Rules
  generators:
    - git:
        repoURL: https://github.com/<owner>/<gitops-repo>.git
        revision: main
        directories:
          - path: manifests/*/*            # manifests/<app>/<env>
  template:
    metadata:
      name: '{{index .path.segments 1}}-{{index .path.segments 2}}'
    spec:
      project: default
      sources:
        - repoURL: <acr>.azurecr.io/helm   # no oci:// scheme
          chart: launchpad-app-chart
          targetRevision: 0.4.0
          helm:
            valueFiles:
              - '$values/{{.path.path}}/values.yaml'
        - repoURL: https://github.com/<owner>/<gitops-repo>.git
          targetRevision: main
          ref: values                      # the repo, only as $values
      destination:
        server: https://kubernetes.default.svc
        namespace: '{{index .path.segments 1}}-{{index .path.segments 2}}'
      syncPolicy:
        automated: { prune: true, selfHeal: true }
        syncOptions: [CreateNamespace=true]
```

Where it lives: Launchpad shipped it as an `extraObjects` entry on the
argo-cd Helm release in cluster Terraform, so the cluster apply owns it and
a from-scratch cluster gets it in the same apply. (A `kubernetes_manifest`
would need the ApplicationSet CRD to exist at plan time; Helm installs
CRDs before its templates.)

## Rules

* **Escape the template if a templating tool renders it first.** The
  argo-cd chart passes `extraObjects` through Helm's `tpl`, which eats
  `{{ ... }}`. Write ``{{`{{index .path.segments 1}}`}}``. *Failure seen:*
  ledger 24.
* **Helm OCI sources have no `oci://` scheme** in ArgoCD 2.x
  (`<acr>/helm` plus `chart:`); with the scheme it falls back to
  `helm pull --repo` and fails with "object required", which looks like an
  auth error. *Failure seen:* ledger 9.
* **`missingkey=error`**, so a folder at the wrong depth fails loudly
  instead of producing an Application named `-`.
* **Set `preserveResourcesOnDeletion: true`.** Without it, deleting or
  breaking the ApplicationSet deletes every generated Application, and
  their finalizers delete every app's workloads. With it, removing the
  ApplicationSet leaves the workloads running.
* **Only values go in the folders.** Anything per-instance that isn't a
  Helm value (a different chart version, an extra values file, sync
  options) needs a template change, which changes every instance.

## When to pick it

| Pick the ApplicationSet when | Pick [App-of-Apps](./gitops-app-of-apps.md) when |
|---|---|
| every instance is the same shape and differs only in values | instances sometimes need their own chart version, values files or sync options |
| you want the fewest files: one folder, one values file | you want each Application readable and reviewable as a file |
| a chart upgrade should move every instance at once (one variable) | a chart upgrade should roll out instance by instance |
| the generator can find instances from folder names | instances need metadata beside them (`instance.yaml`) |

Risk to weigh: the ApplicationSet is a single object that owns every app's
Application. A bad edit or delete affects all of them at once, which is why
`preserveResourcesOnDeletion` matters.

## Moving to App-of-Apps

Done once in Launchpad (v0.12.0) with **no pod restart** (5 pod UIDs and 2
Application UIDs unchanged). The full sequence, with what makes it safe,
is in [App-of-Apps: moving from an ApplicationSet](./gitops-app-of-apps.md#moving-from-an-applicationset).
History: [evolution phase 4 plan](../archive/evolution/08-phase4-plan.md).
