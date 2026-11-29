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
  # rejects the setting outright). launchpad-app-chart is made
  # anonymously readable so ArgoCD's repo-server never needs a registry
  # credential to pull it (argocd.tf). The earlier belief that this was
  # forced by an upstream ArgoCD credentials bug was a misdiagnosis: the
  # real failure was the oci:// scheme in the Application's repoURL, see
  # the ApplicationSet note in argocd.tf. Anonymous pull is kept because
  # it removes a credential to manage and the chart is not sensitive.
  sku = "Standard"
  # STEP 2 OF 2. Azure's ACR update API validates anonymous_pull_enabled
  # against the registry's CURRENT sku, not the target sku in the same
  # request -- so an existing Basic-tier registry can't jump both sku and
  # anonymous_pull_enabled in one apply (confirmed via a real failed
  # apply: "Anonymous pull is not supported for SKU Managed_Basic", even
  # though this config's OWN sku was already "Standard"). Step 1 landed
  # sku=Standard on its own (verified live: `az acr show` reports
  # Standard). A from-scratch registry that's never been Basic wouldn't
  # hit this at all.
  anonymous_pull_enabled = true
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

    # AKS writes these defaults onto the pool the first time it upgrades the
    # nodes (seen after the first Sunday auto-upgrade, 2026-11-29). Stating
    # them keeps Plan Cluster clean instead of trying to remove them
    # (ledger 90). 10% of 2 nodes rounds up to one extra node at a time.
    upgrade_settings {
      max_surge                     = "10%"
      drain_timeout_in_minutes      = 0
      node_soak_duration_in_minutes = 0
    }
  }

  identity {
    type = "SystemAssigned"
  }

  # Upgrades (owner decision 2026-11-25): AKS applies Kubernetes patch
  # releases (1.x.y -> 1.x.z, never a new minor) and refreshes the node OS
  # image by itself, only in the Sunday 06:00-10:00 UTC window. Nodes are
  # replaced one at a time, so pods restart; expect a short blip then.
  # Minor versions (kubernetes_version) are still upgraded by hand.
  automatic_upgrade_channel = "patch"
  node_os_upgrade_channel   = "NodeImage"

  maintenance_window_auto_upgrade {
    frequency   = "Weekly"
    interval    = 1
    day_of_week = "Sunday"
    start_time  = "06:00"
    duration    = 4
    utc_offset  = "+00:00"
  }

  maintenance_window_node_os {
    frequency   = "Weekly"
    interval    = 1
    day_of_week = "Sunday"
    start_time  = "06:00"
    duration    = 4
    utc_offset  = "+00:00"
  }

  # Required since azurerm 5. "Manual" is what the cluster already has (node
  # pools are defined here, not auto-provisioned by AKS), so this states the
  # live value and plans as no change.
  node_provisioning_profile {
    mode = "Manual"
  }

  lifecycle {
    # azurerm 5 fills default_node_pools with "Auto"; the live cluster has it
    # unset (it only matters with node auto-provisioning, which this cluster
    # doesn't use). Ignoring it keeps the upgrade a no-op on AKS (ledger 88).
    ignore_changes = [node_provisioning_profile[0].default_node_pools]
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
  oidc_issuer_enabled       = true
  workload_identity_enabled = true

  # Entra ID sign-in for the Kubernetes API, with Azure RBAC deciding what
  # each identity may do (D1 in docs/archive/v2-build/09-platform-v2-design.md).
  # The API server stays publicly reachable (GitHub runner IPs can't be
  # allowlisted), so authentication is the gate. NOTE: Azure doesn't allow
  # turning Entra integration off again once it's on.
  azure_active_directory_role_based_access_control {
    # (azurerm 4.x: always the managed mode; 3.x needed `managed = true`.)
    azure_rbac_enabled = true
    tenant_id          = data.azurerm_client_config.current.tenant_id
  }

  # No client-certificate (local) accounts: every caller of the Kubernetes
  # API must sign in with Entra. Break-glass if Entra access is ever lost:
  # an Owner runs `az aks update -g launchpad-rg -n launchpad-aks
  # --enable-local-accounts` (an Azure-level call, no cluster access needed);
  # see docs/cluster.md "Kubernetes API access".
  local_account_disabled = true
}

# Let the cluster's own (kubelet) identity pull images from the demo ACR
# without admin credentials or an image pull secret anywhere in a manifest.
resource "azurerm_role_assignment" "aks_acr_pull" {
  scope                            = azurerm_container_registry.this.id
  role_definition_name             = "AcrPull"
  principal_id                     = azurerm_kubernetes_cluster.this.kubelet_identity[0].object_id
  skip_service_principal_aad_check = true
}

# Who may use the Kubernetes API once Entra sign-in is on: the identity that
# runs this Terraform (launchpad-cluster-apply, in CI) and the operator.
resource "azurerm_role_assignment" "aks_rbac_admin_ci" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "azurerm_role_assignment" "aks_rbac_admin_operator" {
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = var.platform_keyvault_reader_object_id
}

resource "azurerm_role_assignment" "aks_rbac_admin_group" {
  count                = local.has_admins ? 1 : 0
  scope                = azurerm_kubernetes_cluster.this.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = local.admin_group
  principal_type       = "Group"
}
