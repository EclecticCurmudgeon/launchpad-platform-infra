variable "name" {
  description = "Base name (the module appends \"-sb-<6 random>\")."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "principal_id" {
  description = "Object ID of the environment's managed identity (gets Data Sender + Data Receiver)."
  type        = string
}

variable "sku" {
  description = "Basic (queues only) or Standard (adds topics)."
  type        = string
  default     = "Basic"
  validation {
    condition     = contains(["Basic", "Standard"], var.sku)
    error_message = "sku must be Basic or Standard (Premium is out of scope for the POC)."
  }
}

variable "queue_name" {
  type    = string
  default = "default"
}
