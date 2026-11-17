data "azurerm_client_config" "current" {}

# ---------------------------------------------------------------------------
# Platform Key Vault
#
# Holds launchpad-platform-api's own control-plane secrets (its Microsoft
# Graph client secret, the cross-repo GitHub PAT, ArgoCD's git credential,
# etc.) so none of them have to be hand-pasted into a .env file or
# kubectl-applied Secret ever again -- see docs/secrets.md for the full
# picture of what moved here and why.
#
# This is deliberately separate from the per-app Key Vaults
# launchpad-app-infra-template provisions (modules/keyvault, one per
# generated app instance, read by that app's own pod via its own workload
# identity). This vault belongs to the platform itself, not to any
# generated app.
# ---------------------------------------------------------------------------

module "platform_keyvault" {
  source              = "../modules/keyvault"
  name                = "${var.prefix}-platform-kv"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  tenant_id           = data.azurerm_client_config.current.tenant_id

  # Whoever/whatever runs launchpad-platform-api needs "Key Vault Secrets
  # User" to read these at startup. For now that's a human running it
  # locally via `az login` -- pass their own object id (see the variable's
  # description). Once platform-api is containerized and deployed into
  # this cluster, switch this to its pod's own workload identity instead.
  principal_id = var.platform_keyvault_reader_object_id

  # The app-vault placeholder (db-connection-string) and its deployer
  # Secrets Officer grant don't belong here: the CI identity's grant is
  # ci_platform_kv_secrets_officer below, and a duplicate fails with 409.
  create_app_secret_placeholder = false
}

# Platform admins (the group) read the platform vault too (get-caller-token.sh).
resource "azurerm_role_assignment" "platform_kv_reader_admins" {
  count                = local.has_admins ? 1 : 0
  scope                = module.platform_keyvault.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = local.admin_group
  principal_type       = "Group"
}

# ArgoCD's repo-server also reads from this vault -- its own git
# credential for launchpad-gitops, see argocd.tf -- via the cluster's
# kubelet identity + useVMManagedIdentity.
#
# This is deliberately NOT the pattern used for generated apps' own
# secrets: docs/architecture/05-identity-and-security.md explicitly
# rejects useVMManagedIdentity for those, because sharing the cluster's
# one identity across tenant apps breaks the per-app isolation the whole
# design promises. ArgoCD is shared cluster infrastructure, not a tenant
# workload, so there's no isolation property to break here -- it's the
# same category of thing as the kubelet's AcrPull grant just above in
# main.tf, not a repeat of that earlier mistake.
resource "azurerm_role_assignment" "kubelet_platform_kv_reader" {
  scope                            = module.platform_keyvault.id
  role_definition_name             = "Key Vault Secrets User"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

# The identity actually RUNNING this Terraform (launchpad-cluster-apply,
# via OIDC -- see docs/cluster.md) needs write access too: identity.tf's
# azurerm_key_vault_secret resources create the orchestrator's client
# id/secret, and the vault uses RBAC authorization (modules/keyvault sets
# enable_rbac_authorization = true), so "can log into Azure" alone doesn't
# imply "can write a secret" -- confirmed by a real first-apply 403
# ("Caller is not authorized to perform action ... getSecret").
# "Secrets Officer" (not just "Secrets User") is what allows the
# create/set, not only read.
resource "azurerm_role_assignment" "ci_platform_kv_secrets_officer" {
  scope                = module.platform_keyvault.id
  role_definition_name = "Key Vault Secrets Officer"
  principal_id         = data.azurerm_client_config.current.object_id
}

# Azure RBAC role assignments take a little time to actually propagate --
# without this, the very next resource to use the grant above (in the
# same apply) can still 403 even though the assignment already exists.
# Same category of issue as the AKS/ACR role-assignment sequencing this
# project hit earlier; a short sleep is simpler and more honest here than
# pretending a fixed retry count would always be enough.
resource "time_sleep" "wait_for_ci_kv_rbac" {
  depends_on      = [azurerm_role_assignment.ci_platform_kv_secrets_officer]
  create_duration = "30s"
}

# Azure DevOps pipelines (pipelines/templates/*) run as launchpad-app-workflows
# through the launchpad-azure service connection, and read the GitHub App keys
# (gitops-writer-*, module-reader-*) from this vault via the Key Vault-linked
# variable group launchpad-platform-secrets. Linking and refreshing that
# variable group needs Get + List on secrets: "Key Vault Secrets User".
# The GitHub workflows don't need this (they read the keys from repo secrets).
data "azuread_service_principal" "app_workflows" {
  client_id = data.azuread_application.app_workflows.client_id
}

resource "azurerm_role_assignment" "app_workflows_platform_kv_reader" {
  scope                = module.platform_keyvault.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = data.azuread_service_principal.app_workflows.object_id
  principal_type       = "ServicePrincipal"
}
