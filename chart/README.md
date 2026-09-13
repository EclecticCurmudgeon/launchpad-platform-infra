# chart/

The one generic Helm chart every Launchpad-bootstrapped app deploys with.

## The component-list pattern

`values.components[]` is a list, not a single object — each entry produces
one Deployment + one Service. An app with just a web process has one entry;
an app shaped like frontend/middleware/backend has three, and it's still the
same chart. This is the mechanism that replaces the old per-app chart /
per-app rendering code path described in the ArgoCD/Helm rendering target
design doc.

## Secrets, mounted not duplicated

`values.secretProviderClass.enabled` toggles a single `SecretProviderClass`
resource on or off. When an app's `descriptor.yaml` declares `keyvault`, the
generic renderer (in `launchpad-platform-api`) sets this block and points the
relevant component's `secretProviderClassName` at it — the Secrets Store CSI
Driver (installed by `../cluster`) then mounts the vault's secrets as a
volume at pod startup. Apps that don't declare `keyvault` simply never get
this resource.

## Escape hatch

`values.extraManifests[]` renders arbitrary raw manifests as-is, for the rare
resource type the generic templates don't cover, without forking the chart.

## Publish as an OCI chart

After `../cluster` is applied and you have an ACR login server:

```bash
az acr login --name <acr-name>

helm package .
helm push launchpad-app-chart-0.1.0.tgz oci://<acr-login-server>/helm
```

Instance metadata in `launchpad-gitops` then references it by OCI reference
and tag, e.g. `oci://<acr-login-server>/helm/launchpad-app-chart` at
`0.1.0`, the same way an ArgoCD `Application` would reference any other
Helm repo.
