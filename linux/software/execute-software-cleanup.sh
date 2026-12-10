#!/usr/bin/env bash
# Read and validate schemaVersion using the standard-library JSON/CSV adapter.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/../utils/common.sh"
input=()
for arg in "$@"; do
  case "$arg" in --plan-json|--plan-csv|--plan-json=*|--plan-csv=*) input=(supplied); break;; esac
done
if [[ ${#input[@]} -eq 0 ]]; then
  set -- --plan-json "$SPS_OUTPUT_ROOT/plan-software-cleanup/linux-software-cleanup-plan.json" "$@"
fi
exec python3 -I -B "$script_dir/cleanup_plan.py" execute "$@"
