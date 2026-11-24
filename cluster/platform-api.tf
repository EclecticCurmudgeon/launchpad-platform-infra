# ---------------------------------------------------------------------------
# launchpad-platform-api, hosted in AKS (Phase 2, docs/archive/v2-build/09-platform-v2-design.md §7)
#
# Ownership split:
#   * Terraform (this file): namespace, ServiceAccount + its workload identity,
#     the ConfigMap of non-secret settings, and the ArgoCD Application.
#     Everything here is either an identity or a value Terraform already knows.
#   * launchpad-gitops/platform/platform-api/: the Deployment, Service and
#     Ingress, with the image tag the platform-api repo's build-deploy.yml
#     commits on every push to main.
#
# Identity: the pod runs as the Terraform-managed launchpad-orchestrator app
# (identity.tf) through a federated credential, so in AKS there is no
# client secret at all: Graph and Key Vault both get tokens via workload
# identity. Secrets (GitHub token, module-reader key) come from Key Vault.
# ---------------------------------------------------------------------------

locals {
  platform_namespace   = "launchpad-platform"
  platform_api_sa      = "platform-api"
  platform_api_host    = "api.${var.base_domain}"
  platform_api_repo    = "launchpad-platform-api"
  github_owner         = "EclecticCurmudgeon"
  github_owner_id      = 32931010   # numeric ids: this account presents ID-based OIDC subjects
  platform_api_repo_id = 1368493652 # (docs/cluster.md "Gotcha: GitHub may present an ID-based subject")
}

resource "kubernetes_namespace_v1" "platform" {
  metadata {
    name = local.platform_namespace
  }

  depends_on = [azurerm_kubernetes_cluster.this]
}

resource "kubernetes_service_account_v1" "platform_api" {
  metadata {
    name      = local.platform_api_sa
    namespace = kubernetes_namespace_v1.platform.metadata[0].name
    annotations = {
      "azure.workload.identity/client-id" = azuread_application.orchestrator.client_id
    }
  }
}

# Lets that ServiceAccount's tokens be exchanged for the orchestrator app's
# Entra tokens (workload identity).
resource "azuread_application_federated_identity_credential" "orchestrator_platform_api" {
  application_id = azuread_application.orchestrator.id
  display_name   = "aks-${local.platform_namespace}-${local.platform_api_sa}"
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = azurerm_kubernetes_cluster.this.oidc_issuer_url
  subject        = "system:serviceaccount:${local.platform_namespace}:${local.platform_api_sa}"
}

# The orchestrator reads its runtime secrets (github-token,
# module-reader-*) from the platform vault.
resource "azurerm_role_assignment" "orchestrator_platform_kv_reader" {
  scope                = module.platform_keyvault.id
  role_definition_name = "Key Vault Secrets User"
  principal_id         = azuread_service_principal.orchestrator.object_id
}

