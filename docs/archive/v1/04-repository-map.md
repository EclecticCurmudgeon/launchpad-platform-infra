# Repository map and data flow

> **Superseded: this describes the v1 design (Sept-Oct 2026: laptop-hosted API, one long synchronous scaffold, ci only).** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](../../how-launchpad-works.md); one page per process in
> [`processes/`](../../processes/README.md). Kept for history.

## The 5 prestaged repos

| Repo | Owns | Prestaged or generated |
|---|---|---|
| `launchpad-platform-infra` | Cluster Terraform (`cluster/`), shared Terraform modules (`modules/`), the shared Helm chart (`chart/`) | Prestaged, by hand, once |
| `launchpad-dotnet-app-template` | The GitHub template for a generated app's source: minimal .NET app, Dockerfile, `descriptor.yaml` | Prestaged (as a *template*) |
| `launchpad-app-infra-template` | The GitHub template for a generated app's infra: per-app Terraform, workload identity, conditional module calls | Prestaged (as a *template*) |
| `launchpad-gitops` | The single repo ArgoCD watches: the ApplicationSet definition plus per-instance `manifests/<app>/` folders | Prestaged (the ApplicationSet); instance folders are generated |
| `launchpad-platform-api` | The Node/TypeScript orchestrator and MCP server (`scaffold_service`, `get_service_status`) | Prestaged |

Generated (never prestaged, never hand-created): `<app>-src` and
`<app>-infra` for each bootstrapped application — e.g. `orders-service-src`,
`orders-service-infra`, `catalog-service-src`, `catalog-service-infra`.

## Why exactly these two collapses, and no others

`launchpad-platform-infra` used to be three repos (cluster bootstrap,
Terraform modules, the chart) — merged because none of the three has an
independent release cadence yet at demo scale. Two things were
deliberately **not** collapsed, even though it would have been just as
easy:

- **Source and infra stay separate** (`launchpad-dotnet-app-template` /
  `launchpad-app-infra-template`, and correspondingly `<app>-src` /
  `<app>-infra`). This split *is* the golden-path pattern this whole
  project exists to prove — collapsing it would demonstrate the opposite
  of the point.
- **`launchpad-gitops` stays standalone.** ArgoCD needs one clean repo to
  watch; mixing in app source, infra, or orchestration logic would break
  the single-purpose property the ApplicationSet pattern depends on.

## The end-to-end data flow (one `scaffold_service` call)

```
launchpad-platform-api (scaffold_service)
  │
  ├─ 1. GitHub generate-from-template ──► <app>-src (from launchpad-dotnet-app-template)
  │        commits real descriptor.yaml ──► triggers <app>-src's build-push.yml
  │        (waits for image build to succeed; commit SHA becomes the image tag)
  │
  ├─ 2. GitHub generate-from-template ──► <app>-infra (from launchpad-app-infra-template)
  │        sets repo variables, dispatches plan-apply.yml with enabled_resources
  │        (waits for terraform apply to succeed)
  │        <app>-infra's Terraform:
  │          - creates the app's resource group
  │          - creates a per-app managed identity + federated credential
  │            (Azure Workload Identity — see 05-identity-and-security.md)
  │          - conditionally calls launchpad-platform-infra//modules/{storage,keyvault}
  │        uploads terraform output -json as a workflow artifact ("tf-outputs")
  │
  ├─ 3. downloads the tf-outputs artifact
  │
  ├─ 4. generic renderer (pure function, no I/O):
  │        merges descriptor + tf-outputs + image tag
  │        ──► produces this instance's values.yaml
  │            (referencing launchpad-platform-infra//chart's schema)
  │        ──► produces instance.yaml (small metadata record)
  │
  └─ 5. commits both files into launchpad-gitops under manifests/<app>/
           │
           ▼
     ArgoCD's ApplicationSet (in launchpad-gitops, applied once)
     notices the new directory on its next reconcile
           │
           ▼
     creates an ArgoCD Application:
       - chart source: OCI, from launchpad-platform-infra//chart, published to ACR
       - values source: this repo, this instance's values.yaml
           │
           ▼
     deploys to the AKS cluster (from launchpad-platform-infra//cluster)
```

Nothing in this flow is a live/synchronous "deploy" call from the platform
API — the last real action the API takes is a `git commit`. Everything
from ArgoCD onward is that system's own reconciliation loop, which is the
entire point of GitOps: the platform API's job ends at "describe the
desired state," not "make it so."

## Where descriptor.yaml's data actually goes

`descriptor.yaml` (app name, declared resources, port) lives only in the
*source* repo. Nothing in `launchpad-app-infra-template`'s Terraform reads
it directly — `launchpad-platform-api` reads it once, at bootstrap time,
and translates it into the infra repo's `enabled_resources` Terraform
variable. This keeps the two template repos decoupled from each other;
see `launchpad-app-infra-template/docs/architecture.md` for the fuller
version of this argument.
