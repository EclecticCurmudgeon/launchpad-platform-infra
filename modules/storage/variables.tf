variable "name" {
  description = "Base name for the storage account (module adds a random suffix for global uniqueness)."
  type        = string
}

variable "resource_group_name" {
  type = string
}

variable "location" {
  type = string
}

variable "principal_id" {
  description = "Object ID of the identity (the app's managed identity) that should read/write blobs."
  type        = string
}
