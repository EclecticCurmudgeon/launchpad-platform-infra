# tflint configuration (CI: .github/workflows/security.yml).
# The bundled "terraform" ruleset (recommended preset) plus the azurerm
# ruleset, which catches invalid SKUs, sizes and names before a plan does.
config {
  call_module_type = "local"
}

plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "azurerm" {
  enabled = true
  version = "0.33.0"
  source  = "github.com/terraform-linters/tflint-ruleset-azurerm"
}
