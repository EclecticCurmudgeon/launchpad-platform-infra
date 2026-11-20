# `chart/` — the shared Helm chart

One generic Helm chart every Launchpad-bootstrapped app deploys with,
regardless of how many processes it runs or which Azure resources it
declared. This is the direct implementation of the "shared, generic Helm
chart" component from the ArgoCD/Helm rendering target design doc.

## `values.yaml` reference

### `components[]`

The core of the chart. Each entry becomes one Deployment + one Service.
An app with a single web process has one entry; a frontend/middleware/
backend-shaped app has three — same chart either way.

| Field | Type | Description |
|---|---|---|
| `name` | string | Component name, used in resource naming (`<release>-<name>`) and label selectors. Must be unique within the app. |
| `image.repository` | string | Full ACR path, e.g. `launchpadacrxxxxxx.azurecr.io/orders-service`. Set by the generic renderer, not hand-authored. |
| `image.tag` | string | Image tag — normally a git SHA or semver tag from the app's build pipeline. Set by the generic renderer. |
| `port` | int | Container port the process listens on. |
| `replicas` | int | Pod replica count. Defaults to `1`. |
| `resources` | object | Standard Kubernetes `resources.requests`/`resources.limits` block, passed through as-is. |
| `env` | list | Standard Kubernetes `env` entries, passed through as-is. |
| `secretProviderClassName` | string | Name of a `SecretProviderClass` (see below) for this component to mount secrets from. Blank = no secret volume for this component. |
| `secretMountPath` | string | Where the secret volume is mounted if `secretProviderClassName` is set. Defaults to `/mnt/secrets`. |

### `workloadIdentity`

| Field | Type | Description |
|---|---|---|
| `clientId` | string | The Azure Workload Identity client ID for this app instance — the `identity_client_id` output from that instance's `launchpad-app-infra-template` apply. When set, the chart renders a `ServiceAccount` annotated with this client ID, labels every pod `azure.workload.identity/use: "true"`, and sets `serviceAccountName` on every component's pod spec so the federation actually applies. Blank (the default) means pods run under the default ServiceAccount — only correct for an instance that declared no Azure resources at all. |

### `secretProviderClass`

One `SecretProviderClass` resource per app instance (not per component —
components that need it point at the same one via `secretProviderClassName`).
Authenticates using `workloadIdentity.clientId` above, not the node's shared
identity — each app's `SecretProviderClass` can only read the vault its own
federated identity was actually granted `Key Vault Secrets User` on.

| Field | Type | Description |
|---|---|---|
| `enabled` | bool | Renders the `SecretProviderClass` resource at all. `false` (default) means an app that didn't declare `keyvault` gets none of this — no dangling resource, no dead reference. |
| `name` | string | Name of the `SecretProviderClass` — this is what a component's `secretProviderClassName` should match. |
| `keyvaultName` | string | The Key Vault name from `modules/keyvault`'s `name` output. |
| `tenantId` | string | Your Entra tenant ID. |
| `secrets` | list of `{objectName}` | Which secrets in the vault to mount, by name. |

### `extraManifests[]`

Escape hatch. Each entry is rendered as a raw manifest, verbatim, for the
rare resource type the generic templates above don't cover — a
`ConfigMap`, a `HorizontalPodAutoscaler`, whatever a specific app needs
that isn't worth generalizing into the shared templates yet.

## Example: single-component app, no Key Vault (`catalog-service`)

```yaml
components:
  - name: web
    image:
      repository: launchpadacrxxxxxx.azurecr.io/catalog-service
      tag: "a1b2c3d"
    port: 8080
    replicas: 1

secretProviderClass:
  enabled: false
```

## Example: app using Key Vault (`orders-service`)

```yaml
components:
  - name: web
    image:
      repository: launchpadacrxxxxxx.azurecr.io/orders-service
      tag: "d4e5f6a"
    port: 8080
    replicas: 1
    secretProviderClassName: orders-service-secrets
    secretMountPath: /mnt/secrets

workloadIdentity:
  clientId: "11111111-2222-3333-4444-555555555555"

secretProviderClass:
  enabled: true
  name: orders-service-secrets
  keyvaultName: ordersvc-kv-a1b2c3
  tenantId: "00000000-0000-0000-0000-000000000000"
  secrets:
    - objectName: db-connection-string
```

