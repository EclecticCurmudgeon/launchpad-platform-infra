#!/usr/bin/env bash
# phase4-cutover-check.sh record|compare <file> [app...]
#
# Evolution Phase 4, G4/G5 (docs/archive/evolution/08-phase4-plan.md). Proves the
# cut-over from the ApplicationSet to the App-of-Apps root restarts nothing.
#
#   record  <file> app...  writes every pod UID (and its ReplicaSet) in the
#                          apps' <app>-* namespaces, plus each Application's
#                          UID, owner and finalizers, to <file>
#   compare <file>         re-reads the same objects and fails if any pod
#                          UID changed or disappeared
#
# Read-only: kubectl get only. Needs kubectl pointed at the cluster.
set -euo pipefail
cmd="${1:?record|compare}"; out="${2:?state file}"; shift 2

snapshot() {
  local app ns
  for app in "$@"; do
    for ns in $(kubectl get ns -o name | sed 's#namespace/##' | grep "^${app}-" || true); do
      kubectl get pods -n "$ns" -o jsonpath='{range .items[*]}pod '"$ns"' {.metadata.name} {.metadata.uid} {.metadata.ownerReferences[0].name}{"\n"}{end}'
      kubectl get application "$ns" -n argocd -o jsonpath='{"app "}{.metadata.name}{" "}{.metadata.uid}{" owner="}{.metadata.ownerReferences[0].kind}{" finalizers="}{.metadata.finalizers}{" "}{.status.sync.status}{"/"}{.status.health.status}{"\n"}' 2>/dev/null || echo "app $ns MISSING"
    done
  done | sort
}

case "$cmd" in
  record)
    [ $# -gt 0 ] || { echo "name at least one app" >&2; exit 2; }
    { echo "# apps: $*"; snapshot "$@"; } > "$out"
    cat "$out" ;;
  compare)
    read -r -a apps <<<"$(sed -n 's/^# apps: //p' "$out")"
    now="$(snapshot "${apps[@]}")"
    echo "$now"
    before_pods="$(grep '^pod ' "$out" | awk '{print $2, $3, $4}' || true)"
    now_pods="$(grep '^pod ' <<<"$now" | awk '{print $2, $3, $4}' || true)"
    if [ "$before_pods" = "$now_pods" ]; then
      echo "OK: $(wc -l <<<"$before_pods") pods, same UIDs"
    else
      echo "CHANGED pods (- before, + now):"; diff <(echo "$before_pods") <(echo "$now_pods") || true
      exit 1
    fi ;;
  *) echo "record|compare" >&2; exit 2 ;;
esac
