variable "name" {
  description = "Base name for the Key Vault (module adds a random suffix for global uniqueness)."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "tenant_id" {
  type = string
}

variable "principal_id" {
  description = "Object ID of the identity (the app's managed identity) granted read access to secrets."
  type        = string
}

variable "create_app_secret_placeholder" {
  description = "Create the db-connection-string placeholder an app's pod mounts, plus the deployer's Secrets Officer grant needed to write it. True for app vaults (the default, matching v0.1.1); the platform vault sets false."
  type        = bool
  default     = true
}
