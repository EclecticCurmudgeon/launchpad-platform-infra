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
| `storage` | Storage account | `STORAGE_BLOB_ENDPOINT` | Storage Blob Data Contributor | Standard LRS, pay per use |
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

## Per-environment overrides

In `<app>-infra/environments/<env>.tfvars`: `servicebus_sku = "Standard"`
(topics), `redis_sku`, `redis_high_availability = true`,
`sql_auto_pause_delay_in_minutes = -1` (never pause). Then re-run
[create-environment](./processes/create-environment.md) for that env.

## Adding a resource type

A module under `modules/`, a conditional block + outputs in the infra
template (and its allowed list), its env vars in `tools/render-values`, the
literal in platform-api's `KNOWN_RESOURCES`, a client + health check in the
.NET template, a row here; then [release](./processes/release-platform.md).
Design: [`architecture/11-phase4-plan.md`](./architecture/11-phase4-plan.md).
