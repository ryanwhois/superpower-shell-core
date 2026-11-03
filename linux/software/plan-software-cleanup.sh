#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
PROGRAM_INVENTORY_JSON="$SPS_OUTPUT_ROOT/invest-installed-programs/linux-program-inventory.json"
UPGRADES_JSON="$SPS_OUTPUT_ROOT/audit-package-upgrades/linux-package-upgrades.json"
OUTPUT_PLAN_JSON="$(lin_output_path "plan-software-cleanup" "linux-software-cleanup-plan.json")"
OUTPUT_PLAN_CSV="$(lin_output_path "plan-software-cleanup" "linux-software-cleanup-plan.csv")"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --program-inventory-json)
      PROGRAM_INVENTORY_JSON="$2"
      shift 2
      ;;
    --upgrades-json)
      UPGRADES_JSON="$2"
      shift 2
      ;;
    --output-plan-json)
      OUTPUT_PLAN_JSON="$2"
      shift 2
      ;;
    --output-plan-csv)
      OUTPUT_PLAN_CSV="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_PLAN_CSV" "$OUTPUT_PLAN_JSON"
TMP_ACTIONS="$(mktemp)"
trap 'rm -f "$TMP_ACTIONS"' EXIT

echo "ActionId,Domain,Name,Risk,ActionType,CommandPreview,RequiresReview" > "$OUTPUT_PLAN_CSV"

next_id=1
add_action() {
  local domain="$1"
  local name="$2"
  local risk="$3"
  local action_type="$4"
  local cmd="$5"
  local review="$6"
  local action_id="LIN-ACT-${next_id}"
  next_id=$((next_id + 1))

  printf '%s|%s|%s|%s|%s|%s|%s\n' "$action_id" "$domain" "$name" "$risk" "$action_type" "$cmd" "$review" >> "$TMP_ACTIONS"
  printf '"%s","%s","%s","%s","%s","%s","%s"\n' "$action_id" "$domain" "$name" "$risk" "$action_type" "$cmd" "$review" >> "$OUTPUT_PLAN_CSV"
}

if command -v dpkg >/dev/null 2>&1; then
  while read -r status pkg _; do
    if [[ "$status" == "rc" && -n "$pkg" ]]; then
      add_action "Package" "$pkg" "Low" "PurgeResidualConfig" "sudo apt purge -y $pkg" "false"
    fi
  done < <(dpkg -l 2>/dev/null | awk '/^rc/{print $1" "$2" "$3}')
fi

if command -v apt >/dev/null 2>&1; then
  while read -r line; do
    [[ -z "$line" || "$line" == Listing* ]] && continue
    pkg=$(echo "$line" | cut -d/ -f1)
    available=$(echo "$line" | awk '{print $2}')
    current=$(echo "$line" | sed -E 's/.*\[upgradable from: ([^]]+)\].*/\1/')

    risk="Low"
    if [[ "$current" =~ ^([0-9]+) && "$available" =~ ^([0-9]+) ]]; then
      if [[ ${BASH_REMATCH[1]} -lt $(echo "$available" | sed -E 's/^([0-9]+).*/\1/') ]]; then
        risk="Medium"
      fi
    fi

    review="false"
    if [[ "$risk" == "Medium" ]]; then
      review="true"
    fi

    add_action "Package" "$pkg" "$risk" "UpgradePackage" "sudo apt install --only-upgrade -y $pkg" "$review"
  done < <(apt list --upgradable 2>/dev/null || true)
fi

if command -v dnf >/dev/null 2>&1; then
  while read -r name version _; do
    [[ -z "$name" || "$name" == Last* || "$name" == Obsoleting* ]] && continue
    base_name=$(echo "$name" | sed -E 's/\.[^.]+$//')
    add_action "Package" "$base_name" "Low" "UpgradePackage" "sudo dnf upgrade -y $base_name" "false"
  done < <(dnf check-update -q 2>/dev/null || true)
fi

TOTAL=$(wc -l < "$TMP_ACTIONS" | tr -d ' ')
HIGH=$(grep -c '|High|' "$TMP_ACTIONS" || true)
MEDIUM=$(grep -c '|Medium|' "$TMP_ACTIONS" || true)
LOW=$(grep -c '|Low|' "$TMP_ACTIONS" || true)
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
HOSTNAME_VALUE="$(hostname)"

{
  echo '{'
  echo '  "schemaVersion": "1.0",'
  echo '  "tool": "plan-software-cleanup",'
  echo "  \"generatedAt\": \"$GENERATED_AT\","
  echo "  \"host\": \"$HOSTNAME_VALUE\","
  echo '  "summary": {'
  echo "    \"totalActions\": $TOTAL,"
  echo "    \"highRiskActions\": $HIGH,"
  echo "    \"mediumRiskActions\": $MEDIUM,"
  echo "    \"lowRiskActions\": $LOW"
  echo '  },'
  echo '  "actions": ['
  first=1
  while IFS='|' read -r action_id domain name risk action_type cmd review; do
    safe_name=${name//"/\\"}
    safe_cmd=${cmd//"/\\"}
    if [[ $first -eq 0 ]]; then
      echo '    ,'
    fi
    first=0
    printf '    {"actionId":"%s","domain":"%s","name":"%s","risk":"%s","actionType":"%s","commandPreview":"%s","requiresReview":%s}' \
      "$action_id" "$domain" "$safe_name" "$risk" "$action_type" "$safe_cmd" "$review"
    echo
  done < "$TMP_ACTIONS"
  echo '  ]'
  echo '}'
} > "$OUTPUT_PLAN_JSON"

echo "Cleanup plan exported to $OUTPUT_PLAN_JSON and $OUTPUT_PLAN_CSV"
