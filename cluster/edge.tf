# ---------------------------------------------------------------------------
# Edge: one public entry point for every platform UI and app environment
#
#   *.launchpad.grot.io (Cloudflare, DNS only)
#     -> static public IP (this file)
#     -> Azure Standard LB, NSG allows only var.allowed_cidrs
#     -> Traefik (routes by Host, terminates TLS with one wildcard cert)
#
# The wildcard DNS record and wildcard certificate mean a new hostname needs
# no DNS, certificate or allowlist work: an Ingress is enough. Design:
# docs/archive/v2-build/09-platform-v2-design.md §3.
# ---------------------------------------------------------------------------

locals {
  wildcard_tls_secret = "wildcard-tls"
}

# Static, Terraform-owned IP rather than one Azure assigns to the Service, so
# the DNS record never goes stale if Traefik is reinstalled and the address
# is known at plan time.
resource "azurerm_public_ip" "ingress" {
  name                = "${var.prefix}-ingress-pip"
  resource_group_name = azurerm_resource_group.this.name
  location            = azurerm_resource_group.this.location
  allocation_method   = "Static"
  sku                 = "Standard"
}

# The AKS cloud provider attaches that IP to its load balancer. The IP lives
# in launchpad-rg, outside the cluster's node resource group, so the
# cluster's own identity needs Network Contributor there.
resource "azurerm_role_assignment" "aks_ingress_ip" {
  scope                = azurerm_resource_group.this.id
  role_definition_name = "Network Contributor"
  principal_id         = azurerm_kubernetes_cluster.this.identity[0].principal_id
}

# --- cert-manager: one wildcard certificate via Let's Encrypt DNS-01 -------
#
# DNS-01 (a TXT record via the Cloudflare API) needs no inbound HTTP, so it
# works even though the allowlist blocks Let's Encrypt's validators.

resource "kubernetes_namespace_v1" "cert_manager" {
  metadata {
    name = "cert-manager"
  }

  depends_on = [azurerm_kubernetes_cluster.this]
}

resource "helm_release" "cert_manager" {
  name       = "cert-manager"
  repository = "https://charts.jetstack.io"
  chart      = "cert-manager"
  version    = var.cert_manager_chart_version
  namespace  = kubernetes_namespace_v1.cert_manager.metadata[0].name

  values = [yamlencode({
    crds = { enabled = true }
  })]
}

# The token reaches cert-manager as a Kubernetes Secret written by Terraform
# from a sensitive variable: it is never a Helm value, so it doesn't appear
# in Helm release history.
resource "kubernetes_secret_v1" "cloudflare_api_token" {
  metadata {
    name      = "cloudflare-api-token"
    namespace = kubernetes_namespace_v1.cert_manager.metadata[0].name
  }
  data = {
    api-token = var.cloudflare_api_token
  }
}

# Kept in the platform Key Vault too, so every external secret has one
# inventory location (docs/secrets.md).
resource "azurerm_key_vault_secret" "cloudflare_api_token" {
  name         = "cloudflare-api-token"
  value        = var.cloudflare_api_token
  key_vault_id = module.platform_keyvault.id
  content_type = "api-token" # CKV_AZURE_114; value is Terraform-managed, so a new version repeats it

  depends_on = [time_sleep.wait_for_ci_kv_rbac]
}

resource "kubernetes_namespace_v1" "traefik" {
  metadata {
    name = "traefik"
  }

  depends_on = [azurerm_kubernetes_cluster.this]
}

# ClusterIssuer + wildcard Certificate. A separate local chart, installed
# after cert-manager, because putting these custom resources in the
# cert-manager release itself can fail on first install ("no matches for
# kind ClusterIssuer") before its CRDs are registered.
resource "helm_release" "edge_certificates" {
  name      = "edge-certificates"
  chart     = "${path.module}/charts/edge-certificates"
  namespace = kubernetes_namespace_v1.cert_manager.metadata[0].name

  values = [yamlencode({
    baseDomain      = var.base_domain
    tokenSecretName = kubernetes_secret_v1.cloudflare_api_token.metadata[0].name
    certificate = {
      namespace  = kubernetes_namespace_v1.traefik.metadata[0].name
      secretName = local.wildcard_tls_secret
    }
  })]

  depends_on = [helm_release.cert_manager]
}

# --- Traefik ---------------------------------------------------------------

resource "helm_release" "traefik" {
  name       = "traefik"
  repository = "https://traefik.github.io/charts"
  chart      = "traefik"
  version    = var.traefik_chart_version
  namespace  = kubernetes_namespace_v1.traefik.metadata[0].name

  values = [yamlencode({
    ingressClass = {
      enabled        = true
      isDefaultClass = true
    }
    providers = {
      kubernetesIngress = {
        # Lets Ingress objects report the load balancer address in status.
        publishedService = { enabled = true }
      }
    }
    ports = {
      web = {
        # All plain HTTP is redirected to HTTPS.
        http = {
          redirections = {
            entryPoint = { to = "websecure", scheme = "https", permanent = true }
          }
        }
      }
    }
    # The wildcard certificate is Traefik's default, so no Ingress needs its
    # own tls: block. Until cert-manager has issued it, Traefik serves its
    # self-signed default (expect a browser warning for the first minutes).
    tlsStore = {
      default = {
        defaultCertificate = { secretName = local.wildcard_tls_secret }
      }
    }
    service = {
      annotations = {
        "service.beta.kubernetes.io/azure-pip-name"                     = azurerm_public_ip.ingress.name
        "service.beta.kubernetes.io/azure-load-balancer-resource-group" = azurerm_resource_group.this.name
      }
      spec = {
        # Local keeps the client's real source IP. With Cluster, traffic is
        # SNATed through a node and the allowlist would see node IPs.
        externalTrafficPolicy = "Local"
        # AKS turns this into NSG rules on the load balancer, so traffic from
        # anywhere else never reaches the cluster.
        loadBalancerSourceRanges = var.allowed_cidrs
      }
    }
  })]

  depends_on = [azurerm_role_assignment.aks_ingress_ip]
}

# --- DNS -------------------------------------------------------------------

data "cloudflare_zone" "this" {
  filter = {
    name = var.cloudflare_zone_name
  }
}

# One wildcard record for every platform and app hostname. DNS only (grey
# cloud): traffic goes straight to Traefik, which does TLS and the allowlist.
resource "cloudflare_dns_record" "wildcard" {
  zone_id = data.cloudflare_zone.this.zone_id
  name    = "*.${var.base_domain}"
  type    = "A"
  content = azurerm_public_ip.ingress.ip_address
  ttl     = 300
  proxied = false
  comment = "Launchpad ingress (Terraform: launchpad-platform-infra/cluster/edge.tf)"
}
