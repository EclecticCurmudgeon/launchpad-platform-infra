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
        keyvaultName           = module.platform_keyvault.name
        tenantId               = data.azurerm_client_config.current.tenant_id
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

# ---------------------------------------------------------------------------
# The ApplicationSet that turns every launchpad-gitops manifests/<app>/
# folder into an Application
#
# This used to be launchpad-gitops/applicationset.yaml, rendered with sed
# and `kubectl apply`'d by hand as `launchpad-apps` (see launchpad-gitops's
# docs/bootstrap.md). It now ships as an extraObjects entry on the ArgoCD
# Helm release below, so it is applied by apply-cluster.yml like
# everything else. A plain kubernetes_manifest would need the
# ApplicationSet CRD to already exist at plan time, which it doesn't on a
# from-scratch apply (the same chicken-and-egg as the SPC above); Helm
# installs the chart's CRDs before its templates, so extraObjects doesn't
# have that problem.
#
# Helm refuses to adopt an object it didn't create ("invalid ownership
# metadata"), so on a cluster that still has the old hand-applied
# launchpad-apps, apply-cluster.yml deletes it just before stage 2 and Helm
# recreates it here under the same name. That step only fires when the
# existing object is NOT Helm-managed, so it's a one-time migration and a
# no-op on every later run and on a from-scratch cluster. Deleting the
# ApplicationSet cascades to its Applications; the controller recreates
# them from manifests/ on its next reconcile.
#
# Two real gotchas encoded here:
#
#   * The chart source's repoURL has NO oci:// scheme. ArgoCD 2.x only uses
#     OCI mode for a Helm source when the repo has enableOCI set or the
#     repoURL has no scheme (helm.IsHelmOciRepo). With oci:// and no
#     exactly-matching enableOCI repository secret, repo-server falls back
#     to classic HTTP-repo mode, runs `helm pull --repo oci://... <chart>`,
#     and Helm fails with "is not a valid chart repository or cannot be
#     reached: object required" -- which looks like an auth error but
#     isn't. (Repository secrets match the repoURL exactly; only repo-creds
#     templates match by prefix.) No repository secret is needed at all
#     because the registry allows anonymous pull (main.tf).
#
#   * The argo-cd chart passes extraObjects through Helm's `tpl`, so the
#     ApplicationSet's own go-template placeholders must be escaped with
#     backticks or Helm evaluates them first.
# ---------------------------------------------------------------------------

locals {
  launchpad_apps_applicationset = {
    apiVersion = "argoproj.io/v1alpha1"
    kind       = "ApplicationSet"
    metadata = {
      name      = "launchpad-apps"
      namespace = "argocd"
      # Set explicitly (not left to Helm) because apply-cluster.yml's
      # one-time migration step keys off this label to tell the
      # Helm-managed object apart from the old hand-applied one.
      labels = {
        "app.kubernetes.io/managed-by" = "Helm"
      }
    }
    spec = {
      goTemplate        = true
      goTemplateOptions = ["missingkey=error"]
      # Evolution Phase 4, G3 (docs/evolution/08-phase4-plan.md): when this
      # ApplicationSet (or one of its Applications) is deleted, keep the
      # workloads. Needed so that removing it in G5 hands the running apps to
      # the root Application without deleting anything. No effect until then.
      syncPolicy = {
        preserveResourcesOnDeletion = true
      }
      generators = [
        {
          git = {
            repoURL  = var.gitops_repo_url
            revision = "main"
            directories = [
              # One folder per app environment: manifests/<app>/<env>/
              { path = "manifests/*/*" }
            ]
          }
        }
      ]
      template = {
        metadata = {
          # <app>-<env>: path segments are [manifests, <app>, <env>].
          name = "{{`{{index .path.segments 1}}-{{index .path.segments 2}}`}}"
        }
        spec = {
          project = "default"
          sources = [
            # The shared chart, the same chart and version for every
            # instance. Scheme-less repoURL on purpose -- see above.
            {
              repoURL        = "${azurerm_container_registry.this.login_server}/helm"
              chart          = "launchpad-app-chart"
              targetRevision = var.app_chart_version
              helm = {
                valueFiles = [
                  "$values/{{`{{.path.path}}`}}/values.yaml"
                ]
              }
            },
            # launchpad-gitops again, only to supply the values file above
            # via the $values alias (ArgoCD's multi-source pattern).
            {
              repoURL        = var.gitops_repo_url
              targetRevision = "main"
              ref            = "values"
            },
          ]
          destination = {
            server    = "https://kubernetes.default.svc"
            namespace = "{{`{{index .path.segments 1}}-{{index .path.segments 2}}`}}"
          }
          syncPolicy = {
            automated = {
              prune    = true
              selfHeal = true
            }
            syncOptions = ["CreateNamespace=true"]
          }
        }
      }
    }
  }
}

# ArgoCD reads "$argocd-oidc:clientSecret" (configs.cm below) from this
# Secret; the label is what lets ArgoCD resolve it. Written by Terraform from
# the azuread password, so the secret is never a Helm value.
resource "kubernetes_secret" "argocd_oidc" {
  metadata {
    name      = "argocd-oidc"
    namespace = kubernetes_namespace.argocd.metadata[0].name
    labels = {
      "app.kubernetes.io/part-of" = "argocd"
    }
  }
  data = {
    clientSecret = azuread_application_password.argocd.value
  }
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
          type = "ClusterIP"
        }
        # https://argocd.<base_domain> through Traefik (edge.tf), which
        # terminates TLS with the wildcard certificate and enforces the IP
        # allowlist. ArgoCD itself serves plain HTTP behind it
        # (server.insecure below).
        ingress = {
          enabled          = true
          ingressClassName = "traefik"
          hostname         = "argocd.${var.base_domain}"
          annotations = {
            "traefik.ingress.kubernetes.io/router.entrypoints" = "websecure"
            "traefik.ingress.kubernetes.io/router.tls"         = "true"
          }
        }
      }
      configs = {
        params = {
          "server.insecure" = true
        }
        cm = {
          url             = "https://argocd.${var.base_domain}"
          "admin.enabled" = var.argocd_admin_enabled
          # Entra ID sign-in (identity.tf). Only assigned users can sign in.
          "oidc.config" = yamlencode({
            name            = "Entra ID"
            issuer          = "https://login.microsoftonline.com/${data.azurerm_client_config.current.tenant_id}/v2.0"
            clientID        = azuread_application.argocd.client_id
            clientSecret    = "$argocd-oidc:clientSecret"
            requestedScopes = ["openid", "profile", "email"]
          })
        }
        rbac = {
          # Admin: the operator (oid) and, with an admins group (P11), its
          # members (groups claim). With the group, sign-in isn't per-user
          # gated any more, so anyone else gets no access at all.
          "policy.default" = local.has_admins ? "" : "role:readonly"
          "scopes"         = "[groups, oid]"
          "policy.csv"     = join("\n", concat(["g, ${var.platform_keyvault_reader_object_id}, role:admin"], local.has_admins ? ["g, ${local.admin_group}, role:admin"] : []))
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
      extraObjects = [local.launchpad_apps_applicationset, local.platform_api_application]
    })
  ]

  depends_on = [kubernetes_namespace.argocd, kubernetes_manifest.argocd_gitops_repo_spc, kubernetes_secret.argocd_oidc]
}
