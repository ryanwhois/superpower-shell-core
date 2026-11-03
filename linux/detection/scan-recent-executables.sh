#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Scan for recently modified executable or script files in bounded locations.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "scan-recent-executables" "linux-recent-executables.json")"
OUTPUT_CSV="$(lin_output_path "scan-recent-executables" "linux-recent-executables.csv")"
LOOKBACK_HOURS=24
MAX_ROWS=200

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
    --lookback-hours)
      LOOKBACK_HOURS="$2"
      shift 2
      ;;
    --max-rows)
      MAX_ROWS="$2"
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

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"
cutoff_minutes="$((LOOKBACK_HOURS * 60))"

for root in /usr/local/bin /usr/local/sbin /usr/bin /usr/sbin /opt "$HOME"; do
  [[ -d "$root" ]] || continue
  while IFS= read -r path; do
    [[ -z "$path" ]] && continue
    if [[ "$(wc -l < "$TMP_ROWS" | tr -d ' ')" -ge "$MAX_ROWS" ]]; then
      break
    fi
    mode="$(stat -c '%A' "$path" 2>/dev/null || printf '%s' 'unknown')"
    age_line="$(stat -c '%y' "$path" 2>/dev/null || printf '%s' 'unknown')"
    append_row "recent-exec" "$path" "INFO" "mode=$mode" "mtime=$age_line" "find -mmin -$cutoff_minutes"
  done < <(find "$root" -xdev -type f \( -perm /111 -o -name '*.sh' -o -name '*.py' -o -name '*.pl' -o -name '*.rb' \) -mmin "-$cutoff_minutes" 2>/dev/null | head -n "$MAX_ROWS" || true)
done

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"

{
  lin_report_header "scan-recent-executables" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "info": %s\n' "$INFO_COUNT"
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

lin_log_ok "Recent executable scan exported to $OUTPUT_JSON and $OUTPUT_CSV"
