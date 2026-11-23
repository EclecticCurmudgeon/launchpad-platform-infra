# ---------------------------------------------------------------------------
# Portal sign-in (portal.<base_domain>), Phase 5 (docs/archive/v2-build/13-phase5-plan.md)
#
#   browser -> Traefik -> oauth2-proxy (Entra sign-in, session cookie)
#           -> platform-api (serves /portal, and /mcp with YOUR access token)
#
# oauth2-proxy signs you in to the launchpad-portal app and asks Entra for an
# access token for launchpad-platform-api's Platform.Operate scope, which it
# forwards upstream (X-Forwarded-Access-Token). platform-api validates that
# token like any other and checks it's the operator (PLATFORM_API_ALLOWED_USERS,
# platform-api.tf). Only assigned users can sign in to the portal app at all
# (app_role_assignment_required), and only the operator is assigned, as for
# ArgoCD (identity.tf). The portal is pre-authorized for the scope, so there
# is no consent prompt.
# ---------------------------------------------------------------------------

# The API's own app registration (entra-apps.tf) gets the delegated scope
# users sign in with, and the portal is pre-authorized for it; both are
# separate resources, so the app resource ignores its `api` block.

resource "random_uuid" "platform_operate_scope" {}

resource "azuread_application_permission_scope" "platform_operate" {
  application_id = azuread_application.platform_api.id
  scope_id       = random_uuid.platform_operate_scope.result
  value          = "Platform.Operate"
  type           = "User"

  admin_consent_display_name = "Operate the Launchpad platform"
  admin_consent_description  = "Run Launchpad platform operations (scaffold, environments, promote, decommission) as the signed-in user."
  user_consent_display_name  = "Operate the Launchpad platform"
  user_consent_description   = "Run Launchpad platform operations as you."
}

resource "azuread_application" "portal" {
  display_name = "${var.prefix}-portal"
  # Group ids in the ID token: oauth2-proxy lets in launchpad-platform-admins only.
  group_membership_claims = ["SecurityGroup"]

  web {
    # The portal's root is where Entra returns after Sign out.
    redirect_uris = ["https://portal.${var.base_domain}/oauth2/callback", "https://portal.${var.base_domain}/"]
  }

  required_resource_access {
    resource_app_id = data.azuread_service_principal.msgraph.client_id

    dynamic "resource_access" {
      for_each = ["openid", "profile", "email", "offline_access"]
      content {
        id   = data.azuread_service_principal.msgraph.oauth2_permission_scope_ids[resource_access.value]
        type = "Scope"
      }
    }
  }

  required_resource_access {
    resource_app_id = azuread_application.platform_api.client_id
    resource_access {
      id   = azuread_application_permission_scope.platform_operate.scope_id
      type = "Scope"
    }
  }
}

resource "azuread_application_pre_authorized" "portal" {
  application_id       = azuread_application.platform_api.id
  authorized_client_id = azuread_application.portal.client_id
  permission_ids       = [azuread_application_permission_scope.platform_operate.scope_id]
}

resource "azuread_service_principal" "portal" {
  client_id = azuread_application.portal.client_id
  # With an admins group (P11), membership is the gate (oauth2-proxy
  # allowed_groups and the API's own check); group *assignment* would need
  # Entra ID P1. Without the group: per-user assignment, as before.
  app_role_assignment_required = !local.has_admins
}

resource "azuread_app_role_assignment" "portal_operator" {
  app_role_id         = "00000000-0000-0000-0000-000000000000" # default access
  principal_object_id = var.platform_keyvault_reader_object_id
  resource_object_id  = azuread_service_principal.portal.object_id
}

resource "time_rotating" "portal_oidc_secret" {
  rotation_days = 180
}

resource "azuread_application_password" "portal" {
  application_id = azuread_application.portal.id
  display_name   = "terraform-managed"

  rotate_when_changed = {
    rotation = time_rotating.portal_oidc_secret.id
  }
}

# 32 bytes for oauth2-proxy's AES cookie encryption.
resource "random_password" "portal_cookie_secret" {
  length  = 32
  special = false
}

resource "kubernetes_secret_v1" "oauth2_proxy" {
  metadata {
    name      = "oauth2-proxy"
    namespace = kubernetes_namespace_v1.platform.metadata[0].name
  }
  data = {
    "client-id"     = azuread_application.portal.client_id
    "client-secret" = azuread_application_password.portal.value
    "cookie-secret" = random_password.portal_cookie_secret.result
  }
}

resource "helm_release" "oauth2_proxy" {
  name       = "oauth2-proxy"
  repository = "https://oauth2-proxy.github.io/manifests"
  chart      = "oauth2-proxy"
  version    = var.oauth2_proxy_chart_version
  namespace  = kubernetes_namespace_v1.platform.metadata[0].name

  values = [
    yamlencode({
      config = {
        existingSecret = kubernetes_secret_v1.oauth2_proxy.metadata[0].name
        configFile     = <<-EOT
          provider = "oidc"
          oidc_issuer_url = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/v2.0"
          scope = "openid profile email offline_access api://${data.azurerm_client_config.current.tenant_id}/launchpad-platform-api/Platform.Operate"
          code_challenge_method = "S256"
          redirect_url = "https://portal.${var.base_domain}/oauth2/callback"
          email_domains = ["*"]
          # Entra ID tokens carry no email_verified; the user is the UPN.
          oidc_email_claim = "preferred_username"
          insecure_oidc_allow_unverified_email = true
          # Don't fetch missing claims (groups) from Entra's profile URL with
          # the access token: it's for launchpad-platform-api, not Graph, so
          # the call fails ("Invalid audience") and so does sign-in (ledger
          # 53). Groups aren't used; access is app assignment + the API's
          # user check.
          skip_claims_from_profile_url = true
          # With an admins group: only its members (group ids are in the ID
          # token: the portal app's group_membership_claims).
          oidc_groups_claim = "groups"
          %{if local.has_admins}allowed_groups = ["${local.admin_group}"]%{endif}
          upstreams = ["http://platform-api.${kubernetes_namespace_v1.platform.metadata[0].name}.svc.cluster.local:80"]
          pass_access_token = true
          skip_provider_button = true
          reverse_proxy = true
          cookie_secure = true
          # Sign out goes /oauth2/sign_out?rd=<Entra logout>, so the session
          # ends at Entra too (lets someone else sign in next).
          whitelist_domains = ["login.microsoftonline.com"]
          cookie_refresh = "30m"
          # Stream MCP (server-sent events) responses without buffering.
          flush_interval = "1s"
        EOT
      }
      ingress = {
        enabled   = true
        className = "traefik"
        path      = "/"
        pathType  = "Prefix"
        hosts     = ["portal.${var.base_domain}"]
        annotations = {
          "traefik.ingress.kubernetes.io/router.entrypoints" = "websecure"
          "traefik.ingress.kubernetes.io/router.tls"         = "true"
        }
      }
      resources = {
        requests = { cpu = "10m", memory = "32Mi" }
        limits   = { memory = "128Mi" }
      }
    })
  ]

  depends_on = [azuread_app_role_assignment.portal_operator, azuread_application_pre_authorized.portal]
}
