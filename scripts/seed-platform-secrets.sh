#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# seed-platform-secrets.sh
#
# One-time (or on-rotation) step to get the handful of secret values that
# genuinely originate OUTSIDE Azure — a GitHub PAT, an ArgoCD API token —
# into the platform Key Vault, instead of pasted into a .env file. Every
# value Azure itself can generate (the orchestrator's Graph client secret)
# is already fully Terraform-managed and never touches this script or a
# human's clipboard — see docs/secrets.md.
#
# Run this after `terraform apply` has created the platform Key Vault
# (`terraform output -raw platform_keyvault_name`). You'll need "Key Vault
# Secrets Officer" (or the vault's own set-permission) on the vault to run
# this — being a "Key Vault Secrets User" (what platform-api and ArgoCD
# get) is read-only by design and won't let you write with this script.
#
# Usage:
#   ./scripts/seed-platform-secrets.sh <platform-keyvault-name>
# ---------------------------------------------------------------------------
set -euo pipefail

VAULT_NAME="${1:?Usage: $0 <platform-keyvault-name> (see: terraform output -raw platform_keyvault_name)}"

set_secret() {
  local name="$1" prompt="$2"
  local value
  read -r -s -p "$prompt: " value
  echo
  if [ -z "$value" ]; then
    echo "  (skipped — left blank)"
    return
  fi
  az keyvault secret set --vault-name "$VAULT_NAME" --name "$name" --value "$value" --output none
  echo "  -> stored as '$name' in $VAULT_NAME"
}

echo "Seeding platform Key Vault: $VAULT_NAME"
echo "Leave any prompt blank to skip it (e.g. if you're only rotating one value)."
echo

# A fine-grained GitHub PAT scoped to launchpad-platform-infra only, with
# Contents: Read-only — see docs/auth.md's original setup steps for exactly
# how to mint this one. launchpad-platform-api pushes it into every
# generated <app>-infra repo automatically from here on; you should not
# need to touch it again unless it expires or you regenerate it.
set_secret "platform-infra-read-token" \
  "PLATFORM_INFRA_READ_TOKEN (fine-grained GitHub PAT, Contents:Read-only on launchpad-platform-infra)"

# The token launchpad-platform-api itself uses against the GitHub API to
# create/manage the source, infra, and gitops repos it scaffolds.
set_secret "github-token" \
  "GITHUB_TOKEN (PAT with repo + workflow scopes, used by launchpad-platform-api's own GitHub calls)"

# Optional — only needed if launchpad-platform-api is wired up to call the
# ArgoCD API directly (e.g. to trigger a sync after scaffold_service runs).
set_secret "argocd-auth-token" \
  "ARGOCD_AUTH_TOKEN (optional — from 'argocd account generate-token', blank if unused)"

echo
echo "ArgoCD's own git credential for launchpad-gitops (repoURL/username/password"
echo "for the CSI-sourced Secret in argocd.tf):"
set_secret "argocd-gitops-repo-url" \
  "  repo URL (e.g. https://github.com/<owner>/launchpad-gitops)"
set_secret "argocd-gitops-repo-username" \
  "  username (any non-empty placeholder works for PAT auth, e.g. 'x-access-token')"
set_secret "argocd-gitops-repo-password" \
  "  password (a PAT with read access to launchpad-gitops)"

echo
echo "Done. launchpad-platform-api will pick these up automatically on next"
echo "start (AZURE_KEY_VAULT_URI must be set — see .env.example). ArgoCD's"
echo "repo-server picks up the gitops credential the next time the CSI"
echo "driver's periodic secret rotation polls, or immediately on pod restart:"
echo "  kubectl rollout restart deployment/argocd-repo-server -n argocd"
