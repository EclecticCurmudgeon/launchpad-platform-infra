# ---------------------------------------------------------------------------
# Chat conversations (Phase 6, docs/architecture/14-phase6-plan.md)
#
# platform-api saves each portal chat conversation as one JSON blob,
# chat/users/<user object id>/<conversation id>.json, so you can come back to
# it. Access is Entra-only: shared keys are off, and only platform-api's
# identity (launchpad-orchestrator, workload identity) can read and write the
# container. A lifecycle rule deletes conversations untouched for 30 days
# (owner decision, 2026-10-31).
# ---------------------------------------------------------------------------

resource "random_string" "chat_suffix" {
  length  = 6
  special = false
  upper   = false
}

resource "azurerm_storage_account" "chat" {
  name                            = "${var.prefix}chat${random_string.chat_suffix.result}"
  resource_group_name             = azurerm_resource_group.this.name
  location                        = azurerm_resource_group.this.location
  account_tier                    = "Standard"
  account_replication_type        = "LRS"
  min_tls_version                 = "TLS1_2"
  shared_access_key_enabled       = false
  allow_nested_items_to_be_public = false
}

# storage_account_id: created through Azure Resource Manager, so Terraform
# needs no data-plane access (keys are off).
resource "azurerm_storage_container" "chat" {
  name                  = "chat"
  storage_account_id    = azurerm_storage_account.chat.id
  container_access_type = "private"
}

resource "azurerm_storage_management_policy" "chat" {
  storage_account_id = azurerm_storage_account.chat.id

  rule {
    name    = "delete-idle-conversations"
    enabled = true
    filters {
      blob_types   = ["blockBlob"]
      prefix_match = ["chat/users/"]
    }
    actions {
      base_blob {
        delete_after_days_since_modification_greater_than = var.chat_retention_days
      }
    }
  }
}

resource "azurerm_role_assignment" "platform_api_chat" {
  scope                = azurerm_storage_container.chat.id
  role_definition_name = "Storage Blob Data Contributor"
  principal_id         = azuread_service_principal.orchestrator.object_id
}
