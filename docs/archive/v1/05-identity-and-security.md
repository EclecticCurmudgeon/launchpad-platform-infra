# Identity and security, end to end

> **Superseded: this describes the v1 design (Sept-Oct 2026: laptop-hosted API, one long synchronous scaffold, ci only).** The current end-to-end explanation (platform v2, v0.7.0) is
> [`how-launchpad-works.md`](../../how-launchpad-works.md); one page per process in
> [`processes/`](../../processes/README.md). Kept for history.

Two entirely separate auth mechanisms exist in this project, easy to
conflate but serving different purposes:

1. **Entra ID service-to-service auth**, protecting `launchpad-platform-api`
   itself — who is allowed to *call* `scaffold_service`.
2. **Azure Workload Identity**, federating each *generated app instance*
   to its own managed identity — what that app's own running pod is
   allowed to access in Azure (specifically, Key Vault).

These never overlap: the platform API's caller never touches an app's
workload identity, and an app's workload identity has no bearing on who
can call the platform API.

## 1. Entra ID auth protecting the platform API

Client-credentials flow only. A caller (an MCP-capable agent) obtains a
bearer token directly from Entra ID using its own app registration's
credentials, and presents it to `launchpad-platform-api`. The API
validates the token's signature (via Entra ID's live JWKS), audience,
issuer, and checks the caller's client ID against an explicit allow-list —
never trusting "any token this tenant happens to issue." Full detail,
including the exact one-time `az ad app create` / federated-credential
setup: `launchpad-platform-api/docs/auth.md`.

Interactive user sign-in (a human's own Entra identity authorizing a
request, rather than a shared app credential) is a named fast-follow, not
built in the MVP — this is a genuinely different, 3-legged OAuth flow, not
a small addition to the existing middleware.

## 2. Azure Workload Identity, per app instance

This is the more intricate of the two, because it spans four repos and
has to agree exactly across all of them, or secret-mounting fails
silently. Full detail, including a debugging checklist:
`launchpad-app-infra-template/docs/identity.md`. Summary of the chain:

1. `launchpad-platform-infra//cluster` enables `oidc_issuer_enabled` and
   `workload_identity_enabled` on the AKS cluster, exposing an
   `oidc_issuer_url` output.
2. Each generated app's `<app>-infra` repo (from
   `launchpad-app-infra-template`) creates a **per-app**
   `azurerm_user_assigned_identity`, federated via
   `azurerm_federated_identity_credential` to a specific
   `system:serviceaccount:<namespace>:<app>-sa` subject — not to any
   specific pod, to that exact (namespace, ServiceAccount) pair.
3. The shared chart (`launchpad-platform-infra//chart`) creates a
   `ServiceAccount` named `<release>-sa`, annotated with that identity's
   client ID (via `values.workloadIdentity.clientId`, populated by the
   renderer from the infra repo's Terraform output), and labels every pod
   `azure.workload.identity/use: "true"` — the label that makes AKS's
   workload-identity webhook actually project a token into the pod.
4. At pod startup, the Secrets Store CSI Driver exchanges that projected
   token for a real Azure AD token as the federated identity, and reads
   Key Vault secrets using exactly the RBAC role
   (`Key Vault Secrets User`) that identity was granted — nothing more.

**This was not the original design.** The chart initially authenticated
`SecretProviderClass` via `useVMManagedIdentity` — the cluster's one
shared kubelet identity — which contradicted the documented promise that
each app gets isolated Key Vault access. This was caught and corrected
during this project (see git history / prior conversation for the
specifics) before any instance was actually bootstrapped; it's called out
here because it's exactly the kind of cross-repo inconsistency a handoff
needs to know was already found and fixed once, not something to
rediscover.

## What's explicitly out of scope for identity/security in this POC

- No per-app or per-team ArgoCD `AppProject`s — everything uses the
  `default` ArgoCD project. Fine for one operator and two-to-three demo
  apps; a real multi-team platform would want this scoped tighter.
- The Entra app registration used by generated apps' GitHub Actions
  workflows is granted `Contributor` at the **subscription** level for
  simplicity — a real deployment would scope this to a resource group or
  use a more targeted custom role.
- No secret rotation testing, no Key Vault firewall/network restrictions,
  no Azure Policy. This is a demo cluster, not a hardened one — see
  `launchpad-platform-infra/docs/cluster.md`'s cost/scope note.
