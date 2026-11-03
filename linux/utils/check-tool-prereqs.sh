#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
# Check whether required Linux command-line tools are available.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "check-tool-prereqs" "linux-tool-prereqs.json")"
OUTPUT_CSV="$(lin_output_path "check-tool-prereqs" "linux-tool-prereqs.csv")"
REQUIRED=()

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
    --require)
      REQUIRED+=("$2")
      shift 2
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_CSV" "$OUTPUT_JSON"
if [[ ${#REQUIRED[@]} -eq 0 ]]; then
  REQUIRED=(bash jq ss ip find)
fi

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

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

for tool in "${REQUIRED[@]}"; do
  if lin_command_exists "$tool"; then
    append_row "prereq" "$tool" "OK" "Tool available on PATH" "No action required." "command -v $tool"
  else
    append_row "prereq" "$tool" "WARNING" "Tool missing" "Install the prerequisite before running dependent scripts." "command -v $tool"
  fi
done

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"

{
  lin_report_header "check-tool-prereqs" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "ok": %s,\n' "$OK_COUNT"
  printf '    "warnings": %s\n' "$WARNING_COUNT"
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
  printf '\n  ]\n}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Tool prerequisite check exported to $OUTPUT_JSON and $OUTPUT_CSV"
