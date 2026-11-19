#!/usr/bin/env bash
# find-infra-dir.sh <infraPath parameter> <repo checkout dir>
# Sets the pipeline variable INFRA_DIR to where the app's Terraform is:
# the parameter if given, else "infrastructure" when the repo has
# infrastructure/main.tf (single repo layout), else "." (split layout: the
# <app>-infra repo root). Evolution Phase 2.
set -euo pipefail
dir="${1:-}"
if [ -z "$dir" ]; then
  if [ -f "$2/infrastructure/main.tf" ]; then dir=infrastructure; else dir=.; fi
fi
[ -f "$2/$dir/main.tf" ] || { echo "##vso[task.logissue type=error]no main.tf in $dir"; exit 1; }
echo "Terraform folder: $dir"
echo "##vso[task.setvariable variable=INFRA_DIR]$dir"
