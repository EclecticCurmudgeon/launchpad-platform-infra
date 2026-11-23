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

variable "chat_model" {
  description = "Claude model for the portal chat panel (owner decision C1: Sonnet for cost)."
  type        = string
  default     = "claude-sonnet-5"
}

variable "chat_effort" {
  description = "Claude effort level for chat turns: low, medium, high, xhigh or max."
  type        = string
  default     = "medium"
}

variable "chat_retention_days" {
  description = "Saved chat conversations untouched for this many days are deleted (chat.tf)."
  type        = number
  default     = 30
}

variable "oauth2_proxy_chart_version" {
  description = "Version of the oauth2-proxy Helm chart (portal sign-in, portal.tf)."
  type        = string
  default     = "10.7.1"
}

variable "app_chart_version" {
  description = "Version of launchpad-app-chart (published to ACR under helm/) that new app instances get (tools/render-values APP_CHART_VERSION must match) and that platform-api reports. Must be a tag that has actually been pushed."
  type        = string
  default     = "0.4.0"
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
  type        = string
}

variable "gitops_repo_url" {
  description = "HTTPS clone URL of the launchpad-gitops repo (e.g. https://github.com/<owner>/launchpad-gitops.git) -- not secret, just the repo location. Stored in Key Vault as argocd-gitops-repo-url; see docs/secrets.md."
  type        = string
}

# --- Edge: ingress, DNS, TLS (edge.tf) ---

variable "base_domain" {
  description = "DNS name under which every platform and app hostname lives (argocd.<base_domain>, <app>-<env>.<base_domain>). A wildcard record for it is created in Cloudflare."
  type        = string
  default     = "launchpad.grot.io"
}

variable "cloudflare_zone_name" {
  description = "The Cloudflare zone base_domain belongs to."
  type        = string
  default     = "grot.io"
}

variable "cloudflare_api_token" {
  description = "Cloudflare API token with Zone:Read and Zone:DNS:Edit on cloudflare_zone_name. Passed as TF_VAR_cloudflare_api_token from the CLOUDFLARE_API_TOKEN GitHub Actions secret; never put it in a tfvars file."
  type        = string
  sensitive   = true
}

variable "allowed_cidrs" {
  description = "Source CIDRs allowed to reach the ingress (Traefik's load balancer). Passed as TF_VAR_allowed_cidrs from the ALLOWED_CIDRS GitHub Actions variable, e.g. [\"203.0.113.7/32\"]; scripts/allow-my-ip.sh keeps it current."
  type        = list(string)

  # An empty loadBalancerSourceRanges means "allow everyone", so an empty
  # list must be an error, not a silent opening.
  validation {
    condition     = length(var.allowed_cidrs) > 0 && alltrue([for c in var.allowed_cidrs : can(cidrhost(c, 0))])
    error_message = "allowed_cidrs must be a non-empty list of valid CIDRs (e.g. [\"203.0.113.7/32\"])."
  }
}

variable "traefik_chart_version" {
  description = "Version of the traefik/traefik Helm chart."
  type        = string
  default     = "42.1.3"
}

variable "cert_manager_chart_version" {
  description = "Version of the jetstack/cert-manager Helm chart."
  type        = string
  default     = "v1.21.3"
}

variable "argocd_admin_enabled" {
  description = "Whether ArgoCD's built-in 'admin' login is enabled. False since Entra sign-in was confirmed (2026-10-30). Break-glass if SSO ever fails: set true, apply, then `kubectl port-forward svc/argocd-server -n argocd 8080:80`."
  type        = bool
  default     = false
}

# --- platform-api in AKS (platform-api.tf) ---
# Where generated <app>-infra repos keep their Terraform state. Not managed by
# this Terraform (a one-time prerequisite, docs/archive/v1/runbook.md); passed from the
# APP_TF_STATE_* GitHub Actions variables.

variable "app_tf_state_resource_group" {
  description = "Resource group of the storage account holding generated apps' Terraform state."
  type        = string
}

variable "app_tf_state_storage_account" {
  description = "Storage account holding generated apps' Terraform state."
  type        = string
}

variable "app_tf_state_container" {
  description = "Blob container for generated apps' Terraform state."
  type        = string
  default     = "tfstate"
}

variable "platform_admins_group_id" {
  description = "Object id of the Entra security group whose members get full platform access (prerequisite P11; GitHub variable PLATFORM_ADMINS_GROUP_ID). Empty = per-user access for the operator only, as before."
  type        = string
  default     = ""
}

# Azure DevOps app pipelines (evolution Phase 3, A5/A6). platform-api runs
# each app's operations where its pipelines are. new_app_pipelines picks
# where scaffold_service puts NEW apps: "azure-devops" (default, owner's
# choice 2026-11-18) or "github". Switching: docs/processes/app-pipelines-default.md. The organization and
# project match azure-devops/platform and azure-devops/app. Empty
# azure_devops_org_url turns Azure DevOps off in platform-api.
variable "azure_devops_org_url" {
  description = "Azure DevOps organization URL for app pipelines (empty: Azure DevOps off)."
  type        = string
  default     = "https://dev.azure.com/grot-launchpad"
}

variable "azure_devops_project" {
  description = "Azure DevOps project that runs the app pipelines."
  type        = string
  default     = "grot-launchpad"
}

variable "new_app_pipelines" {
  description = "Where scaffold_service puts a new app's pipelines: azure-devops or github."
  type        = string
  default     = "azure-devops"
  validation {
    condition     = contains(["azure-devops", "github"], var.new_app_pipelines)
    error_message = "new_app_pipelines must be azure-devops or github."
  }
}

# The repo layout scaffold_service gives a NEW app that doesn't choose
# (evolution Phase 2): split = <app>-src + <app>-infra (default), single =
# one repo <app> with infrastructure/. Existing apps keep theirs.
variable "new_app_repo_layout" {
  description = "Repo layout for a new app that doesn't choose: split or single."
  type        = string
  default     = "split"
  validation {
    condition     = contains(["split", "single"], var.new_app_repo_layout)
    error_message = "new_app_repo_layout must be split or single."
  }
}
