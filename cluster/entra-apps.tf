# ---------------------------------------------------------------------------
# The API's own Entra apps (prerequisite P3, made by hand in 2026-09; managed
# by Terraform since Phase 7, docs/architecture/15-phase7-plan.md):
#
#   launchpad-platform-api   the resource: agents and the portal get tokens
#                            for api://<tenant>/launchpad-platform-api
#   launchpad-agent-caller   the client agents use (client credentials; its
#                            secret is identity.tf's)
#
# The existing apps are imported, not recreated. Terraform owns their names
# and identifier URIs (what a fresh tenant would get); everything else on the
# existing apps (owners, notes, any portal edits) is left as it is. The
# Platform.Operate scope and the portal's pre-authorization are separate
# resources (portal.tf), so `api` is ignored here.
# ---------------------------------------------------------------------------

import {
  to = azuread_application.platform_api
  id = "/applications/b3042e58-3c9f-48a9-bc6a-474cbf48ec89"
}

import {
  to = azuread_application.agent_caller
  id = "/applications/b8f3edb1-936f-4fd8-98e5-44984a86d90a"
}


resource "azuread_application" "platform_api" {
  display_name    = "launchpad-platform-api"
  identifier_uris = ["api://${data.azurerm_client_config.current.tenant_id}/launchpad-platform-api"]
  # Group ids in access tokens for the API: members of
  # launchpad-platform-admins may use it (src/auth/authorize.ts).
  group_membership_claims = ["SecurityGroup"]

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [api, owners, notes, tags, feature_tags, web, single_page_application, public_client, required_resource_access, optional_claims, app_role, description, service_management_reference]
  }
}

resource "azuread_application" "agent_caller" {
  display_name = "${var.prefix}-agent-caller"

  lifecycle {
    prevent_destroy = true
    ignore_changes  = [api, owners, notes, tags, feature_tags, web, single_page_application, public_client, required_resource_access, optional_claims, app_role, group_membership_claims, description, service_management_reference, identifier_uris]
  }
}

# use_existing: adopt the service principal if the tenant already has one
# (it must, since tokens for the API are issued), create it otherwise.
resource "azuread_service_principal" "platform_api" {
  client_id    = azuread_application.platform_api.client_id
  use_existing = true
}

resource "azuread_service_principal" "agent_caller" {
  client_id    = azuread_application.agent_caller.client_id
  use_existing = true
}

# ---------------------------------------------------------------------------
# Platform admins (Phase 8): one Entra security group carries full platform
# access: portal and ArgoCD (admin), the API, AKS cluster admin, platform Key
# Vault read. You create the group once (prerequisite P11: creating groups
# needs a directory permission the CI identity deliberately doesn't have) and
# put its object id in the GitHub variable PLATFORM_ADMINS_GROUP_ID. Then
# adding a person is only group membership (Entra portal, or
# scripts/add-platform-admin.sh), effective at their next sign-in, no apply.
# Until the variable is set nothing changes: per-user assignment stays on.
# The operator keeps direct grants either way (break-glass).
# Process page: docs/processes/platform-admins.md.
# ---------------------------------------------------------------------------

locals {
  admin_group = var.platform_admins_group_id
  has_admins  = var.platform_admins_group_id != ""
}
