# cluster/

Terraform that stands up the demo platform: resource group, AKS cluster,
ACR, the Secrets Store CSI Driver + Key Vault provider, and ArgoCD.

**See [`../docs/cluster.md`](../docs/cluster.md) for prerequisites, the
one-time remote-state bootstrap, the two-stage apply this needs (locally
or via `.github/workflows/apply-cluster.yml`), verification steps, cost
notes, and troubleshooting.**
