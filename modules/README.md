# modules/

Shared Terraform modules (`storage/`, `keyvault/`) called conditionally
from each generated app's `launchpad-app-infra-template` repo, based on
that app's `descriptor.yaml`.

**See [`../docs/modules.md`](../docs/modules.md) for inputs/outputs,
a full calling example, where `principal_id` should come from, and
naming/troubleshooting notes.**
