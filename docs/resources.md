# Resource types an app environment can have

> **In one sentence:** list them in `descriptor.yaml` (or `scaffold_service`'s
> `resources`); every environment gets its own instance, and the app reaches
> it passwordless with the settings below.

## Executive summary

Each resource type is a Terraform module in `modules/`. When an environment
is created, its resources are provisioned in that environment's own resource
group, its managed identity is granted access, and the endpoints are passed
to the app as environment variables. No secrets or connection strings with
passwords exist: the app signs in with `DefaultAzureCredential`, which uses
the AKS workload identity. `GET /health/dependencies` in the .NET template
checks every configured resource.

| Type | You get | App settings (env vars) | Identity's access | Default size / cost |
|---|---|---|---|---|
| `storage` | Storage account (7-day soft delete for blobs and containers) | `STORAGE_BLOB_ENDPOINT` | Storage Blob Data Contributor | Standard LRS, pay per use |
| `keyvault` | Key Vault (+ `db-connection-string` placeholder, mounted at `/mnt/secrets`) | `KEYVAULT_URI` | Key Vault Secrets User | standard, ~free at POC volume |
| `sql` | Azure SQL server (Entra-only) + serverless database `app` | `SQL_SERVER`, `SQL_DATABASE` | database user: db_datareader, db_datawriter, db_ddladmin | GP_S_Gen5_1, 0.5 vCore min, pauses after 60 min idle; idle ≈ storage only |
| `servicebus` | Namespace (SAS auth off) + queue `default` | `SERVICEBUS_NAMESPACE`, `SERVICEBUS_QUEUE` | Data Sender + Data Receiver | Basic, ~$0.05 per million operations |
| `redis` | Azure Managed Redis (access keys off) | `REDIS_HOST`, `REDIS_PORT` | Entra access policy (default) | Balanced_B0, no HA, ~$6–7/month |

## Connecting (.NET, as in the template)

```csharp
var credential = new DefaultAzureCredential();
// SQL
new SqlConnection($"Server=tcp:{SQL_SERVER},1433;Database={SQL_DATABASE};Authentication=Active Directory Default;Encrypt=True;");
// Service Bus
new ServiceBusClient(SERVICEBUS_NAMESPACE, credential);
// Redis (Microsoft.Azure.StackExchangeRedis)
var o = ConfigurationOptions.Parse($"{REDIS_HOST}:{REDIS_PORT}"); o.Ssl = true; o.Protocol = RedisProtocol.Resp3;
await o.ConfigureForAzureWithTokenCredentialAsync(credential);
```

## Named secrets

Values an app needs but the platform can't provide (an API key for a third
party, a webhook secret) are **named secrets** (v0.8.0). List them in the
app's `descriptor.yaml` (needs `keyvault`), or with **Change resources** /
`update_service` `secrets`:

```yaml
resources: [storage, keyvault]
secrets: [stripe-api-key, webhook-signing-secret]
```

Each environment's Key Vault then holds a placeholder per name, and every
pod has the file `/mnt/secrets/<name>` (read it when you need it; a new
value appears within about 2 minutes without a restart). Set the values per
environment from the portal (Apps → **Details → Secrets → Set secret**, a
write-only form) or `set_secret`; the platform never shows or logs a value,
and the chat can't set them. The portal shows each secret as *set* or *not
set*. `db-connection-string` is the platform's own placeholder, always
present (environments created before v0.8.0 show it as *set* even if it
still holds the placeholder: it predates the marker tag). Names: lowercase letters, digits and hyphens, up to 63.

## Per-environment overrides

In `<app>-infra/environments/<env>.tfvars`: `servicebus_sku = "Standard"`
(topics), `redis_sku`, `redis_high_availability = true`,
`sql_auto_pause_delay_in_minutes = -1` (never pause). Then re-run
[create-environment](./processes/create-environment.md) for that env.

## SQL region (subscription restriction)

This subscription can't create SQL servers in `eastus` (also `eastus2`,
`northcentralus`): Azure fails the create with `ProvisioningDisabled` after
about 8 minutes. So the SQL server goes to `sql_location` (default
`centralus`) while everything else stays in the resource group's region;
cross-region latency (~25 ms, inferred) is fine for a POC. Check a region
before changing it (bash; `Available` = OK, `Visible` + a reason = blocked):

```bash
az rest --method get --url "https://management.azure.com/subscriptions/$(az account show --query id -o tsv)/providers/Microsoft.Sql/locations/<region>/capabilities?api-version=2021-11-01" --query "{status:status,reason:reason}"
```

Set `sql_location = null` in `environments/<env>.tfvars` to keep SQL in the
resource group's region once the restriction is lifted.

### Asking Azure to lift it (optional, manual)

Only Azure support can lift a region restriction; nothing needs it today
(`centralus` works).

1. Azure portal → **Help + support → Create a support request**.
2. Issue type **Service and subscription limits (quotas)**; your
   subscription; Quota type **SQL Database**.
3. Details: request **region access** for `East US` (and `East US 2` if you
   like), resource **SQL Database (logical server)**, one server per app
   environment; reason: "proof of concept, serverless databases".
4. Submit; typically answered in 1-3 business days.
5. **Verify** with the capabilities call above (`Available`), then set
   `sql_location = null` per environment (or change the template default)
   and re-run create-environment. Changing a SQL server's region recreates
   it (data lost; no backups in the POC).

## Adding a resource type

A module under `modules/`, a conditional block + outputs in the infra
template (and its allowed list), its env vars in `tools/render-values`, the
literal in platform-api's `KNOWN_RESOURCES`, a client + health check in the
.NET template, a row here; then [release](./processes/release-platform.md).
Design: [`architecture/11-phase4-plan.md`](archive/v2-build/11-phase4-plan.md).
