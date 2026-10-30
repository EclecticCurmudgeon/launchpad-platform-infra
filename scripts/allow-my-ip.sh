#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# allow-my-ip.sh
#
# Lets your current public IP reach *.launchpad.grot.io (ArgoCD, the portal,
# the API, every app env). Detects your IPv4 address, writes it to the
# ALLOWED_CIDRS GitHub Actions variable on launchpad-platform-infra, and
# dispatches the "Update Ingress Allowlist" workflow, which re-applies only
# Traefik's load balancer rules (about a minute).
#
# Usage:
#   ./scripts/allow-my-ip.sh          # replace the list with this IP only
#   ./scripts/allow-my-ip.sh --add    # keep existing entries, add this IP
#   ./scripts/allow-my-ip.sh --show   # print the current list, change nothing
#
# Needs: gh (logged in, with access to the repo), curl, jq.
# ---------------------------------------------------------------------------
set -euo pipefail

REPO="EclecticCurmudgeon/launchpad-platform-infra"
MODE="${1:-replace}"

current="$(gh variable get ALLOWED_CIDRS -R "$REPO" 2>/dev/null || echo '[]')"
if [ "$MODE" = "--show" ]; then
  echo "ALLOWED_CIDRS = $current"
  exit 0
fi

# DNS for *.launchpad.grot.io is A-records only, so browsers connect over
# IPv4; the IPv4 address is the one that must be allowed.
ip="$(curl -4 -fsS https://api.ipify.org)"
if ! [[ "$ip" =~ ^([0-9]{1,3}\.){3}[0-9]{1,3}$ ]]; then
  echo "Could not detect a public IPv4 address (got: '$ip')." >&2
  exit 1
fi

case "$MODE" in
  replace) new="$(jq -cn --arg c "$ip/32" '[$c]')" ;;
  --add)   new="$(jq -c --arg c "$ip/32" '. + [$c] | unique' <<<"$current")" ;;
  *) echo "Unknown option '$MODE' (use --add or --show)." >&2; exit 1 ;;
esac

if [ "$new" = "$current" ]; then
  echo "ALLOWED_CIDRS is already $current; nothing to do."
  exit 0
fi

echo "ALLOWED_CIDRS: $current -> $new"
gh variable set ALLOWED_CIDRS -R "$REPO" --body "$new"
gh workflow run update-allowlist.yml -R "$REPO"
echo "Dispatched 'Update Ingress Allowlist'. Follow it with:"
echo "  gh run watch -R $REPO \$(gh run list -R $REPO -w update-allowlist.yml -L 1 --json databaseId -q '.[0].databaseId')"
