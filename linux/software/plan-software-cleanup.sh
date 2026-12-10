#!/usr/bin/env bash
# Read and validate schemaVersion using the standard-library JSON/CSV adapter.
set -euo pipefail
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
source "$script_dir/../utils/common.sh"
exec python3 -I -B "$script_dir/cleanup_plan.py" plan \
  --program-inventory-json "$SPS_OUTPUT_ROOT/invest-installed-programs/linux-program-inventory.json" \
  --upgrades-json "$SPS_OUTPUT_ROOT/audit-package-upgrades/linux-package-upgrades.json" \
  --output-plan-json "$SPS_OUTPUT_ROOT/plan-software-cleanup/linux-software-cleanup-plan.json" \
  --output-plan-csv "$SPS_OUTPUT_ROOT/plan-software-cleanup/linux-software-cleanup-plan.csv" "$@"
