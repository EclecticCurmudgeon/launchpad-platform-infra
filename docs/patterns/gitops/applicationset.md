# GitOps pattern 2: one ApplicationSet (ALTERNATIVE)

> **Status: ALTERNATIVE, available, not in use.** Launchpad worked this way
> until v0.12.0. Today's pattern is [App-of-Apps](./app-of-apps.md).

> **In one sentence:** one ArgoCD ApplicationSet watches the GitOps repo
> and turns every environment folder into an Application from a single
> shared template, so adding a folder deploys an environment and deleting
> it removes one.

Part of the [GitOps patterns](./README.md).

## The idea

Instead of a page per environment, there is **one stencil**. ArgoCD looks
at the folder names in the GitOps repo (`orders-service/qa`) and stamps
out one Application per folder, filling in the name from the folder path.
Each folder holds only that environment's settings. Every environment is
exactly the same shape, because they all come from the same stencil.

## How it works

```mermaid
flowchart LR
  A[Pipeline writes the<br/>environment's settings] --> B[(GitOps repo)]
  B --> C[ApplicationSet<br/>finds every folder]
  C --> D[Application<br/>from the one template]
  D --> E[Chart + settings<br/>deployed to the cluster]
```

1. **The pipeline writes** `manifests/<app>/<env>/values.yaml`.
2. **The ApplicationSet** notices the new folder.
3. **It creates an Application** named `<app>-<env>` from its template:
   the shared chart plus that folder's settings.
4. **ArgoCD deploys it** into its own namespace.
5. **Deleting the folder** removes the Application and what it deployed.

## How it differs from the current pattern

| | 1. App-of-Apps (CURRENT) | 2. ApplicationSet (this page) |
|---|---|---|
| Each environment's Application | its own file | stamped from one template |
| Files per environment | settings + Application + notes | settings only |
| Upgrading the chart | per environment, one at a time if wanted | one setting moves every environment at once |
| Environments that differ | easy | hard: everything shares the template |
| A bad edit to the one top-level object | affects nothing else | affects every app at once (a safety setting, `preserveResourcesOnDeletion`, is essential) |

## When to pick it

Every environment is the same shape and differs only in its settings, you
want the fewest files, and one switch should upgrade everything together.

## Switching to it

Possible, but it is a step back from what Launchpad runs now. The way
Launchpad moved in the other direction, without redeploying any app, is
described on the [App-of-Apps page](./app-of-apps.md) (technical detail).

## Repos and files involved (Launchpad, up to v0.12.0)

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-infra` | `cluster/argocd.tf` (last version at commit `afdda9e`) | the ApplicationSet |
| | `cluster/variables.tf` (`app_chart_version`) | the one chart version every environment used |
| | the environment pipelines, `tools/render-values/` | write the settings |
| `launchpad-gitops` | `manifests/<app>/<env>/values.yaml` | one folder per environment, settings only |

## Technical detail

For engineers. Each section opens on click.

<details>
<summary><b>How to build it</b></summary>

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

</details>

<details>
<summary><b>Rules</b></summary>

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

</details>

<details>
<summary><b>Moving to App-of-Apps</b></summary>

Done once in Launchpad (v0.12.0) with **no pod restart** (5 pod UIDs and 2
Application UIDs unchanged). The full sequence, with what makes it safe,
is in [App-of-Apps: moving from an ApplicationSet](./app-of-apps.md).
History: [evolution phase 4 plan](../../archive/evolution/08-phase4-plan.md).

</details>
