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
  scope                             = module.platform_keyvault.id
  role_definition_name              = "Key Vault Secrets User"
  principal_id                      = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check  = true
}
