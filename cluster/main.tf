resource "azurerm_resource_group" "this" {
  name     = "${var.prefix}-rg"
  location = var.location
}

resource "random_string" "acr_suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_container_registry" "this" {
  name                = "${var.prefix}acr${random_string.acr_suffix.result}"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  # Standard, not Basic: anonymous_pull_enabled requires it (Basic
  # rejects the setting outright). Needed because of a confirmed,
  # currently-unresolved ArgoCD bug where registered OCI registry
  # credentials don't reach the repo-server's helm pull -- rather than
  # fight that, launchpad-app-chart's registry is made anonymously
  # readable so ArgoCD never needs to authenticate to it at all. See
  # launchpad-gitops's docs/bootstrap.md for the full story (five
  # attempts at real OCI auth, all documented, before landing here).
  sku = "Standard"
  # STEP 1 OF 2, live-tested: Azure's ACR update API validates
  # anonymous_pull_enabled against the registry's CURRENT sku, not the
  # target sku in the same request -- so an existing Basic-tier registry
  # can't jump both sku and anonymous_pull_enabled in one apply (confirmed
  # via a real failed apply: "Anonymous pull is not supported for SKU
  # Managed_Basic", even though this config's OWN sku was already
  # "Standard"). Land this apply with sku=Standard first; once that's
  # settled, flip anonymous_pull_enabled to true below and apply again.
  # A from-scratch registry that's never been Basic wouldn't hit this at
  # all -- it's purely a live-upgrade sequencing quirk on this one
  # already-existing resource.
  anonymous_pull_enabled = false
  # Was briefly flipped to true by hand (az acr update --admin-enabled
  # true) while chasing the ArgoCD OCI bug above -- no longer needed now
  # that pulls are anonymous, and applying this file again will correctly
  # drift-correct it back to false.
  admin_enabled = false
}

resource "azurerm_kubernetes_cluster" "this" {
  name                = "${var.prefix}-aks"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  dns_prefix          = "${var.prefix}-aks"
  kubernetes_version  = var.kubernetes_version

  default_node_pool {
    name       = "default"
    node_count = var.node_count
    vm_size    = var.node_vm_size
  }

  identity {
    type = "SystemAssigned"
  }

  # Managed AKS add-on: this alone installs the Secrets Store CSI Driver +
  # the Azure Key Vault provider on the cluster. It's the AKS-native
  # equivalent of the manual Helm install the plan describes, and is what
  # lets the shared chart's SecretProviderClass template actually mount
  # Key Vault secrets later.
  key_vault_secrets_provider {
    secret_rotation_enabled = true
  }

  # Azure Workload Identity: lets each generated app get its OWN
  # user-assigned managed identity (created in launchpad-app-infra-template)
  # federated to its own Kubernetes ServiceAccount, instead of every app
  # sharing the cluster's one kubelet identity for Key Vault access. This is
  # what makes the per-app `principal_id` RBAC grants in modules/keyvault
  # and modules/storage actually mean something.
  oidc_issuer_enabled      = true
  workload_identity_enabled = true
}

# Let the cluster's own (kubelet) identity pull images from the demo ACR
# without admin credentials or an image pull secret anywhere in a manifest.
resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                            = azurerm_container_registry.this.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}
