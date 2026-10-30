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

provider "kubernetes" {
  host                   = azurerm_kubernetes_cluster.this.kube_config.0.host
  client_certificate     = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.client_certificate)
  client_key             = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.client_key)
  cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.cluster_ca_certificate)
}

provider "helm" {
  kubernetes {
    host                   = azurerm_kubernetes_cluster.this.kube_config.0.host
    client_certificate     = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.client_certificate)
    client_key             = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.client_key)
    cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config.0.cluster_ca_certificate)
  }
}

# Token comes from the CLOUDFLARE_API_TOKEN GitHub Actions secret via
# TF_VAR_cloudflare_api_token (apply-cluster.yml). Needs Zone:Read and
# Zone:DNS:Edit on grot.io only. Also handed to cert-manager (edge.tf).
provider "cloudflare" {
  api_token = var.cloudflare_api_token
}
