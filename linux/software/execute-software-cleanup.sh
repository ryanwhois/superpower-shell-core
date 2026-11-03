#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
PLAN_CSV="$SPS_OUTPUT_ROOT/plan-software-cleanup/linux-software-cleanup-plan.csv"
EXECUTE=false
CONFIRM_TOKEN=""
ACTION_IDS=""

while [[ $# -gt 0 ]]; do
  case "$1" in
    --plan-csv)
      PLAN_CSV="$2"
      shift 2
      ;;
    --execute)
      EXECUTE=true
      shift 1
      ;;
    --confirm-token)
      CONFIRM_TOKEN="$2"
      shift 2
      ;;
    --action-ids)
      ACTION_IDS="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done

if [[ ! -f "$PLAN_CSV" ]]; then
  echo "Plan CSV not found: $PLAN_CSV" >&2
  exit 1
fi

if [[ "$EXECUTE" == true && "$CONFIRM_TOKEN" != "I_UNDERSTAND_THE_RISK" ]]; then
  echo "Execution blocked: pass --confirm-token I_UNDERSTAND_THE_RISK" >&2
  exit 1
fi

RESULTS_JSON="${PLAN_CSV%.csv}.execution-results.json"
TMP_RESULTS="$(mktemp)"
trap 'rm -f "$TMP_RESULTS"' EXIT

contains_id() {
  # Match comma-separated action IDs exactly; empty filter means include all actions.
  local list="$1"
  local id="$2"
  if [[ -z "$list" ]]; then
    return 0
  fi
  IFS=',' read -ra arr <<< "$list"
  for x in "${arr[@]}"; do
    if [[ "$x" == "$id" ]]; then
      return 0
    fi
  done
  return 1
}

{
  read -r _
  while IFS=',' read -r action_id domain name risk action_type command_preview requires_review; do
    # Strip CSV wrapping quotes before command/field handling.
    action_id=${action_id//\"/}
    domain=${domain//\"/}
    name=${name//\"/}
    risk=${risk//\"/}
    action_type=${action_type//\"/}
    command_preview=${command_preview//\"/}
    requires_review=${requires_review//\"/}

    if ! contains_id "$ACTION_IDS" "$action_id"; then
      continue
    fi

    status="Simulated"
    message="Dry-run mode; no changes applied"

    if [[ "$EXECUTE" == true ]]; then
      if [[ "$requires_review" == "true" ]]; then
        status="Skipped"
        message="Action flagged for review"
      else
        if bash -c "$command_preview" >/dev/null 2>&1; then
          status="Success"
          message="Command executed"
        else
          status="Failed"
          message="Command failed"
        fi
      fi
    fi

    printf '%s|%s|%s|%s|%s|%s\n' "$action_id" "$name" "$action_type" "$risk" "$status" "$message" >> "$TMP_RESULTS"
    printf '%s %s %s %s\n' "$action_id" "$action_type" "$status" "$message"
  done
} < "$PLAN_CSV"

GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
{
  echo '{'
  echo '  "schemaVersion": "1.0",'
  echo '  "tool": "execute-software-cleanup",'
  echo "  \"generatedAt\": \"$GENERATED_AT\","
  echo '  "results": ['
  first=1
  while IFS='|' read -r action_id name action_type risk status message; do
    safe_message=${message//\"/\\\"}
    safe_name=${name//\"/\\\"}
    if [[ $first -eq 0 ]]; then
      echo '    ,'
    fi
    first=0
    printf '    {"actionId":"%s","name":"%s","actionType":"%s","risk":"%s","status":"%s","message":"%s"}' \
      "$action_id" "$safe_name" "$action_type" "$risk" "$status" "$safe_message"
    echo
  done < "$TMP_RESULTS"
  echo '  ]'
  echo '}'
} > "$RESULTS_JSON"

echo "Execution results written to $RESULTS_JSON"
