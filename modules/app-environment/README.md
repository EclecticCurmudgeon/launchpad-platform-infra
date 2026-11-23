# modules/app-environment

One environment of one app: everything it needs in Azure. Every app's
infrastructure folder calls this module once, and that folder is applied
once per environment (`ci`, `qa`, …), each with its own state
`<app>/<env>.tfstate`. Evolution Phase 2
([`../../docs/evolution/07-phase2-plan.md`](../../docs/archive/evolution/07-phase2-plan.md)).

## What it creates

* resource group `<app>-<env>-rg`
* managed identity `<app>-<env>-identity`, federated to the Kubernetes
  service account `<app>-<env>-sa` in namespace `<app>-<env>`
* the resource modules listed in `enabled_resources`: `storage`, `keyvault`,
  `sql`, `servicebus`, `redis` (siblings in `modules/`, called by relative
  path, so one `?ref=` pins them all)

## Calling it

The app's `main.tf` (from `launchpad-app-infra-template`):

```hcl
module "environment" {
  source = "git::https://github.com/EclecticCurmudgeon/launchpad-platform-infra.git//modules/app-environment?ref=v0.10.0"

  app_name            = var.app_name
  env                 = var.env
  location            = var.location
  enabled_resources   = var.enabled_resources
  aks_oidc_issuer_url = var.aks_oidc_issuer_url
  # … every other input passed through (see variables.tf)
}
```

The caller owns the `azurerm` provider block (features) and the empty
`azurerm` backend; this module only declares `required_providers`. App
extras go in the caller's `custom.tf`, and can use this module's outputs
(e.g. `module.environment.resource_group_name`,
`module.environment.identity_principal_id`).

## Inputs

| Name | Default | Meaning |
|---|---|---|
| `app_name` | — | App name (lowercase, starts with a letter) |
| `env` | — | Environment, 2–8 lowercase letters/digits |
| `location` | `eastus` | Azure region |
| `enabled_resources` | `[]` | Resource types from `descriptor.yaml` |
| `aks_oidc_issuer_url` | — | AKS OIDC issuer for the federated credential |
| `namespace` | `<app>-<env>` | Kubernetes namespace override |
| `servicebus_sku` | `Basic` | `Basic` or `Standard` |
| `redis_sku` | `Balanced_B0` | Azure Managed Redis SKU |
| `redis_high_availability` | `false` | Doubles the cost |
| `sql_location` | `centralus` | Region for the SQL server |
| `sql_auto_pause_delay_in_minutes` | `60` | Serverless auto-pause |
| `secret_names` | `[]` | Named secrets (Key Vault placeholders) |
| `platform_api_principal_id` | `""` | platform-api's identity, to set secret values |

## Outputs

`resource_group_name`, `namespace`, `identity_client_id`,
`identity_principal_id`, `identity_name`, `storage_account_name`,
`storage_primary_blob_endpoint`, `keyvault_name`, `keyvault_uri`,
`sql_server_name`, `sql_server_fqdn`, `sql_database_name`,
`servicebus_namespace_fqdn`, `servicebus_queue_name`, `redis_hostname`,
`redis_port`. The caller re-exports all of them under the same names: the
values renderer reads them with `terraform output -json`.

## Compatibility

Inputs and outputs change only in a minor release with a default that keeps
the old behaviour; removing or renaming one is a breaking change called out
in the release notes.