This is exactly the shape the generic renderer in `launchpad-platform-api`
is responsible for producing per instance — merging the app's
`descriptor.yaml`, the Terraform outputs from its infra repo, and the
instance metadata in `launchpad-gitops` into a `values.yaml` like this one.

## Publish as an OCI chart

**Since 2026-10-30 this is automated:** bump `version` in `Chart.yaml` and push
to `main`; the **Publish Chart** workflow publishes it
([process page](./processes/publish-chart.md)). The manual steps below are
kept for reference and break-glass use.

### Manual publishing (reference)

Requires `cluster/` to already be applied (for the ACR).

```bash
cd chart
az acr login --name <acr-name>

helm package .
# produces launchpad-app-chart-0.1.0.tgz, version from Chart.yaml

helm push launchpad-app-chart-0.1.0.tgz oci://<acr-login-server>/helm
# expect: Pushed: <acr-login-server>/helm/launchpad-app-chart:0.1.0
```

**No Docker installed/running?** `az acr login`'s normal path shells out
to Docker to store the credential, and fails with `DOCKER_COMMAND_ERROR`
if it's missing. Skip Docker entirely with `--expose-token` and log
helm in directly instead:

```bash
ACR_TOKEN=$(az acr login --name <acr-name> --expose-token --output tsv --query accessToken)
helm registry login <acr-login-server> \
  --username 00000000-0000-0000-0000-000000000000 \
  --password "$ACR_TOKEN"
```

That username is a real ACR convention (a fixed placeholder meaning "the
password is a token, not a user credential"), not a typo. `helm package`
and `helm push` proceed exactly as above once this login succeeds.

Bump `version` in `Chart.yaml` before re-packaging when the chart changes —
`helm push` will refuse to silently overwrite an existing tag.

An ArgoCD `Application` (one per instance, in
`launchpad-gitops/applications/<app>/<instance>/application.yaml`) then references it like any other Helm OCI source:

```yaml
source:
  repoURL: oci://<acr-login-server>/helm
  chart: launchpad-app-chart
  targetRevision: "0.1.0"
  helm:
    valueFiles:
      - $values/manifests/orders-service/environments/values.yaml
```

## Secrets troubleshooting

**Pod stuck `ContainerCreating`, event mentions
`FailedMount ... secrets-store.csi.k8s.io`.** Almost always one of:

1. The app's managed identity doesn't actually have `Key Vault Secrets
   User` on the vault yet — check the role assignment from
   `modules/keyvault` applied cleanly, and that RBAC propagation (can take
   a couple of minutes) has finished.
2. `workloadIdentity.clientId` is blank or wrong in the rendered
   `values.yaml` — the `SecretProviderClass`'s `clientID` parameter comes
   straight from it, and a mismatch here fails silently at mount time
   rather than at apply time.
3. The federated identity credential's `subject` (set in
   `launchpad-app-infra-template`) doesn't exactly match
   `system:serviceaccount:<namespace>:<release-name>-sa` for where this
   is actually deployed — namespace or release name drift between the
   Terraform side and the GitOps side is the most common cause of this.
4. `keyvaultName` or `tenantId` in the rendered `values.yaml` doesn't match
   the real vault — compare against `modules/keyvault`'s `name` output for
   that instance, not the input `name` you gave the module (they differ —
   see "Naming" in `modules.md`).
5. `objectName` in `secrets[]` doesn't match an actual secret name in the
   vault. `az keyvault secret list --vault-name <name>` to check.

**`SecretProviderClass` resource simply doesn't exist.** Check
`secretProviderClass.enabled` actually rendered as `true` in the applied
`values.yaml` — if the app's `descriptor.yaml` didn't declare `keyvault`,
this is correct behavior, not a bug.
