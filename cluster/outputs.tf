output "resource_group_name" {
  value = azurerm_resource_group.this.name
}

output "aks_cluster_name" {
  value = azurerm_kubernetes_cluster.this.name
}

output "acr_login_server" {
  value = azurerm_container_registry.this.login_server
}

output "acr_name" {
  value = azurerm_container_registry.this.name
}

output "oidc_issuer_url" {
  description = "Pass this to each app's launchpad-app-infra-template as aks_oidc_issuer_url — it's what federates that app's managed identity to its Kubernetes ServiceAccount."
  value       = azurerm_kubernetes_cluster.this.oidc_issuer_url
}

output "kube_config_raw" {
  value     = azurerm_kubernetes_cluster.this.kube_config_raw
  sensitive = true
}

output "platform_keyvault_name" {
  description = "Pass to launchpad-platform-api as AZURE_KEY_VAULT_URI's vault (see docs/secrets.md) and to scripts/seed-platform-secrets.sh."
  value       = module.platform_keyvault.name
}

output "platform_keyvault_uri" {
  description = "Full value for launchpad-platform-api's AZURE_KEY_VAULT_URI."
  value       = module.platform_keyvault.uri
}

output "orchestrator_client_id" {
  description = "Needed once to run `az ad app permission admin-consent --id <this>` after the first apply — see docs/secrets.md."
  value       = azuread_application.orchestrator.client_id
}

output "ingress_ip" {
  description = "Traefik's static public IP; *.launchpad.grot.io points here."
  value       = azurerm_public_ip.ingress.ip_address
}