# Every non-secret setting platform-api needs, from values Terraform already
# has. Secret settings (GITHUB_TOKEN, MODULE_READER_*) are deliberately absent:
# platform-api reads them from Key Vault at startup (AZURE_KEY_VAULT_URI).
resource "kubernetes_config_map_v1" "platform_api" {
  metadata {
    name      = "platform-api-config"
    namespace = kubernetes_namespace_v1.platform.metadata[0].name
  }

  data = merge({
    PORT                         = "3000"
    AZURE_KEY_VAULT_URI          = module.platform_keyvault.uri
    GITHUB_OWNER                 = local.github_owner
    SOURCE_TEMPLATE_REPO         = "launchpad-dotnet-app-template"
    INFRA_TEMPLATE_REPO          = "launchpad-app-infra-template"
    GITOPS_REPO                  = "launchpad-gitops"
    ACR_NAME                     = azurerm_container_registry.this.name
    ACR_LOGIN_SERVER             = azurerm_container_registry.this.login_server
    AZURE_TENANT_ID              = data.azurerm_client_config.current.tenant_id
    AZURE_SUBSCRIPTION_ID        = data.azurerm_client_config.current.subscription_id
    AKS_OIDC_ISSUER_URL          = azurerm_kubernetes_cluster.this.oidc_issuer_url
    CHART_VERSION                = var.app_chart_version
    BASE_DOMAIN                  = var.base_domain
    APP_AZURE_CLIENT_ID          = data.azuread_application.app_workflows.client_id
    APP_WORKFLOWS_OBJECT_ID      = data.azuread_application.app_workflows.object_id
    ORCHESTRATOR_AZURE_CLIENT_ID = azuread_application.orchestrator.client_id
    TF_STATE_RG                  = var.app_tf_state_resource_group
    TF_STATE_SA                  = var.app_tf_state_storage_account
    TF_STATE_CONTAINER           = var.app_tf_state_container
    PLATFORM_API_AUDIENCE        = "api://${data.azurerm_client_config.current.tenant_id}/launchpad-platform-api"
    PLATFORM_API_ALLOWED_CLIENTS = azuread_application.agent_caller.client_id
    # Portal users (Phase 5): user tokens from the launchpad-portal app, for
    # these users only (the operator), with scope Platform.Operate (portal.tf).
    PORTAL_CLIENT_ID            = azuread_application.portal.client_id
    PLATFORM_API_ALLOWED_USERS  = var.platform_keyvault_reader_object_id
    PLATFORM_API_ALLOWED_GROUPS = local.admin_group
    # Chat panel (Phase 6, chat.tf). The Anthropic key comes from Key Vault
    # (anthropic-api-key, prerequisite P9); without it chat is off.
    # platform-api's own identity (launchpad-orchestrator's service
    # principal): set on each <app>-infra as PLATFORM_API_PRINCIPAL_ID so
    # environments grant it secret-write access (set_secret, Phase 8).
    ORCHESTRATOR_PRINCIPAL_ID = azuread_service_principal.orchestrator.object_id
    CHAT_MODEL                = var.chat_model
    CHAT_EFFORT               = var.chat_effort
    CHAT_STORAGE_URL          = azurerm_storage_account.chat.primary_blob_endpoint
    CHAT_CONTAINER            = azurerm_storage_container.chat.name
    # Trust the cluster CA for in-cluster Kubernetes API calls (argocd.ts).
    NODE_EXTRA_CA_CERTS = "/var/run/secrets/kubernetes.io/serviceaccount/ca.crt"
    # Repo layout for new apps (evolution Phase 2); scaffold_service's
    # repoLayout input overrides it per app.
    NEW_APP_REPO_LAYOUT = var.new_app_repo_layout
    },
    # Azure DevOps app pipelines (Phase 3, launchpad-platform-api
    # docs/azure-devops.md). platform-api signs in to Azure DevOps as
    # launchpad-orchestrator (workload identity); its access is prerequisite
    # P12 plus azure-devops/platform. Templates and the platform are read at
    # main (PLATFORM_INFRA_REF / TEMPLATE_REF defaults).
    var.azure_devops_org_url == "" ? {} : {
      AZURE_DEVOPS_ORG_URL = var.azure_devops_org_url
      AZURE_DEVOPS_PROJECT = var.azure_devops_project
      NEW_APP_PIPELINES    = var.new_app_pipelines
  })
}

# Live sync/health for get_service_status, and the "healthy before deleting"
# check of update_service confirmRemove (Phase 4b decision U2): platform-api
# reads ArgoCD Application objects, read-only, in the argocd namespace only.
resource "kubernetes_role_v1" "platform_api_argocd_read" {
  metadata {
    name      = "platform-api-read-applications"
    namespace = kubernetes_namespace_v1.argocd.metadata[0].name
  }
  rule {
    api_groups = ["argoproj.io"]
    resources  = ["applications"]
    verbs      = ["get", "list"]
  }
}

