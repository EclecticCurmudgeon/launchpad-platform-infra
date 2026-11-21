variable "app_name" {
  description = "The application's name, matching descriptor.yaml's `app` field in the paired launchpad-dotnet-app-template-generated repo. Lowercase, starts with a letter, hyphens allowed."
  type        = string

  validation {
    condition     = can(regex("^[a-z][a-z0-9-]*$", var.app_name))
    error_message = "app_name must be lowercase, start with a letter, and contain only letters, digits, and hyphens."
  }
}

variable "env" {
  description = "Environment name (e.g. ci, qa, staging). Every Azure and Kubernetes name below includes it, and Terraform state is per environment (<app>/<env>.tfstate)."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9]{1,7}$", var.env))
    error_message = "env must be 2-8 lowercase letters/digits, starting with a letter (e.g. ci, qa, staging)."
  }
}

variable "location" {
  description = "Azure region for this app's resources."
  type        = string
  default     = "eastus"
}

variable "enabled_resources" {
  description = "Which shared modules from launchpad-platform-infra//modules to provision, from the app's descriptor.yaml (passed by the create-environment workflow). Valid: \"storage\", \"keyvault\", \"sql\", \"servicebus\", \"redis\"."
  type        = list(string)
  default     = []

  validation {
    condition     = alltrue([for r in var.enabled_resources : contains(["storage", "keyvault", "sql", "servicebus", "redis"], r)])
    error_message = "enabled_resources may only contain storage, keyvault, sql, servicebus, redis. Add a new module under launchpad-platform-infra//modules before declaring a new resource type here."
  }
}

variable "aks_oidc_issuer_url" {
  description = "The oidc_issuer_url output from launchpad-platform-infra//cluster. Required so this app's managed identity can be federated to its Kubernetes ServiceAccount for Azure Workload Identity."
  type        = string
}

variable "namespace" {
  description = "Kubernetes namespace this environment deploys into. Defaults to <app>-<env>, matching its ArgoCD Application (launchpad-gitops applications/<app>/<env>/application.yaml, namespace <app>-<env>)."
  type        = string
  default     = null
}

# --- Per-environment sizing (override in environments/<env>.tfvars) ---

variable "servicebus_sku" {
  description = "Service Bus tier: Basic (queues only, the default) or Standard (adds topics)."
  type        = string
  default     = "Basic"
}

variable "redis_sku" {
  description = "Azure Managed Redis SKU (Balanced_B0 is the smallest)."
  type        = string
  default     = "Balanced_B0"
}

variable "redis_high_availability" {
  description = "Redis high availability (doubles the cost; off by default)."
  type        = bool
  default     = false
}

variable "sql_location" {
  description = "Region for the SQL server; null uses the resource group's region. Defaults to centralus because this subscription can't create SQL servers in eastus (ProvisioningDisabled, docs/resources.md)."
  type        = string
  default     = "centralus"
}

variable "sql_auto_pause_delay_in_minutes" {
  description = "Pause the database after this many idle minutes; -1 disables pausing."
  type        = number
  default     = 60
}

variable "secret_names" {
  description = "The app's named secrets (descriptor.yaml `secrets`; passed by the create-environment workflow). Each gets a placeholder in this environment's Key Vault."
  type        = list(string)
  default     = []
}

variable "platform_api_principal_id" {
  description = "Object ID of platform-api's identity (repo variable PLATFORM_API_PRINCIPAL_ID, set by the platform), granted write access to this environment's secrets so values can be set from the portal. Empty = no grant."
  type        = string
  default     = ""
}
