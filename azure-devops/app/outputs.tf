output "pipelines" {
  description = "Pipeline name => definition id."
  value       = { for k, d in azuredevops_build_definition.app : d.name => d.id }
}

output "environments" {
  value = sort([for e in azuredevops_environment.app : e.name])
}