resource "kubernetes_role_binding_v1" "platform_api_argocd_read" {
  metadata {
    name      = "platform-api-read-applications"
    namespace = kubernetes_namespace_v1.argocd.metadata[0].name
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "Role"
    name      = kubernetes_role_v1.platform_api_argocd_read.metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.platform_api.metadata[0].name
    namespace = kubernetes_namespace_v1.platform.metadata[0].name
  }
}

# The platform-api repo's build-deploy.yml logs in to Azure as
# launchpad-app-workflows (which already has AcrPush) to build the image.
resource "azuread_application_federated_identity_credential" "app_workflows_platform_api_repo" {
  application_id = data.azuread_application.app_workflows.id
  display_name   = "gh-${local.github_owner}-${local.platform_api_repo}"
  audiences      = ["api://AzureADTokenExchange"]
  issuer         = "https://token.actions.githubusercontent.com"
  subject        = "repo:${local.github_owner}@${local.github_owner_id}/${local.platform_api_repo}@${local.platform_api_repo_id}:ref:refs/heads/main"
}

# The ArgoCD Application that deploys launchpad-gitops/platform/platform-api/.
# Shipped like the App-of-Apps root (argocd.tf): as an extraObjects entry on
# the ArgoCD Helm release, so its CRD exists before it's applied.
locals {
  platform_api_application = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "Application"
    metadata = {
      name      = "platform-api"
      namespace = "argocd"
      labels    = { "app.kubernetes.io/managed-by" = "Helm" }
      # Prune the app's resources if this Application is ever removed.
      finalizers = ["resources-finalizer.argocd.argoproj.io"]
    }
    spec = {
      project = "default"
      source = {
        repoURL        = var.gitops_repo_url
        targetRevision = "main"
        path           = "platform/platform-api"
      }
      destination = {
        server    = "https://kubernetes.default.svc"
        namespace = local.platform_namespace
      }
      syncPolicy = {
        automated = { prune = true, selfHeal = true }
      }
    }
  }
}

output "platform_api_url" {
  value = "https://${local.platform_api_host}"
}

# Live operation view (Phase 7, decision L1): platform-api reads app
# rollouts (pods, their events, deployments, replica sets) in any namespace,
# read-only; no secrets, no writes. Since Phase 8 (decision G1) also the
# containers' recent output (pods/log), for the portal's Logs panel.
resource "kubernetes_cluster_role_v1" "platform_api_rollout_read" {
  metadata {
    name = "platform-api-rollout-read"
  }
  rule {
    api_groups = [""]
    resources  = ["pods", "events"]
    verbs      = ["get", "list", "watch"]
  }
  rule {
    api_groups = [""]
    resources  = ["pods/log"]
    verbs      = ["get"]
  }
  rule {
    api_groups = ["apps"]
    resources  = ["deployments", "replicasets"]
    verbs      = ["get", "list", "watch"]
  }
}

resource "kubernetes_cluster_role_binding_v1" "platform_api_rollout_read" {
  metadata {
    name = "platform-api-rollout-read"
  }
  role_ref {
    api_group = "rbac.authorization.k8s.io"
    kind      = "ClusterRole"
    name      = kubernetes_cluster_role_v1.platform_api_rollout_read.metadata[0].name
  }
  subject {
    kind      = "ServiceAccount"
    name      = kubernetes_service_account_v1.platform_api.metadata[0].name
    namespace = kubernetes_namespace_v1.platform.metadata[0].name
  }
}

# Cost view (Phase 8, decision K1): platform-api reads cost per resource group
# from Azure Cost Management (free to query; read-only, no access to resources).
data "azurerm_subscription" "current" {}

resource "azurerm_role_assignment" "platform_api_cost_reader" {
  scope                = data.azurerm_subscription.current.id
  role_definition_name = "Cost Management Reader"
  principal_id         = azuread_service_principal.orchestrator.object_id
}
