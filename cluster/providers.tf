terraform {
  required_version = ">= 1.5.0"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.14"
    }
    kubernetes = {
      source  = "hashicorp/kubernetes"
      version = "~> 3.5"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.3"
    }
    random = {
      source  = "hashicorp/random"
      version = "~> 3.6"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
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
  # Storage data-plane calls (e.g. the provider's post-create availability
  # check) use Entra instead of account keys, which chat.tf turns off
  # (ledger 54).
  storage_use_azuread = true
}

# NOTE on apply order: these two providers authenticate using attributes
# computed from azurerm_kubernetes_cluster.this, which doesn't exist until
# the cluster is created. Terraform can usually sequence this correctly in
# a single `terraform apply`, but if you hit a provider-auth error on a
# from-scratch apply, run the two-stage apply documented in docs/cluster.md
# instead: create the cluster first, then apply everything else. The
# apply-cluster.yml GitHub Actions workflow already does this as two
# explicit steps.

# Kubernetes API access is Entra-only (D1, docs/archive/v2-build/09-platform-v2-design.md
# §11): kubelogin turns the current `az` session into an Entra token for the
# AKS server application. In CI that session is launchpad-cluster-apply's
# (azure/login with OIDC); locally it's yours. Both hold "Azure Kubernetes
# Service RBAC Cluster Admin" (main.tf). kubelogin must be on PATH: the
# workflows install it with azure/use-kubelogin.
locals {
  # The well-known application id of the AKS-managed Entra server app.
  aks_entra_server_id = "6dae42f8-4368-4678-94ff-3960e28e3630"
  kubelogin_exec = {
    api_version = "client.authentication.k8s.io/v1beta1"
    command     = "kubelogin"
    args        = ["get-token", "--login", "azurecli", "--server-id", local.aks_entra_server_id]
  }
}

provider "kubernetes" {
  host                   = azurerm_kubernetes_cluster.this.kube_config[0].host
  cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)

  exec {
    api_version = local.kubelogin_exec.api_version
    command     = local.kubelogin_exec.command
    args        = local.kubelogin_exec.args
  }
}

provider "helm" {
  kubernetes = {
    host                   = azurerm_kubernetes_cluster.this.kube_config[0].host
    cluster_ca_certificate = base64decode(azurerm_kubernetes_cluster.this.kube_config[0].cluster_ca_certificate)

    exec = {
      api_version = local.kubelogin_exec.api_version
      command     = local.kubelogin_exec.command
      args        = local.kubelogin_exec.args
    }
  }
}

# Token comes from the CLOUDFLARE_API_TOKEN GitHub Actions secret via
# TF_VAR_cloudflare_api_token (apply-cluster.yml). Needs Zone:Read and
# Zone:DNS:Edit on grot.io only. Also handed to cert-manager (edge.tf).
provider "cloudflare" {
  api_token = var.cloudflare_api_token
}
