# ---------------------------------------------------------------------------
# Azure DevOps: one app's pipelines (evolution Phase 3, step A2).
#
# Pipeline definitions point at the thin callers in the app's GitHub repos
# (pipelines/*.yaml, shipped by the app templates); the logic is in
# launchpad-platform-infra/pipelines/templates at a release tag.
# Also: one environment per app environment with an exclusive lock (runs
# on the same environment queue instead of overlapping, like the GitHub
# `concurrency: env-<app>-<env>` groups), and explicit authorization of
# every resource the pipelines use, so no run waits for a manual "Permit".
# Run by .github/workflows/provision-pipelines.yml (target=app).
# ---------------------------------------------------------------------------

data "azuredevops_project" "this" {
  name = var.project
}

data "azuredevops_serviceendpoint_github" "github" {
  project_id            = data.azuredevops_project.this.id
  service_endpoint_name = var.github_service_connection
}

data "azuredevops_serviceendpoint_azurerm" "azure" {
  project_id            = data.azuredevops_project.this.id
  service_endpoint_name = var.azure_service_connection
}

# Created by ../platform.
data "azuredevops_variable_group" "platform" {
  project_id = data.azuredevops_project.this.id
  name       = "launchpad-platform"
}

data "azuredevops_variable_group" "platform_secrets" {
  project_id = data.azuredevops_project.this.id
  name       = "launchpad-platform-secrets"
}

locals {
  # name suffix => repo, caller file. Names are a contract: build-and-deploy
  # queues "<app>-create-environment" by name; platform-api (A5) runs them.
  src_repo   = var.repo_layout == "single" ? var.app_name : "${var.app_name}-src"
  infra_repo = var.repo_layout == "single" ? var.app_name : "${var.app_name}-infra"
  pipelines = {
    build               = { repo = local.src_repo, yml = "pipelines/build.yaml" }
    create-environment  = { repo = local.infra_repo, yml = "pipelines/create-environment.yaml" }
    apply-settings      = { repo = local.infra_repo, yml = "pipelines/apply-settings.yaml" }
    promote             = { repo = local.infra_repo, yml = "pipelines/promote.yaml" }
    destroy-environment = { repo = local.infra_repo, yml = "pipelines/destroy-environment.yaml" }
  }

  # Resources every app pipeline uses: both service connections (the GitHub
  # one also covers the `platform` repository resource) and both groups.
  shared_resources = {
    github           = { type = "endpoint", id = data.azuredevops_serviceendpoint_github.github.id }
    azure            = { type = "endpoint", id = data.azuredevops_serviceendpoint_azurerm.azure.id }
    platform         = { type = "variablegroup", id = tostring(data.azuredevops_variable_group.platform.id) }
    platform_secrets = { type = "variablegroup", id = tostring(data.azuredevops_variable_group.platform_secrets.id) }
  }

  shared_authorizations = merge([
    for p in keys(local.pipelines) : {
      for r, res in local.shared_resources : "${p}/${r}" => merge(res, { pipeline = p })
    }
  ]...)

  # Any of the app's pipelines may deploy to any of its environments.
  environment_authorizations = merge([
    for p in keys(local.pipelines) : {
      for e in var.environments : "${p}/${e}" => { pipeline = p, env = e }
    }
  ]...)
}

resource "azuredevops_build_definition" "app" {
  for_each   = local.pipelines
  project_id = data.azuredevops_project.this.id
  name       = "${var.app_name}-${each.key}"
  path       = "\\${var.app_name}"

  # Triggers come from the YAML (build: main; the others: none).
  ci_trigger {
    use_yaml = true
  }

  repository {
    repo_type             = "GitHub"
    repo_id               = "${var.github_owner}/${each.value.repo}"
    branch_name           = "refs/heads/main"
    yml_path              = each.value.yml
    service_connection_id = data.azuredevops_serviceendpoint_github.github.id
  }

  # Environments exist before the pipelines and outlive them on destroy
  # (Terraform destroys dependents first). Azure DevOps creates any
  # environment a pipeline's YAML names when it is defined or deleted, so
  # deleting environments first brought <app>-ci back (ledger 72; the first
  # fix had this dependency the wrong way round).
  depends_on = [azuredevops_environment.app]
}

resource "azuredevops_environment" "app" {
  for_each    = var.environments
  project_id  = data.azuredevops_project.this.id
  name        = "${var.app_name}-${each.key}"
  description = "${var.app_name} ${each.key}. Managed by Terraform (launchpad-platform-infra/azure-devops/app)."

}

resource "azuredevops_check_exclusive_lock" "app" {
  for_each             = var.environments
  project_id           = data.azuredevops_project.this.id
  target_resource_id   = azuredevops_environment.app[each.key].id
  target_resource_type = "environment"
  timeout              = 1440 # minutes a queued run waits for the lock (1 day)
}

resource "azuredevops_pipeline_authorization" "shared" {
  for_each    = local.shared_authorizations
  project_id  = data.azuredevops_project.this.id
  resource_id = each.value.id
  type        = each.value.type
  pipeline_id = azuredevops_build_definition.app[each.value.pipeline].id
}

resource "azuredevops_pipeline_authorization" "environment" {
  for_each    = local.environment_authorizations
  project_id  = data.azuredevops_project.this.id
  resource_id = azuredevops_environment.app[each.value.env].id
  type        = "environment"
  pipeline_id = azuredevops_build_definition.app[each.value.pipeline].id
}

# <app>-build hands a descriptor change over to <app>-create-environment by
# queuing it with System.AccessToken, i.e. as the project's build service
# account. Without this: "TF215106: Access denied. ... Build Service needs
# Queue builds permissions for build pipeline ...-create-environment" (HTTP
# 500, first live handover). Granted on that one pipeline only.
data "azuredevops_identity_user" "build_service" {
  name = "${var.project} Build Service (${element(split("/", trimsuffix(var.org_service_url, "/")), -1)})"
}

resource "azuredevops_build_definition_permissions" "build_queues_create_environment" {
  project_id          = data.azuredevops_project.this.id
  principal           = data.azuredevops_identity_user.build_service.subject_descriptor
  build_definition_id = azuredevops_build_definition.app["create-environment"].id

  permissions = {
    ViewBuilds  = "Allow"
    QueueBuilds = "Allow"
    # Needed to queue with runtime parameters (env, resources, ...): the next
    # TF215106 once Queue builds was granted.
    EditPipelineQueueConfigurationPermission = "Allow"
  }
}
