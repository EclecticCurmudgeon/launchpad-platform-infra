# Providers azuread/time are declared once, in providers.tf, alongside the
# rest -- Terraform only permits a single required_providers block per
# module (a from-real-first-apply lesson: this used to be its own
# terraform{} block here and failed with "Duplicate required providers
# configuration").
provider "azuread" {}

# ---------------------------------------------------------------------------
# launchpad-orchestrator app registration
#
# The Azure AD application launchpad-platform-api authenticates as when it
# calls Microsoft Graph to create/manage federated credentials for each
# newly-scaffolded app's own registration (see launchpad-platform-api/
# src/azure/federatedCredentials.ts). This used to be created by hand with
# `az ad app create`, made an owner of launchpad-app-workflows by hand, and
# its secret pasted into .env by hand (see docs/auth.md's history section).
# Terraform now owns its whole lifecycle and writes the secret straight
# into the platform Key Vault -- no human ever sees or copies the value.
# ---------------------------------------------------------------------------

data "azuread_service_principal" "msgraph" {
  client_id = "00000003-0000-0000-c000-000000000000"
}

resource "azuread_application" "orchestrator" {
  display_name = "${var.prefix}-orchestrator"

  # Declares the permission this app needs; declaring it does NOT grant
  # it. Someone with Entra permission-grant rights still has to run
  # `az ad app permission admin-consent --id <client_id>` once after the
  # first apply -- see docs/secrets.md. That one step is left manual on
  # purpose: granting a directory-wide Graph permission is a deliberate
  # security gate, not something a CI identity should be able to
  # self-approve.
  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id

    resource_access {
      id   = data.azuread_service_principal.msgraph.app_role_ids["Application.ReadWrite.OwnedBy"]
      type = "Role"
    }
  }
}

resource "azuread_service_principal" "orchestrator" {
  client_id = azuread_application.orchestrator.client_id
}

# Application.ReadWrite.OwnedBy only lets the orchestrator manage apps it
# owns -- this is the owner-of relationship that permission actually
# depends on. launchpad-app-workflows itself is assumed to already exist
# (created per docs/auth.md's original setup); this just looks it up
# rather than trying to (re-)create it.
data "azuread_application" "app_workflows" {
  display_name = "${var.prefix}-app-workflows"
}

resource "azuread_application_owner" "orchestrator_owns_app_workflows" {
  application_id  = data.azuread_application.app_workflows.id
  owner_object_id = azuread_service_principal.orchestrator.object_id
}

# Client secret. Rotated every 180 days by touching time_rotating, which
# forces azuread_application_password to be replaced -- both old and new
# secrets are valid for the overlap of one apply, so nothing needs to
# happen in careful lockstep with platform-api's own restart.
resource "time_rotating" "orchestrator_secret" {
  rotation_days = 180
}

resource "azuread_application_password" "orchestrator" {
  application_id = azuread_application.orchestrator.id

  rotate_when_changed = {
    rotation = time_rotating.orchestrator_secret.id
  }
}

resource "azurerm_key_vault_secret" "orchestrator_client_id" {
  name         = "orchestrator-azure-client-id"
  value        = azuread_application.orchestrator.client_id
  key_vault_id = module.platform_keyvault.id
}

resource "azurerm_key_vault_secret" "orchestrator_client_secret" {
  name         = "orchestrator-azure-client-secret"
  value        = azuread_application_password.orchestrator.value
  key_vault_id = module.platform_keyvault.id
}
