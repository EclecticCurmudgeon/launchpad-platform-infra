terraform {
  required_version = ">= 1.11.0"

  required_providers {
    azuredevops = {
      source  = "microsoft/azuredevops"
      version = "~> 1.16"
    }
    azuread = {
      source  = "hashicorp/azuread"
      version = "~> 3.10"
    }
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 4.81"
    }
  }

  # Same state account and container as cluster/ (key
  # azure-devops/platform.tfstate), supplied by provision-pipelines.yml.
  backend "azurerm" {}
}

# Authenticates as launchpad-cluster-apply: in CI with GitHub's OIDC token
# (use_oidc; ARM_CLIENT_ID/ARM_TENANT_ID from the workflow). That identity is
# in the organization (Basic) and in Project Administrators (P12).
provider "azuredevops" {
  org_service_url = var.org_service_url
}

provider "azurerm" {
  features {}
  storage_use_azuread = true
}
