# Platform admins (giving someone access)

> **In one sentence:** add a person to the Entra group
> `launchpad-platform-admins` (and invite their GitHub account) and they
> have the same access to the platform as you.

## Executive summary

Access to Launchpad is one Entra security group. Its members can sign in to
the portal and use every operation, are admins in ArgoCD, are cluster admins
on AKS (`kubectl`), and can read the platform Key Vault (for
`get-caller-token.sh`). Adding someone is a group change, effective at
their next sign-in, with no Terraform run. GitHub isn't part of Entra, so
the script also invites their GitHub account to the platform repos and app
repos, and the platform invites them to every new app's repos. You keep
direct access of your own as well, in case the group is ever
misconfigured. Removing someone: take them out of the group (and the
GitHub repos).

## Workflow

```mermaid
flowchart LR
  S[add-platform-admin.sh] --> G[Entra group launchpad-platform-admins]
  S --> H[GitHub: repo invitations + PLATFORM_GITHUB_COLLABORATORS]
  G -->|groups claim in their tokens| P[portal: oauth2-proxy allowed_groups]
  G --> API[platform-api: allowed group]
  G --> A[ArgoCD: role admin]
  G -->|Azure role assignments| K[AKS cluster admin, platform Key Vault read]
```

## Run it

One time: [prerequisite P11](../prerequisites.md#p11-entra-group-launchpad-platform-admins-phase-8)
(create the group, set `PLATFORM_ADMINS_GROUP_ID`, Plan + Apply Cluster).

Per person (fish; works for guest users by email):

```fish
cd ~/code/launchpad/launchpad-platform-infra
./scripts/add-platform-admin.sh someone@example.com their-github-login
```

Or add them in the Entra portal: Groups → `launchpad-platform-admins` →
Members → Add (then invite their GitHub account separately).

They then sign in at `https://portal.launchpad.grot.io` and
`https://argocd.launchpad.grot.io`. Their IP must be on the allowlist
([ingress allowlist](./ingress-allowlist.md)). For `kubectl`:
[Kubernetes access](./kubernetes-access.md) (guests: `az login --tenant <your tenant id>` first).

## Automated vs manual

Group creation is a one-time manual step (P11). Adding people is the script
or the Entra portal; everything that grants access follows from the group.

## Where things live

| What | Where |
|---|---|
| Grants to the group | `cluster/main.tf` (AKS), `cluster/keyvault.tf` (Key Vault), `cluster/portal.tf` (oauth2-proxy `allowed_groups`), `cluster/argocd.tf` (RBAC), `cluster/platform-api.tf` (`PLATFORM_API_ALLOWED_GROUPS`) |
| Groups in tokens | `group_membership_claims = ["SecurityGroup"]` on the portal, ArgoCD and API apps |
| API check | `launchpad-platform-api/src/auth/authorize.ts` |
| GitHub collaborators | variable `PLATFORM_GITHUB_COLLABORATORS` (read by platform-api when it sets up an app's repos) |

## Troubleshooting

| Symptom | Fix |
|---|---|
| Portal says "this account isn't allowed to use the platform" | Not in the group yet, or signed in before being added: **Sign out** (top right) and in again (tokens carry the group at sign-in). Before the group is wired (P11 + Apply Cluster) only the operator gets through, even if the person can sign in |
| ArgoCD shows nothing | Same: sign out and in; check the group membership |
| `kubectl` Forbidden | Role assignments take a few minutes; guests must `az login --tenant` the platform's tenant |
| Can't push to a repo | Accept the GitHub invitation |
