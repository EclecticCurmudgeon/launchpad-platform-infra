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
  content_type = "client-id" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}

resource "azurerm_key_vault_secret" "orchestrator_client_secret" {
  name         = "orchestrator-azure-client-secret"
  value        = azuread_application_password.orchestrator.value
  key_vault_id = module.platform_keyvault.id
  content_type = "client-secret" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}

# ---------------------------------------------------------------------------
# ArgoCD's launchpad-gitops credential: bootstrap placeholders
#
# argocd.tf's SecretProviderClass mounts these three secrets into
# repo-server via the CSI driver -- and a CSI volume that references a
# Key Vault secret which doesn't exist yet fails to mount at all, which
# stops the pod from ever starting, which is why the very first
# `helm_release.argocd` apply against a brand-new vault times out
# ("context deadline exceeded") waiting on a repo-server that can never
# come up. Nobody can have run scripts/seed-platform-secrets.sh yet at
# that point -- the vault it seeds didn't exist until this same apply.
#
# So Terraform creates these three with placeholder values just to let
# the CSI mount (and therefore the pod, and therefore this Helm release)
# succeed. The url is real and non-secret; username/password are
# deliberately non-functional until scripts/seed-platform-secrets.sh sets
# the real ones. `ignore_changes` is what makes that safe: without it,
# the NEXT `terraform apply` would see the seed script's real values as
# drift from this file's placeholder and stomp them back -- exactly the
# failure mode this project hit once already with admin_enabled on the
# ACR resource (intentional there; would be actively harmful here).
resource "azurerm_key_vault_secret" "argocd_gitops_repo_url" {
  name         = "argocd-gitops-repo-url"
  value        = var.gitops_repo_url
  key_vault_id = module.platform_keyvault.id

  depends_on = [time_sleep.wait_for_ci_kv_rbac]

  lifecycle {
    ignore_changes = [value]
  }
}

resource "azurerm_key_vault_secret" "argocd_gitops_repo_username" {
  name         = "argocd-gitops-repo-username"
  value        = "unset-run-seed-platform-secrets-sh"
  key_vault_id = module.platform_keyvault.id

  depends_on = [time_sleep.wait_for_ci_kv_rbac]

  lifecycle {
    ignore_changes = [value]
  }
}

resource "azurerm_key_vault_secret" "argocd_gitops_repo_password" {
  name         = "argocd-gitops-repo-password"
  value        = "unset-run-seed-platform-secrets-sh"
  key_vault_id = module.platform_keyvault.id

  depends_on = [time_sleep.wait_for_ci_kv_rbac]

  lifecycle {
    ignore_changes = [value]
  }
}

# ---------------------------------------------------------------------------
# launchpad-agent-caller client secret
#
# The caller app (the agent / MCP Inspector side of the Entra
# service-to-service auth to launchpad-platform-api) was created by hand and
# its secret was handed around by hand -- which in practice meant a fresh
# `az ad app credential reset` every time someone needed a token. Terraform
# now adds and rotates one secret on that existing app and writes it to the
# platform Key Vault; scripts/get-caller-token.sh mints a token from it.
# Since Phase 7 the app itself is Terraform-managed too (entra-apps.tf); its
# other secrets, if any, are left alone.
# ---------------------------------------------------------------------------

resource "time_rotating" "agent_caller_secret" {
  rotation_days = 180
}

resource "azuread_application_password" "agent_caller" {
  application_id = azuread_application.agent_caller.id
  display_name   = "terraform-managed"

  rotate_when_changed = {
    rotation = time_rotating.agent_caller_secret.id
  }
}

resource "azurerm_key_vault_secret" "agent_caller_client_id" {
  name         = "agent-caller-client-id"
  value        = azuread_application.agent_caller.client_id
  key_vault_id = module.platform_keyvault.id
  content_type = "client-id" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}

resource "azurerm_key_vault_secret" "agent_caller_client_secret" {
  name         = "agent-caller-client-secret"
  value        = azuread_application_password.agent_caller.value
  key_vault_id = module.platform_keyvault.id
  content_type = "client-secret" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}

# ---------------------------------------------------------------------------
# ArgoCD Entra sign-in (argocd.<base_domain>)
#
# Sign-in is restricted at the Entra level: app_role_assignment_required means
# only assigned users can get a token for ArgoCD at all, and only the operator
# (platform_keyvault_reader_object_id: you) is assigned. ArgoCD then gives
# every signed-in user admin (argocd.tf), which is safe because of that gate.
# Adding a person later = one more azuread_app_role_assignment.
# ---------------------------------------------------------------------------

resource "azuread_application" "argocd" {
  display_name = "${var.prefix}-argocd"
  # Group ids in the ID token: ArgoCD makes launchpad-platform-admins admin.
  group_membership_claims = ["SecurityGroup"]

  web {
    redirect_uris = ["https://argocd.${var.base_domain}/auth/callback"]
  }

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id

    # Delegated sign-in permissions only; users consent to these themselves.
    dynamic "resource_access" {
      for_each = ["openid", "profile", "email", "User.Read"]
      content {
        id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }
}

resource "azuread_service_principal" "argocd" {
  client_id = azuread_application.argocd.client_id
  # With an admins group (P11), membership is the gate: ArgoCD's RBAC gives
  # admin to the operator and the group and nothing to anyone else
  # (argocd.tf); group *assignment* would need Entra ID P1, which this tenant
  # doesn't have. Without the group: per-user assignment, as before.
  app_role_assignment_required = !local.has_admins
}

resource "azuread_app_role_assignment" "argocd_operator" {
  app_role_id         = "00000000-0000-0000-0000-000000000000" # default access
  principal_object_id = var.platform_keyvault_reader_object_id
  resource_object_id  = azuread_service_principal.argocd.object_id
}

resource "time_rotating" "argocd_oidc_secret" {
  rotation_days = 180
}

resource "azuread_application_password" "argocd" {
  application_id = azuread_application.argocd.id
  display_name   = "terraform-managed"

  rotate_when_changed = {
    rotation = time_rotating.argocd_oidc_secret.id
  }
}

resource "azurerm_key_vault_secret" "argocd_oidc_client_secret" {
  name         = "argocd-oidc-client-secret"
  value        = azuread_application_password.argocd.value
  key_vault_id = module.platform_keyvault.id
  content_type = "client-secret" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}
