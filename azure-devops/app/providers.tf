terraform {
  required_version = ">= 1.11.0"

  required_providers {
    azuredevops = {
      source  = "microsoft/azuredevops"
      version = "~> 1.16"
    }
  }

  # Same state account and container as cluster/, one key per app
  # (azure-devops/apps/<app>.tfstate), supplied by provision-pipelines.yml.
  backend "azurerm" {}
}

# launchpad-cluster-apply via GitHub OIDC, as in ../platform.
provider "azuredevops" {
  org_service_url = var.org_service_url
}
