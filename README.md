# launchpad-platform-infra

The Launchpad platform: everything the platform team owns except the
platform-api application itself. Released as one tag (`vX.Y.Z`); apps pin
that tag.

**Documentation: [docs/README.md](./docs/README.md).** Start with
[How Launchpad works](./docs/how-launchpad-works.md); to run it, the
[demo guide](./docs/poc-demo-guide.md).

| Folder | What | Docs |
|---|---|---|
| `cluster/` | Terraform for the shared platform: AKS, ACR, platform Key Vault, ArgoCD, edge, Entra apps, platform-api config | [cluster.md](./docs/cluster.md), [pattern](./docs/patterns/terraform/core-platform.md) |
| `azure-devops/` | Terraform for Azure DevOps: shared variable groups, each app's pipelines | [provision-pipelines](./docs/processes/provision-pipelines.md) |
| `modules/` | Terraform modules app environments are built from (`app-environment` + resource modules) | [modules.md](./docs/modules.md), [pattern](./docs/patterns/terraform/app-shared-module.md) |
| `chart/` | the shared Helm chart every app deploys with | [chart.md](./docs/chart.md) |
| `pipelines/`, `.github/workflows/wf-*` | the environment and build pipelines apps call (Azure DevOps templates, GitHub reusable workflows) | [pipelines/README.md](./pipelines/README.md) |
| `scripts/` | bootstrap, release bumps, setup and check scripts | linked from each [process page](./docs/processes/README.md) |
| `tools/render-values/` | renders Terraform outputs into GitOps values | [create-environment](./docs/processes/create-environment.md) |

Application source, app Terraform roots and the GitOps manifests live in
their own repos (`launchpad-dotnet-app-template`,
`launchpad-app-infra-template`, `launchpad-gitops`); that separation is
part of what the project demonstrates.
