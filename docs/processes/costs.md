# Cost view

> **In one sentence:** the Apps page shows what each app environment and
> the shared platform cost, yesterday and this month, from Azure's own cost
> data.

## Executive summary

Azure Cost Management records the actual cost of every resource group.
platform-api reads it (free to query) and groups it: each `<app>-<env>-rg`
is an app environment; `launchpad-rg` and AKS's node resource group are the
shared platform. The Apps page shows the platform's cost for the latest day
Azure has data for and month to date, and the same two numbers per
environment. Azure's data runs about 8-24 hours behind, so today's spend
isn't there yet; results are cached for an hour.

## Workflow

```mermaid
flowchart LR
  P[Apps page / get_costs] --> A[platform-api, cache 1 h]
  A -->|Cost Management query by resource group| C[Azure Cost Management]
```

## Run it

Portal: **Apps** (platform total at the top, a Cost column per
environment). MCP: `get_costs {}` or `get_costs {"appName":"orders-service"}`.

## Automated vs manual

Automated (role: Cost Management Reader on the subscription for
platform-api's identity, `cluster/platform-api.tf`).

## Where things live

`launchpad-platform-api/src/costs.ts` (grouping in `summarizeCosts`, unit-tested).

## Troubleshooting

| Symptom | Fix |
|---|---|
| "No access to cost data" | Apply Cluster (grants the role); allow a few minutes |
| A new environment shows no cost | Azure hasn't billed it yet (up to a day) |
| "rate-limited" | Wait a minute; results are cached for an hour once fetched |
