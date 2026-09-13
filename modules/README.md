# modules/

Shared Terraform modules called conditionally from each generated app's
`launchpad-app-infra-template` repo, based on that app's `descriptor.yaml`.

- **`storage/`** — one `azurerm_storage_account`, plus a role assignment
  granting the app's managed identity `Storage Blob Data Contributor`.
- **`keyvault/`** — one `azurerm_key_vault` (RBAC-authorized, not access
  policies), plus a role assignment granting the app's managed identity
  `Key Vault Secrets User` so the Secrets Store CSI Driver can mount secrets
  from it at pod startup.

Both modules take a `principal_id` for the identity to grant access to —
in the app infra template this is the object ID of a user-assigned managed
identity created for that app instance, federated for use inside the AKS
cluster. Neither module creates that identity itself; it's expected to
already exist by the time these modules are called (see
`launchpad-app-infra-template`'s README once that repo is built out).

Consumed by pinning a tag of this whole repo, e.g.:

```hcl
module "storage" {
  source = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/storage?ref=v0.1.0"
  # ...
}
```
