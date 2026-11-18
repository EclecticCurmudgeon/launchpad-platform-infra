#!/usr/bin/env bash
# install-terraform.sh <version>: installs that Terraform release to
# /usr/local/bin, verified against HashiCorp's published SHA256SUMS
# (GitHub Actions used hashicorp/setup-terraform pinned to the same version).
set -euo pipefail
v="$1"; base="https://releases.hashicorp.com/terraform/$v"; zip="terraform_${v}_linux_amd64.zip"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
curl -fsSL -o "$tmp/$zip" "$base/$zip"
curl -fsSL -o "$tmp/sums" "$base/terraform_${v}_SHA256SUMS"
(cd "$tmp" && grep " $zip\$" sums | sha256sum -c --quiet)
sudo unzip -oq "$tmp/$zip" -d /usr/local/bin terraform
terraform version | sed -n 1p   # not head: it exits early and SIGPIPEs terraform under pipefail (exit 141)
