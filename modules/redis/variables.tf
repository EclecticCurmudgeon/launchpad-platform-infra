variable "name" {
  description = "Base name (the module appends \"-redis-<6 random>\")."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "principal_id" {
  description = "Object ID of the environment's managed identity (gets data access via an access policy)."
  type        = string
}

variable "sku_name" {
  description = "Azure Managed Redis SKU; Balanced_B0 is the smallest (1 GB)."
  type        = string
  default     = "Balanced_B0"
}

variable "high_availability_enabled" {
  description = "Off by default for non-prod (roughly halves the cost)."
  type        = bool
  default     = false
}
