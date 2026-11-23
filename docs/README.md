# launchpad-platform-infra — Documentation

## Start here

* [**How Launchpad works**](./how-launchpad-works.md) — the end-to-end explanation: the parts, the flows, the security model, a glossary.
* [**Demo guide**](./poc-demo-guide.md) — the v2 demo, step by step from the portal.
* [**Prerequisites**](./prerequisites.md) — every one-time manual step, with exact instructions.
* [**Processes**](./processes/README.md) — one page per process, each opening with an executive summary and workflow.
* [**Resource types**](./resources.md) — what an app environment can get (storage, Key Vault, SQL, Service Bus, Redis) and how the app connects.


This repo holds everything the Launchpad platform team owns that isn't
runtime application code: the demo AKS cluster, the shared Terraform
modules, and the shared Helm chart. It used to be three separate repos;
they're one repo now because none of the three has an independent release
cadence yet at demo scale (see the root `README.md` for that reasoning).

Read these in order the first time through:

0. **[`runbook.md`](./runbook.md)** — the original v1 bootstrap sequence (superseded; history).

**New to this project, or handing it off?** Start at [`architecture/README.md`](./architecture/README.md) instead — full project context, the production-scale design this POC proves out, the repository map, the identity/security model, and current build status, all in one place.
1. **[`cluster.md`](./cluster.md)** — stand up the demo platform itself
   (resource group, AKS, ACR, Secrets Store CSI Driver, ArgoCD). Do this
   first; everything else in the Launchpad project depends on it existing.
2. **[`modules.md`](./modules.md)** — the `storage` and `keyvault` Terraform
   modules that each generated app's infra repo calls, and how to call them.
3. **[`chart.md`](./chart.md)** — the shared Helm chart every app deploys
   with, its `values.yaml` schema in full, and how to publish it.

**Reusing a pattern elsewhere?** [`patterns/`](./patterns/README.md) explains
Launchpad's patterns in project-independent terms, starting with
Terraform, as two separate patterns: [the core platform](./patterns/terraform-platform.md)
(bootstrap, cluster root, reviewed applies, releasing modules) and
[app environments](./patterns/terraform-apps.md) (state per app environment,
the `app-environment` module, resource modules, consuming releases);
[overview](./patterns/terraform.md).

## How the three fit together

```
                        ┌─────────────────────────────┐
                        │   launchpad-platform-infra   │
                        │                              │
                        │  cluster/   → AKS + ACR      │
                        │  modules/   → storage, kv    │
                        │  chart/     → generic chart  │
                        └───────┬──────────┬───────────┘
                                │          │
              consumed by       │          │       consumed by
                                ▼          ▼
        launchpad-app-infra-template   launchpad-gitops (via ArgoCD
        (calls modules/* by            Application referencing
         git ref, per app's            chart/* by OCI ref + tag)
         descriptor.yaml)
```

`cluster/` is applied once, by hand, before anything else. `modules/` and
`chart/` are then consumed by other repos by reference — `modules/` via a
pinned git tag in Terraform's `source = "git::...//modules/storage?ref=vX"`
syntax, `chart/` via an OCI artifact pushed to the ACR that `cluster/`
creates. Nothing in the other four Launchpad repos ever copies this code;
they all reference this repo at a tag.

## Versioning

The whole repo is tagged as a unit: `git tag v0.1.0 && git push --tags`.
A consumer pins one tag and gets the cluster Terraform, both modules, and
the chart all at whatever state they were in at that tag — there's no
independent versioning between the three yet. If at some point one of them
needs to move faster than the others (e.g. the chart iterating weekly while
the cluster Terraform is untouched for months), that's the signal to split
them back into separate repos — not a design flaw to work around now.

## Troubleshooting index

| Symptom | See |
|---|---|
| `terraform apply` fails authenticating the `kubernetes`/`helm` provider on a from-scratch cluster | [`cluster.md` § Apply](./cluster.md#apply) |
| Storage account or Key Vault name collision / length error | [`modules.md` § Naming](./modules.md#naming) |
| Pod stuck `ContainerCreating` waiting on a CSI volume | [`chart.md` § Secrets troubleshooting](./chart.md#secrets-troubleshooting) |
| `helm push` to ACR fails with auth error | [`chart.md` § Publish](./chart.md#publish-as-an-oci-chart) |
