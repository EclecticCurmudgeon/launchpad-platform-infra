# `modules/`: the Terraform modules

The building blocks of an app environment, released with the platform tag.
Apps call **one** of them, `app-environment`, which calls the others
according to the app's `descriptor.yaml`. The platform's own `cluster/`
reuses only `keyvault` (by local path).

| Module | Creates | Detail |
|---|---|---|
| [`app-environment`](../modules/app-environment/README.md) | one environment: resource group, managed identity federated to the app's Kubernetes ServiceAccount, and the resource modules below | the only module apps call |
| `storage` | storage account; *Storage Blob Data Contributor* for the app identity | [resources.md](./resources.md) |
| `keyvault` | RBAC vault; *Key Vault Secrets User* for the app, placeholders for named secrets | [resources.md](./resources.md) |
| `sql` | Azure SQL server + serverless database, Entra-only auth | [resources.md](./resources.md) |
| `servicebus` | Service Bus namespace; sender/receiver roles for the app | [resources.md](./resources.md) |
| `redis` | Azure Cache for Redis, Entra auth | [resources.md](./resources.md) |

How the modules are designed (contract, names, access, placeholders, flags)
and how apps consume them: [Terraform for app environments](./patterns/terraform/app-shared-module.md).

## How apps call them

```hcl
module "environment" {
  source = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/app-environment?ref=vX.Y.Z"
  # every input passed through from the app's variables.tf
}
```

One `?ref=` pins the whole set. It moves only when the app is bumped to a
new platform release (`scripts/bump-platform-ref.sh`,
[release process](./processes/release-platform.md)). An app's own extras go
in its `custom.tf`.

## Naming

Azure names are global and length-limited; each module appends a random
6-character suffix and truncates:

- **Storage accounts**: 3–24 lowercase letters and digits. Hyphens are
  stripped; keep the base name under ~12 characters.
- **Key Vaults**: 3–24 characters, letters, digits and single hyphens.

A "name already exists" error despite the suffix almost always means the
base name was too long and was truncated into a collision: shorten it.
`app-environment` budgets the base names for you.
