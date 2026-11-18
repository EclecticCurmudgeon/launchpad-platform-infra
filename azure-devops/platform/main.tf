# ---------------------------------------------------------------------------
# Azure DevOps: platform-wide resources (evolution Phase 3, step A2).
#
# The two variable groups every app pipeline uses (pipelines/README.md,
# "Variable contract"). Per-app resources (pipeline definitions,
# environments, locks, authorizations) are in ../app, one state per app.
# Run by .github/workflows/provision-pipelines.yml (target=platform).
# ---------------------------------------------------------------------------

data "azuredevops_project" "this" {
  name = var.project
}

data "azuredevops_serviceendpoint_azurerm" "azure" {
  project_id            = data.azuredevops_project.this.id
  service_endpoint_name = var.azure_service_connection
}

data "terraform_remote_state" "cluster" {
  backend = "azurerm"
  config = merge(var.cluster_state, {
    key              = "cluster.tfstate"
    use_azuread_auth = true
  })
}

data "azurerm_client_config" "current" {}

data "azuread_application" "app_workflows" {
  display_name = "${var.prefix}-app-workflows"
}

data "azuread_service_principal" "orchestrator" {
  display_name = "${var.prefix}-orchestrator"
}

locals {
  cluster = data.terraform_remote_state.cluster.outputs
  platform_values = {
    ACR_NAME                    = local.cluster.acr_name
    AKS_OIDC_ISSUER_URL         = local.cluster.oidc_issuer_url
    AZURE_CLIENT_ID             = data.azuread_application.app_workflows.client_id
    AZURE_TENANT_ID             = data.azurerm_client_config.current.tenant_id
    AZURE_SUBSCRIPTION_ID       = data.azurerm_client_config.current.subscription_id
    AZURE_SERVICE_CONNECTION_ID = data.azuredevops_serviceendpoint_azurerm.azure.id
    TF_STATE_RG                 = var.app_state.resource_group_name
    TF_STATE_SA                 = var.app_state.storage_account_name
    TF_STATE_CONTAINER          = var.app_state.container_name
    APP_LOCATION                = var.app_location
    # platform-api's identity: granted secrets access on app vaults.
    PLATFORM_API_PRINCIPAL_ID = data.azuread_service_principal.orchestrator.object_id
  }
  # GitHub App keys the templates mint installation tokens with.
  platform_secrets = [
    "gitops-writer-app-id",
    "gitops-writer-private-key",
    "module-reader-app-id",
    "module-reader-private-key",
  ]
}

resource "azuredevops_variable_group" "platform" {
  project_id   = data.azuredevops_project.this.id
  name         = "launchpad-platform"
  description  = "Shared values for Launchpad app pipelines. Managed by Terraform (launchpad-platform-infra/azure-devops/platform)."
  allow_access = false # each app pipeline is authorized explicitly (../app)

  dynamic "variable" {
    for_each = local.platform_values
    content {
      name  = variable.key
      value = variable.value
    }
  }
}

# Linked to the platform vault: Azure DevOps reads the secrets at run time
# through the launchpad-azure service connection (Key Vault Secrets User,
# cluster/keyvault.tf app_workflows_platform_kv_reader).
resource "azuredevops_variable_group" "platform_secrets" {
  project_id   = data.azuredevops_project.this.id
  name         = "launchpad-platform-secrets"
  description  = "GitHub App keys from the platform Key Vault. Managed by Terraform (launchpad-platform-infra/azure-devops/platform)."
  allow_access = false

  key_vault {
    name                = local.cluster.platform_keyvault_name
    service_endpoint_id = data.azuredevops_serviceendpoint_azurerm.azure.id
  }

  dynamic "variable" {
    for_each = toset(local.platform_secrets)
    content {
      name = variable.value
    }
  }
}

# platform-api (identity launchpad-orchestrator) runs app pipelines and reads
# their status and logs (evolution step A5, launchpad-platform-api
# src/azureDevOps). It joins the organization as a project Reader through
# scripts/setup-azure-devops.sh (an organization owner's step, P12); this
# grants it, on every pipeline of the project (folder \), only: view runs,
# queue runs, and "Edit queue build configuration", which Azure DevOps
# requires to pass runtime parameters when queuing (without it: HTTP 500
# TF215106, ledger 67/68; it doesn't allow editing the pipeline). It can't
# edit pipelines, approve checks or touch service connections. Off until that script step has run (the lookup needs the
# identity in the organization).
data "azuredevops_service_principal" "platform_api" {
  count        = var.platform_api_pipeline_access ? 1 : 0
  display_name = "${var.prefix}-orchestrator"
}

resource "azuredevops_build_folder_permissions" "platform_api" {
  count      = var.platform_api_pipeline_access ? 1 : 0
  project_id = data.azuredevops_project.this.id
  path       = "\\"
  principal  = data.azuredevops_service_principal.platform_api[0].descriptor
  permissions = {
    ViewBuilds                               = "Allow"
    QueueBuilds                              = "Allow"
    EditPipelineQueueConfigurationPermission = "Allow"
  }
}
