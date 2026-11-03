#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit sudoers posture and common risky patterns without editing policy.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-sudoers-posture" "linux-sudoers-posture-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-sudoers-posture" "linux-sudoers-posture-audit.csv")"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-json)
      OUTPUT_JSON="$2"
      shift 2
      ;;
    --output-csv)
      OUTPUT_CSV="$2"
      shift 2
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_CSV" "$OUTPUT_JSON"
TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

append_row() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" \
    "$(lin_squash_ws "$6")" >> "$TMP_ROWS"
}

inspect_file() {
  local file="$1"
  if [[ ! -r "$file" ]]; then
    append_row "sudoers" "$file" "SKIPPED" "File not readable" "Check permissions or presence of sudoers policy." "$file" "sudoers"
    return 0
  fi

  if lin_command_exists visudo; then
    if visudo -cf "$file" >/dev/null 2>&1; then
      append_row "sudoers" "$file" "OK" "visudo validation passed" "Policy parses cleanly." "visudo -cf" "visudo"
    else
      append_row "sudoers" "$file" "WARNING" "visudo validation failed" "Review syntax and policy fragments." "visudo -cf" "visudo"
    fi
  fi

  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    case "$line" in
      *'NOPASSWD:'*)
        append_row "sudoers" "$file" "WARNING" "$line" "NOPASSWD reduces friction; verify it is intended." "$file" "sudoers"
        ;;
      *'!authenticate'*)
        append_row "sudoers" "$file" "WARNING" "$line" "Authentication bypass should be tightly scoped." "$file" "sudoers"
        ;;
      *'env_keep'*|*'secure_path'*|*'Defaults'*)
        append_row "sudoers" "$file" "INFO" "$line" "Policy default or environment control noted." "$file" "sudoers"
        ;;
      *'ALL=(ALL:ALL) ALL'*|*'ALL ALL'*)
        append_row "sudoers" "$file" "INFO" "$line" "Broad sudo delegation observed." "$file" "sudoers"
        ;;
      *)
        append_row "sudoers" "$file" "INFO" "$line" "Sudoers entry observed." "$file" "sudoers"
        ;;
    esac
  done < <(grep -nE '^[[:space:]]*[^#[:space:]].*' "$file" 2>/dev/null || true)
}

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

inspect_file /etc/sudoers
if [[ -d /etc/sudoers.d ]]; then
  while IFS= read -r sudoers_file; do
    inspect_file "$sudoers_file"
  done < <(find /etc/sudoers.d -maxdepth 1 -type f 2>/dev/null || true)
else
  append_row "sudoers" "/etc/sudoers.d" "SKIPPED" "Directory not present" "No sudoers.d fragments available for inspection." "/etc/sudoers.d" "sudoers"
fi

if lin_command_exists sudo; then
  append_row "tooling" "sudo" "OK" "sudo available for policy enforcement" "Useful for administrative review." "command -v sudo" "sudo"
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

{
  lin_report_header "audit-sudoers-posture" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "warnings": %s,\n' "$WARNING_COUNT"
  printf '    "info": %s,\n' "$INFO_COUNT"
  printf '    "skipped": %s\n' "$SKIPPED_COUNT"
  printf '  },\n'
  printf '  "findings": [\n'
  first=1
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"category":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
      "$(lin_json_escape "$category")" \
      "$(lin_json_escape "$name")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$details")" \
      "$(lin_json_escape "$recommendation")" \
      "$(lin_json_escape "$source")"
  done < "$TMP_ROWS"
  printf '\n  ]\n'
  printf '}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Sudoers posture audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
