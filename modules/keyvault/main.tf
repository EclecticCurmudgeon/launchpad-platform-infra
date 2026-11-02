resource "random_string" "suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_key_vault" "this" {
  name                       = substr("${var.name}-${random_string.suffix.result}", 0, 24)
  resource_group_name        = var.resource_group_name
  location                   = var.location
  tenant_id                  = var.tenant_id
  sku_name                   = "standard"
  rbac_authorization_enabled = true
  soft_delete_retention_days = 7
}

resource "azurerm_role_assignment" "secrets_user" {
  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = var.principal_id
}

# ---------------------------------------------------------------------------
# Placeholder for the one secret every keyvault app's pod mounts
#
# launchpad-platform-api's renderer (src/gitops/renderer.ts) gives every app
# that declares `keyvault` a SecretProviderClass for `db-connection-string`
# (MVP: one conventionally-named secret). The CSI driver fails the whole
# mount if a referenced secret doesn't exist (pod stuck ContainerCreating,
# FailedMount "SecretNotFound"), so the module creates it with a
# placeholder value -- the same pattern as the platform vault's ArgoCD
# secrets in cluster/identity.tf. ignore_changes keeps Terraform from
# reverting a real value someone sets later.
#
# Writing a secret is a data-plane action, which the deploying identity's
# Contributor role doesn't cover in an RBAC-mode vault, so it gets Key
# Vault Secrets Officer on this vault only, plus a short wait for the
# assignment to propagate.
#
# App vaults only: the platform vault (cluster/keyvault.tf) uses this same
# module, already grants its deployer Secrets Officer itself (a second,
# identical assignment fails with 409 RoleAssignmentExists), and has no use
# for an app secret, so it sets create_app_secret_placeholder = false.
# ---------------------------------------------------------------------------

data "azurerm_client_config" "current" {}

resource "azurerm_role_assignment" "deployer_secrets_officer" {
  count = var.create_app_secret_placeholder ? 1 : 0

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "time_sleep" "wait_for_deployer_rbac" {
  count = var.create_app_secret_placeholder ? 1 : 0

  depends_on      = [azurerm_role_assignment.deployer_secrets_officer]
  create_duration = "30s"
}

resource "azurerm_key_vault_secret" "db_connection_string" {
  count = var.create_app_secret_placeholder ? 1 : 0

  name         = "db-connection-string"
  value        = "placeholder-set-a-real-value"
  key_vault_id = azurerm_key_vault.this.id

  depends_on = [time_sleep.wait_for_deployer_rbac]

  tags = { "launchpad-placeholder" = "true" }

  lifecycle {
    ignore_changes = [value, tags]
  }
}

# ---------------------------------------------------------------------------
# The app's named secrets (Phase 8 item 8.3): descriptor.yaml `secrets` ->
# a placeholder per name, mounted as /mnt/secrets/<name> in the pods. The
# tag marks "not set yet"; set_secret writes the real value as a new version
# without it. Terraform never touches a value or tag after creation.
# ---------------------------------------------------------------------------

resource "azurerm_key_vault_secret" "named" {
  for_each = var.create_app_secret_placeholder ? toset(var.secret_names) : toset([])

  name         = each.value
  value        = "placeholder-set-a-real-value"
  key_vault_id = azurerm_key_vault.this.id
  tags         = { "launchpad-placeholder" = "true" }

  depends_on = [time_sleep.wait_for_deployer_rbac]

  lifecycle {
    ignore_changes = [value, tags]
  }
}

# platform-api writes secret values for you (set_secret, decision S1). It
# never reads them: the portal shows only whether each one is set.
resource "azurerm_role_assignment" "operator_secrets_officer" {
  count = var.create_app_secret_placeholder && var.operator_principal_id != "" ? 1 : 0

  scope                = azurerm_key_vault.this.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = var.operator_principal_id
}
