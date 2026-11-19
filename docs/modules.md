# `modules/` — shared Terraform modules

Two modules, called conditionally from each generated app's
`launchpad-app-infra-template` repo based on that app's `descriptor.yaml`.
Neither module is applied directly from this repo — they exist to be
referenced, pinned to a tag, from elsewhere.

## `modules/storage`

Creates one `azurerm_storage_account` and grants a given identity
`Storage Blob Data Contributor` on it.

**Inputs**

| Name | Type | Description |
|---|---|---|
| `name` | string | Base name for the storage account. A random 6-char suffix is appended for global uniqueness, and the result is lowercased and truncated to 24 characters (the Azure storage account name limit). |
| `resource_group_name` | string | Resource group to create the storage account in — normally the app's own infra resource group, not the platform's. |
| `location` | string | Azure region — normally the same region as the app's resource group. |
| `principal_id` | string | Object ID of the identity to grant `Storage Blob Data Contributor`. See "Where `principal_id` comes from" below. |

**Outputs**

| Name | Description |
|---|---|
| `name` | The actual (suffixed) storage account name — use this, not your input `name`, when referencing it elsewhere (e.g. in the app's rendered `values.yaml`). |
| `id` | Full resource ID. |
| `primary_blob_endpoint` | The `https://<name>.blob.core.windows.net/` endpoint, for apps that need to construct blob URLs directly. |

## `modules/keyvault`

Creates one RBAC-authorized `azurerm_key_vault` (not access-policy based)
and grants a given identity `Key Vault Secrets User` on it — the role the
Secrets Store CSI Driver needs to read secrets at mount time.

**Inputs**

| Name | Type | Description |
|---|---|---|
| `name` | string | Base name for the vault. A random suffix is appended, same as `storage`. |
| `resource_group_name` | string | Resource group to create the vault in. |
| `location` | string | Azure region. |
| `tenant_id` | string | Your Entra tenant ID — the vault needs this even with RBAC authorization. |
| `principal_id` | string | Object ID of the identity to grant `Key Vault Secrets User`. |

**Outputs**

| Name | Description |
|---|---|
| `name` | The actual (suffixed) vault name — this is what goes into the chart's `secretProviderClass.keyvaultName`. |
| `id` | Full resource ID. |
| `uri` | The vault's `https://<name>.vault.azure.net/` URI. |

## How apps use them (since v0.10.0)

Apps don't call the resource modules directly. Each app's infrastructure
folder (`<app>-infra`, or `infrastructure/` of a single repo `<app>`) calls
one module, `modules/app-environment`, which creates the environment's
resource group and identity and calls `storage`, `keyvault`, `sql`,
`servicebus` and `redis` by relative path according to the app's
`descriptor.yaml`:

```hcl
module "environment" {
  source = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/app-environment?ref=v0.10.0"
  # every input passed through from the app's variables.tf
}
```

One `?ref=` pins the whole set. It moves only when the app is bumped to a
new platform release (`scripts/bump-platform-ref.sh`, [release](./processes/release-platform.md)).
Inputs, outputs and the calling pattern:
[`../modules/app-environment/README.md`](../modules/app-environment/README.md).
An app's own extras go in its `custom.tf`.

## Where `principal_id` comes from

The resource modules expect the *app's own* identity, not a platform identity —
each app instance gets its own `azurerm_user_assigned_identity`
(created by `modules/app-environment`), federated for
use inside the AKS cluster via workload identity. That identity's
`principal_id` is what gets passed into both modules here, and it's also
what the chart's `SecretProviderClass` implicitly relies on having
Key Vault access at mount time. `app-environment` creates that identity once per environment and passes it
to every resource module it calls.

## Naming

Azure enforces tight name constraints that these modules handle for you,
but worth knowing about if you see an odd generated name:

- **Storage accounts**: 3–24 characters, lowercase letters and digits only,
  globally unique across all of Azure. The module strips hyphens from your
  `name`, appends a random suffix, lowercases, and truncates to 24 — so a
  `name` longer than ~18 characters will get truncated before the suffix is
  even considered; keep `name` short (under 12 characters is safest).
- **Key Vaults**: 3–24 characters, alphanumeric and hyphens, globally
  unique. Same truncation behavior applies.

If you get a "name already exists" error despite the random suffix, it's
almost always because `name` was too long and got truncated to something
that collided — shorten your input `name`.
