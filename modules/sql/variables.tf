variable "name" {
  description = "Base name (the module appends \"-sql-<6 random>\" for global uniqueness)."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "database_name" {
  description = "Name of the one database the app uses."
  type        = string
  default     = "app"
}

variable "admin_login_name" {
  description = "Display name recorded for the server's Entra admin (the identity running Terraform)."
  type        = string
  default     = "launchpad-app-workflows"
}

variable "sku_name" {
  description = "Serverless General Purpose, Gen5, max 1 vCore by default."
  type        = string
  default     = "GP_S_Gen5_1"
}

variable "min_capacity" {
  description = "Minimum vCores while running (serverless)."
  type        = number
  default     = 0.5
}

variable "max_size_gb" {
  type    = number
  default = 5
}

variable "auto_pause_delay_in_minutes" {
  description = "Pause after this many idle minutes (then only storage is billed). -1 disables pausing."
  type        = number
  default     = 60
}
