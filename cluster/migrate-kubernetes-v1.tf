# One-time migration (v0.15.0): the deprecated kubernetes_* resources became
# their kubernetes_*_v1 equivalents. Nothing in the cluster changes; only
# Terraform state moves to the new types.
#
# * Types whose _v1 resource supports moving state (namespace, role,
#   role_binding, cluster_role_binding: kubernetes provider 3.3+, Terraform
#   1.8+) use `moved`.
# * The others (secret, config_map, service_account, cluster_role) don't
#   yet, so the old address is forgotten (`removed`, destroy = false) and the
#   same object is imported at the new one.
#
# The plan shows 7 moves, 6 forgets and 6 imports, 0 to add and 0 to destroy,
# plus 10 one-time in-place updates that change only Terraform state: empty
# metadata labels/annotations -> null on the moved resources, and
# wait_for_service_account_token = true (a provider default) on the imported
# secrets (handoff ledger 89). DELETE THIS FILE after the apply that includes
# it: the import blocks would fail a from-scratch bootstrap, where these
# objects don't exist yet.

moved {
  from = kubernetes_namespace.argocd
  to   = kubernetes_namespace_v1.argocd
}

moved {
  from = kubernetes_namespace.cert_manager
  to   = kubernetes_namespace_v1.cert_manager
}

moved {
  from = kubernetes_namespace.traefik
  to   = kubernetes_namespace_v1.traefik
}

moved {
  from = kubernetes_namespace.platform
  to   = kubernetes_namespace_v1.platform
}

moved {
  from = kubernetes_role.platform_api_argocd_read
  to   = kubernetes_role_v1.platform_api_argocd_read
}

moved {
  from = kubernetes_role_binding.platform_api_argocd_read
  to   = kubernetes_role_binding_v1.platform_api_argocd_read
}

moved {
  from = kubernetes_cluster_role_binding.platform_api_rollout_read
  to   = kubernetes_cluster_role_binding_v1.platform_api_rollout_read
}

removed {
  from = kubernetes_secret.argocd_oidc
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_secret_v1.argocd_oidc
  id = "argocd/argocd-oidc"
}

removed {
  from = kubernetes_secret.cloudflare_api_token
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_secret_v1.cloudflare_api_token
  id = "cert-manager/cloudflare-api-token"
}

removed {
  from = kubernetes_secret.oauth2_proxy
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_secret_v1.oauth2_proxy
  id = "${local.platform_namespace}/oauth2-proxy"
}

removed {
  from = kubernetes_config_map.platform_api
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_config_map_v1.platform_api
  id = "${local.platform_namespace}/platform-api-config"
}

removed {
  from = kubernetes_service_account.platform_api
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_service_account_v1.platform_api
  id = "${local.platform_namespace}/${local.platform_api_sa}"
}

removed {
  from = kubernetes_cluster_role.platform_api_rollout_read
  lifecycle {
    destroy = false
  }
}

import {
  to = kubernetes_cluster_role_v1.platform_api_rollout_read
  id = "platform-api-rollout-read"
}
