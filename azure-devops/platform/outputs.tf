output "project_id" {
  value = data.azuredevops_project.this.id
}

output "variable_group_ids" {
  value = {
    platform         = azuredevops_variable_group.platform.id
    platform_secrets = azuredevops_variable_group.platform_secrets.id
  }
}
