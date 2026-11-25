# Cost view

> **In one sentence:** the Apps page shows what each app environment and
> the shared platform cost, yesterday and this month, from Azure's own cost
> data.

## Executive summary

Azure Cost Management records the actual cost of every resource group.
platform-api reads it (free to query) and groups it: each `{app}-{env}-rg`
is an app environment; `launchpad-rg` and AKS's node resource group are the
shared platform. The Apps page shows the platform's cost for the latest day
Azure has data for and month to date, and the same two numbers per
environment. Azure's data runs about 8-24 hours behind, so today's spend
isn't there yet; results are cached for an hour.

## How it works

```mermaid
flowchart LR
  A[Apps page or<br/>get_costs] --> B[platform-api<br/>cache 1 hour]
  B --> C[Azure Cost Management:<br/>cost per resource group]
  C --> B --> A
```

1. **The Apps page asks for costs** (or you call `get_costs`).
2. **platform-api queries Azure Cost Management** for the subscription,
   grouped by resource group (the query is free).
3. **It sorts the groups**: each `{app}-{env}-rg` is an app environment;
   `launchpad-rg` and the AKS node resource group are the shared platform.
4. **You see** the latest day with data and month to date, for the platform
   and per environment. Azure's data is 8–24 hours behind; results are
   cached for an hour.

## Run it

Portal: **Apps** (platform total at the top, a Cost column per
environment). MCP: `get_costs {}` or `get_costs {"appName":"orders-service"}`.

## Automated vs manual

Automated (role: Cost Management Reader on the subscription for
platform-api's identity, `cluster/platform-api.tf`).

## Repos and files involved

| Repo | Files | Role |
|---|---|---|
| `launchpad-platform-api` | `src/costs.ts` (`summarizeCosts`, unit-tested) | query and grouping |
| `launchpad-platform-infra` | `cluster/platform-api.tf` (`azurerm_role_assignment.platform_api_cost_reader`) | Cost Management Reader for platform-api |

## Troubleshooting

| Symptom | Fix |
|---|---|
| "No access to cost data" | Apply Cluster (grants the role); allow a few minutes |
| A new environment shows no cost | Azure hasn't billed it yet (up to a day) |
| "rate-limited" | Wait a minute; results are cached for an hour once fetched |
