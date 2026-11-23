# 11 — Phase 4 plan: resource modules (SQL, Service Bus, Redis)

**Status:** **done and verified live 2026-10-30**, released as **v0.4.2**
(v0.4.0 + two fixes found by the live test). `orders-service` moved to
v0.4.2 the same day (rollout step 5): ci and qa each applied with
`0 added, 1 changed (storage account, in place), 0 destroyed`; both healthy.
Implements Phase 4 of [`09-platform-v2-design.md`](09-platform-v2-design.md) §6.5.

## Executive summary

Apps can now ask for three more resource types besides storage and Key
Vault: **Azure SQL** (serverless), **Azure Service Bus** and **Azure Managed
Redis**. Each environment gets its own instance, and the app reaches it
**passwordless**, as its environment's managed identity: the platform hands
it endpoints, never secrets. The infrastructure moves to the azurerm 4.x
Terraform provider, which Managed Redis requires. Every new app's code
template includes the client libraries and a `/health/dependencies` endpoint
that proves each resource works end to end.

## Workflow

```mermaid
flowchart LR
  A["scaffold / create_environment<br/>resources: sql, servicebus, redis"] --> B[wf-create-environment]
  B --> C[terraform apply: SQL server+db, SB namespace+queue, Managed Redis, RBAC]
  C --> D[SQL step: CREATE USER for the env identity]
  D --> E[render values: SQL_SERVER, SERVICEBUS_NAMESPACE, REDIS_HOST, ...]
  E --> F[ArgoCD deploys; app uses DefaultAzureCredential]
  F --> G["/health/dependencies: sql ✓ servicebus ✓ redis ✓"]
```

## Work items

| # | Item | Where | Status |
|---|---|---|---|
| 4.1 | azurerm 3.x → **4.81**: provider pins; AKS `managed` removed; Key Vault `rbac_authorization_enabled`; federated credential `user_assigned_identity_id` | cluster, modules, infra template | validated |
| 4.2 | Modules **`sql`**, **`servicebus`**, **`redis`** | `modules/` | **verified live** (SQL in `sql_location`, v0.4.1) |
| 4.3 | Infra template: 3 new conditional modules, outputs, sizing variables, allowed types | `launchpad-app-infra-template` | validated |
| 4.4 | **SQL database user** step (`CREATE USER … WITH SID, TYPE = E`) with a temporary runner firewall rule | `wf-create-environment.yml` | **verified live** (go-sqlcmd pinned, v0.4.2) |
| 4.5 | Renderer: endpoint env vars per resource type | `tools/render-values` | 5 tests |
| 4.6 | platform-api: `KNOWN_RESOURCES` += sql, servicebus, redis (tool dropdowns) | `launchpad-platform-api` | 10 tests |
| 4.7 | .NET template: SDK clients + `/health/dependencies` | `launchpad-dotnet-app-template` | **verified live** (compiles in ACR; `InvariantGlobalization` off for SqlClient) |
| 4.8 | **Plan Cluster Infrastructure** workflow (plan-only) | platform-infra | lint clean |
| 4.9 | `bump-platform-ref.sh` re-syncs template-owned files (needed: old infra repos pin azurerm 3.x) | platform-infra | syntax checked |
| 4.10 | Docs: [`../resources.md`](../../resources.md), process pages | platform-infra | written |

## Decisions

* **P4-1. No SQL free offer (for now).** azurerm doesn't expose it, and
  Microsoft's API describes it as allowed on **one database per
  subscription**, which breaks with one database per environment. Serverless
  with auto-pause instead (idle ≈ storage only). The free offer can be added
  later for one chosen environment via the `azapi` provider.
* **P4-2. SQL reachability: "Allow Azure services" + Entra-only auth.** The
  rule opens network reachability from Azure (the cluster's outbound IP), not
  access: there are no SQL logins or passwords at all. Tighten to the
  cluster's egress IP later if needed.
* **P4-3. SQL users via `WITH SID, TYPE = E`**, not `FROM EXTERNAL PROVIDER`:
  when a service principal issues the latter, the SQL server's identity
  needs Entra **Directory Readers**, which isn't granted. The SID is the
  managed identity's **client ID** (per Microsoft's docs).
* **P4-4. Managed Redis: `Balanced_B0`, no HA, access keys off, Entra access
  policy for the env identity; RESP3** in the client (per the vendor sample).
* **P4-5. Service Bus: Basic, local (SAS) auth off**, Data Sender + Receiver
  for the env identity, one queue `default` (D4).
* **P4-6. SQL server region: `sql_location`, default `centralus`.** This
  subscription can't create SQL servers in eastus/eastus2/northcentralus
  (`ProvisioningDisabled`); everything else stays in eastus. The module's
  name suffix is keyed on region, because a failed create leaves the name
  reserved (ledger 47). Lift with a support request, then
  `sql_location = null` per environment.

## Rollout (needs you)

1. Push platform-infra; run **Plan Cluster Infrastructure**; review the plan
   (expect provider-upgrade noise, no replacements of AKS/ACR/Key Vault).
2. If the plan is clean: **Apply Cluster Infrastructure**.
3. Tag **v0.4.0**; push both templates (already pinned to v0.4.0) and
   platform-api (new resource types).
Steps 1–4 done 2026-10-30 (plan: 0 add, 1 in-place AKS change, 0 destroy).

4. Prove it: scaffold a throwaway app with `sql, servicebus, redis`, check
   `/health/dependencies`, decommission it.
5. `bump-platform-ref.sh v0.4.0` for `orders-service` (re-syncs its infra
   repo to the azurerm 4.x template), then re-run its environments.

## Verify items (resolved 2026-10-30)

* `sqlcmd`: **not** in the ubuntu-26.04 runner's apt (ledger 48); now
  go-sqlcmd v1.10.0 from its GitHub release, SHA-256 pinned.
  `--authentication-method ActiveDirectoryDefault` does use the job's
  `az login` (verified: user created).
* The .NET code compiles in the ACR build (verified), but SqlClient needs
  `InvariantGlobalization` off (ledger 49).
* Managed Redis B0 provisioned within the same ~9-minute Terraform run as
  the (failed) SQL server.

## Live proof (2026-10-30)

Throwaway app `probe-res` (`sql, servicebus, redis`), `ci` environment.
`https://probe-res-ci.launchpad.grot.io/health/dependencies` → HTTP 200:
sql ok ("connected as `1ee88a1e…`", the client ID of
`probe-res-ci-identity`, so the environment's own identity), servicebus
ok ("queue reachable"), redis ok ("ping 2 ms"). Then decommissioned.
