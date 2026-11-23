#!/usr/bin/env bash
# ---------------------------------------------------------------------------
# check-log-hygiene.sh
#
# Fails if a GitHub Actions workflow contains a pattern that commonly leaks
# secrets into logs (design: docs/archive/v2-build/09-platform-v2-design.md §5.4).
# Run by .github/workflows/lint-workflows.yml; run it locally too:
#
#   ./scripts/check-log-hygiene.sh [workflow files or dirs ...]
#   (default: .github/workflows)
#
# Rules:
#   1. no `set -x` / `set -o xtrace` (echoes every command, values included)
#   2. no echo/printf of ${{ secrets.* }} (GitHub masks it, but derived values
#      such as base64 or substrings are NOT masked)
#   3. no `terraform output` of a sensitive-looking name to the log
#   4. `az keyvault secret show` must be masked (::add-mask::) in the same step,
#      or captured to a variable/file, never printed straight to the log
# A line ending in `# hygiene: allow` is exempt (say why on that line).
# ---------------------------------------------------------------------------
set -uo pipefail

targets=("$@")
[ ${#targets[@]} -eq 0 ] && targets=(.github/workflows)

mapfile -t files < <(find "${targets[@]}" -type f \( -name '*.yml' -o -name '*.yaml' \) 2>/dev/null | sort)
fail=0
report() { echo "::error file=$1,line=$2::$3"; echo "  $1:$2: $3" >&2; fail=1; }

sensitive='(secret|password|passwd|token|private[_-]?key|api[_-]?key|kube_?config|client_secret)'

for f in "${files[@]}"; do
  n=0
  while IFS= read -r line; do
    n=$((n + 1))
    [[ "$line" =~ \#\ hygiene:\ allow ]] && continue
    code="${line%%#*}" # ignore comments
    if [[ "$code" =~ set[[:space:]]+(-[a-wyz]*x|-o[[:space:]]+xtrace) ]]; then
      report "$f" "$n" "set -x prints every command with its values"
    fi
    if [[ "$code" =~ (echo|printf)[^|]*\$\{\{[[:space:]]*secrets\. ]]; then
      report "$f" "$n" "echo/printf of a secret; pass it via env and never print it"
    fi
    if shopt -s nocasematch; [[ "$code" =~ terraform[[:space:]]+output([[:space:]]+-[a-z]+)*[[:space:]]+[a-z_]*$sensitive ]]; then
      report "$f" "$n" "terraform output of a sensitive-looking value"
    fi
    shopt -u nocasematch
  done <"$f"

  # Rule 4, per run: block. A block is the lines after a `run:` key up to the
  # next step (`- name:`/`- uses:`) at any indentation.
  awk -v f="$f" '
    /^[[:space:]]*-[[:space:]]+(name|uses):/ { flush(); next }
    /run:/ { inrun=1; start=NR; body=""; next }
    inrun { body = body "\n" $0 }
    function flush() {
      if (inrun && body ~ /az keyvault secret show/ && body !~ /::add-mask::/ && body !~ /hygiene: allow/) {
        # allowed when the value is captured, not printed
        if (body !~ /=\$\(az keyvault secret show/ && body !~ /az keyvault secret show[^\n]*>/) {
          printf "%s:%d: az keyvault secret show without ::add-mask:: in the same step\n", f, start
        }
      }
      inrun=0; body=""
    }
    END { flush() }
  ' "$f" | while IFS= read -r msg; do
    file="${msg%%:*}"; rest="${msg#*:}"; line="${rest%%:*}"
    echo "::error file=$file,line=$line::${rest#*: }"; echo "  $msg" >&2
    echo FAIL
  done | grep -q FAIL && fail=1
done

if [ "$fail" -ne 0 ]; then
  echo "Log-hygiene check failed (see above). Fix the step, or mark a reviewed line with '# hygiene: allow <reason>'." >&2
  exit 1
fi
echo "Log-hygiene check passed (${#files[@]} workflow file(s))."
