variable "org_service_url" {
  description = "Azure DevOps organization URL."
  type        = string
  default     = "https://dev.azure.com/grot-launchpad"
}

variable "project" {
  description = "Azure DevOps project that runs the app pipelines."
  type        = string
  default     = "grot-launchpad"
}

variable "prefix" {
  description = "Platform name prefix (same as cluster/)."
  type        = string
  default     = "launchpad"
}

variable "azure_service_connection" {
  description = "Azure Resource Manager service connection (workload identity federation, launchpad-app-workflows)."
  type        = string
  default     = "launchpad-azure"
}

# Cluster state (for ACR name, OIDC issuer, platform vault): same account as
# this root's own backend.
variable "cluster_state" {
  description = "Where cluster/ keeps its state: resource_group_name, storage_account_name, container_name."
  type = object({
    resource_group_name  = string
    storage_account_name = string
    container_name       = string
  })
}

variable "app_state" {
  description = "Where the app Terraform keeps its state (TF_STATE_RG/SA/CONTAINER in the pipelines)."
  type = object({
    resource_group_name  = string
    storage_account_name = string
    container_name       = string
  })
}

variable "app_location" {
  description = "Default Azure region for app environments (APP_LOCATION)."
  type        = string
  default     = "eastus"
}

variable "platform_api_pipeline_access" {
  description = "Grant launchpad-orchestrator (platform-api) View/Queue builds on the project's pipelines. Needs it in the organization first (scripts/setup-azure-devops.sh, step 4)."
  type        = bool
  default     = true
}
