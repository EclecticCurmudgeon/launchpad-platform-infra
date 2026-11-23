# ---------------------------------------------------------------------------
# Chat conversations (Phase 6, docs/archive/v2-build/14-phase6-plan.md)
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

# Terraform itself checks a new account's blob service after creating it;
# with keys off that check signs in with Entra, so this identity
# (launchpad-cluster-apply) needs blob data access, granted first. It already
# manages role assignments here, so this adds no power it couldn't take.
# Queue too: the provider also reads the account's queue service settings
# through the data plane.
resource "azurerm_role_assignment" "cluster_apply_blob_data" {
  for_each             = toset(["Storage Blob Data Contributor", "Storage Queue Data Contributor"])
  scope                = azurerm_resource_group.this.id
  role_definition_name = each.value
  principal_id         = data.azurerm_client_config.current.object_id
}

resource "time_sleep" "wait_for_cluster_apply_blob_data" {
  depends_on      = [azurerm_role_assignment.cluster_apply_blob_data]
  create_duration = "90s"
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

  # Chat history: deleted blobs and containers recoverable for 7 days
  # (CKV2_AZURE_38).
  blob_properties {
    delete_retention_policy {
      days = 7
    }
    container_delete_retention_policy {
      days = 7
    }
  }

  depends_on = [time_sleep.wait_for_cluster_apply_blob_data]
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
