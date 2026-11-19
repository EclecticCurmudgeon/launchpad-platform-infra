# modules/

Shared Terraform modules.

* `app-environment/`: one environment of one app (resource group, identity,
  chosen resources). Every app's infrastructure folder calls it. See
  [`app-environment/README.md`](./app-environment/README.md).
* `storage/`, `keyvault/`, `sql/`, `servicebus/`, `redis/`: the resource
  types, called by `app-environment` according to the app's `descriptor.yaml`.

**See [`../docs/modules.md`](../docs/modules.md) for inputs/outputs,
where `principal_id` comes from, and naming/troubleshooting notes.**
