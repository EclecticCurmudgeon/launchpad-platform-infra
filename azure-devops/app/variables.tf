variable "org_service_url" {
  description = "Azure DevOps organization URL."
  type        = string
  default     = "https://dev.azure.com/grot-launchpad"
}

variable "project" {
  description = "Azure DevOps project that runs the app pipelines."
  type        = string
  default     = "grot-launchpad"
}

variable "repo_layout" {
  description = "Where the app's pipeline callers live on GitHub: split = <app>-src (build) and <app>-infra (the rest); single = one repo <app> (evolution Phase 2)."
  type        = string
  default     = "split"
  validation {
    condition     = contains(["split", "single"], var.repo_layout)
    error_message = "repo_layout: split or single."
  }
}

variable "app_name" {
  description = "The app (<app>-src / <app>-infra, or <app> in the single layout, on GitHub)."
  type        = string
  validation {
    condition     = can(regex("^[a-z][a-z0-9-]{1,30}[a-z0-9]$", var.app_name))
    error_message = "app_name: lowercase letters, digits and dashes."
  }
}

variable "environments" {
  description = "The app's environments (ci, qa, ...): each gets an Azure DevOps environment <app>-<env> with an exclusive lock. provision-pipelines.yml derives the list from the app's resource groups plus any env being created."
  type        = set(string)
  default     = ["ci"]
  validation {
    condition     = alltrue([for e in var.environments : can(regex("^[a-z0-9]{2,8}$", e))])
    error_message = "Environment names are 2-8 lowercase letters/digits."
  }
}

variable "github_owner" {
  description = "GitHub owner of the app repos and launchpad-platform-infra."
  type        = string
  default     = "EclecticCurmudgeon"
}

variable "github_service_connection" {
  description = "GitHub service connection (Azure Pipelines GitHub App)."
  type        = string
  default     = "github.com_EclecticCurmudgeon"
}

variable "azure_service_connection" {
  description = "Azure Resource Manager service connection the templates log in with."
  type        = string
  default     = "launchpad-azure"
}
