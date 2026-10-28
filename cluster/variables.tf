variable "prefix" {
  description = "Short name prefix for all resources in this demo (lowercase, no spaces)."
  type        = string
  default     = "launchpad"
}

variable "location" {
  description = "Azure region for the demo cluster."
  type        = string
  default     = "eastus"
}

variable "node_count" {
  description = "Number of nodes in the default AKS node pool. Kept small for demo cost."
  type        = number
  default     = 2
}

variable "node_vm_size" {
  description = "VM size for the default AKS node pool."
  type        = string
  default     = "Standard_B2s"
}

variable "kubernetes_version" {
  description = "AKS Kubernetes version. Leave null to use AKS's current default."
  type        = string
  default     = null
}

variable "argocd_chart_version" {
  description = "Version of the argo/argo-cd Helm chart to install."
  type        = string
  default     = "7.6.12"
}

variable "app_chart_version" {
  description = "Version of launchpad-app-chart (published to ACR under helm/) that the ApplicationSet deploys for every app. Must be a tag that has actually been pushed."
  type        = string
  default     = "0.1.0"
}

variable "platform_keyvault_reader_object_id" {
  description = <<-EOT
    Entra object id of the identity allowed to read the platform Key
    Vault's secrets (see keyvault.tf / docs/secrets.md). For now this is a
    human operator running launchpad-platform-api locally: get your own
    with `az ad signed-in-user show --query id -o tsv`. Once platform-api
    runs in-cluster under its own workload identity, point this at that
    identity's object id instead -- there is no safe default, so this is
    intentionally required rather than optional.
  EOT
  type = string
}

variable "gitops_repo_url" {
  description = "HTTPS clone URL of the launchpad-gitops repo (e.g. https://github.com/<owner>/launchpad-gitops.git) -- not secret, just the repo location. Stored in Key Vault as argocd-gitops-repo-url; see docs/secrets.md."
  type        = string
}
