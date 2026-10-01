resource "kubernetes_namespace" "argocd" {
  metadata {
    name = "argocd"
  }

  depends_on = [azurerm_kubernetes_cluster.this]
}

# ---------------------------------------------------------------------------
# ArgoCD's own git credential for launchpad-gitops, sourced from Key Vault
#
# This used to be a hand-`kubectl apply`'d Secret (see launchpad-gitops's
# docs/bootstrap.md history). It's now synced from the platform Key Vault
# by the Secrets Store CSI Driver -- the same mechanism generated apps use
# for their own secrets, just pointed at the cluster's kubelet identity
# instead of a per-app workload identity (see keyvault.tf for why that
# distinction is fine here).
#
# The CSI driver only performs the vault->Secret sync while something has
# the SecretProviderClass's volume actually mounted, which is why this is
# wired into repoServer below rather than left standalone.
#
# NOTE for a from-scratch apply: this SecretProviderClass resource needs
# the CRD the AKS key_vault_secrets_provider add-on installs (main.tf) to
# already exist, which it will on any apply after the cluster itself is
# up -- but on a true from-scratch bootstrap this needs its own separate
# apply step, for the same provider chicken-and-egg reason stage 1/stage 2
# already exist (see providers.tf and docs/cluster.md).
# ---------------------------------------------------------------------------

resource "kubernetes_manifest" "argocd_gitops_repo_spc" {
  manifest = {
    apiVersion = "secrets-store.csi.x-k8s.io/v1"
    kind       = "SecretProviderClass"
    metadata = {
      name      = "argocd-gitops-repo"
      namespace = kubernetes_namespace.argocd.metadata[0].name
    }
    spec = {
      provider = "azure"
      parameters = {
        usePodIdentity       = "false"
        useVMManagedIdentity = "true"
        # Real bug, caught from a live FailedMount event: "Multiple user
        # assigned identities exist, please specify the clientId". The
        # parameter name is userAssignedIdentityID -- vmManagedIdentityClientId
        # isn't a real key this provider recognizes, so it was silently
        # ignored and the provider fell back to an unqualified IMDS call,
        # which is ambiguous on a node with more than one user-assigned
        # identity attached (which an AKS node always has at least one of
        # -- the kubelet identity itself). See AKS's own docs: "Access
        # with a user-assigned managed identity" under CSI Secrets Store.
        userAssignedIdentityID = azurerm_kubernetes_cluster.this.kubelet_identity[0].client_id
        keyvaultName              = module.platform_keyvault.name
        tenantId                  = data.azurerm_client_config.current.tenant_id
        # Real bug, caught from a live FailedMount event ("yaml: unmarshal
        # errors..."): this provider's `objects` field is parsed TWICE --
        # the outer YAML's `array` must be a list of STRINGS, each of
        # which is itself a tiny YAML document describing one object. A
        # list of plain maps (what a single yamlencode() naturally
        # produces) fails the outer unmarshal, because the provider's Go
        # struct expects `array: []string`, not `array: []map`. Each
        # element needs its OWN yamlencode() call so it becomes a string.
        objects = yamlencode({
          array = [
            yamlencode({ objectName = "argocd-gitops-repo-url", objectType = "secret" }),
            yamlencode({ objectName = "argocd-gitops-repo-username", objectType = "secret" }),
            yamlencode({ objectName = "argocd-gitops-repo-password", objectType = "secret" }),
          ]
        })
      }
      secretObjects = [
        {
          secretName = "launchpad-gitops-repo"
          type       = "Opaque"
          labels = {
            "argocd.argoproj.io/secret-type" = "repository"
          }
          data = [
            { objectName = "argocd-gitops-repo-url", key = "url" },
            { objectName = "argocd-gitops-repo-username", key = "username" },
            { objectName = "argocd-gitops-repo-password", key = "password" },
          ]
        }
      ]
    }
  }

  # Must exist before this is applied -- the CSI driver mounts by secret
  # NAME, but if the secret object doesn't exist in the vault yet, the
  # mount fails outright (see identity.tf's bootstrap-placeholder note).
  depends_on = [
    kubernetes_namespace.argocd,
    azurerm_key_vault_secret.argocd_gitops_repo_url,
    azurerm_key_vault_secret.argocd_gitops_repo_username,
    azurerm_key_vault_secret.argocd_gitops_repo_password,
  ]
}

resource "helm_release" "argocd" {
  name       = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argo-cd"
  version    = var.argocd_chart_version
  namespace  = kubernetes_namespace.argocd.metadata[0].name

  # MVP: defaults are fine for a demo cluster. Production would pin more of
  # this down explicitly (ingress, RBAC, HA replica counts, resource limits).
  values = [
    yamlencode({
      server = {
        service = {
          type = "ClusterIP" # reach the UI with `kubectl port-forward` for the demo
        }
      }
      # Mounts the SecretProviderClass above so repo-server has the
      # launchpad-gitops git credential available -- this is what makes
      # the launchpad-gitops-repo Secret get created/kept in sync at all
      # (see the CSI note above). repo-server reads the *materialized
      # Secret* (via secretObjects, matched by its ArgoCD label) for git
      # auth, not the mounted files directly -- the mount's only job is to
      # trigger the sync.
      repoServer = {
        volumes = [
          {
            name = "gitops-repo-creds"
            csi = {
              driver   = "secrets-store.csi.k8s.io"
              readOnly = true
              volumeAttributes = {
                secretProviderClass = "argocd-gitops-repo"
              }
            }
          }
        ]
        volumeMounts = [
          {
            name      = "gitops-repo-creds"
            mountPath = "/mnt/secrets-store/gitops-repo-creds"
            readOnly  = true
          }
        ]
      }
    })
  ]

  depends_on = [kubernetes_namespace.argocd, kubernetes_manifest.argocd_gitops_repo_spc]
}
