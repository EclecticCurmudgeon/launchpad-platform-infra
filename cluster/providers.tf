terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 3.100"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 2.29"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 2.13"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 2.47"
    }
    time = {
      source  = "hashicorp/time"
      version = "~> 0.12"
    }
    # DNS for *.launchpad.grot.io (edge.tf). grot.io lives on Cloudflare.
    cloudflare = {
      source  = "cloudflare/cloudflare"
      version = "~> 5.28"
    }
  }

  # Remote state. Local state (the old default) only works when the same
  # machine that ran the last apply runs the next one — that stops being
  # true the moment `apply` can also run from a GitHub Actions runner,
  # which is a fresh ephemeral VM with no .tfstate on it every time.
  # Values are deliberately left blank here and supplied at `terraform
  # init` time via `-backend-config` (see backend.hcl.example locally, or
  # the apply-cluster.yml workflow for CI) so nothing environment-specific
  # is hardcoded into version control.
  backend "azurerm" {}
}

provider "azurerm" {
  features {}
}

# NOTE on apply order: these two providers authenticate using attributes
# computed from azurerm_kubernetes_cluster.this, which doesn't exist until
# the cluster is created. Terraform can usually sequence this correctly in
# a single `terraform apply`, but if you hit a provider-auth error on a
# from-scratch apply, run the two-stage apply documented in docs/cluster.md
# instead: create the cluster first, then apply everything else. The
# apply-cluster.yml GitHub Actions workflow already does this as two
# explicit steps.

# D1 transition, step A (docs/architecture/09-platform-v2-design.md §11):
# with Entra sign-in enabled, the regular kube_config no longer carries a
# client certificate, but kube_admin_config does for as long as local
# accounts stay enabled. So prefer the admin credentials, falling back to the
# regular ones on a cluster without Entra sign-in. Step B replaces this with
# kubelogin (Entra) and disables local accounts.
locals {
  aks_credentials = try(
    azurerm_kubernetes_cluster.this.kube_admin_config[0],
    azurerm_kubernetes_cluster.this.kube_config[0],
  )
}

provider "kubernetes" {
  host                   = local.aks_credentials.host
  client_certificate     = base64decode(local.aks_credentials.client_certificate)
  client_key             = base64decode(local.aks_credentials.client_key)
  cluster_ca_certificate = base64decode(local.aks_credentials.cluster_ca_certificate)
}

provider "helm" {
  kubernetes {
    host                   = local.aks_credentials.host
    client_certificate     = base64decode(local.aks_credentials.client_certificate)
    client_key             = base64decode(local.aks_credentials.client_key)
    cluster_ca_certificate = base64decode(local.aks_credentials.cluster_ca_certificate)
  }
}

# Token comes from the CLOUDFLARE_API_TOKEN GitHub Actions secret via
# TF_VAR_cloudflare_api_token (apply-cluster.yml). Needs Zone:Read and
# Zone:DNS:Edit on grot.io only. Also handed to cert-manager (edge.tf).
provider "cloudflare" {
  api_token = var.cloudflare_api_token
}
