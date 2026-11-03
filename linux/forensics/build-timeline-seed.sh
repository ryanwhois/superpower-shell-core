#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Build a bounded recent-activity seed for timeline analysis.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "build-timeline-seed" "linux-timeline-seed.json")"
OUTPUT_CSV="$(lin_output_path "build-timeline-seed" "linux-timeline-seed.csv")"
LOOKBACK_HOURS=24
MAX_ROWS=150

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
since_spec="$LOOKBACK_HOURS hours ago"

if lin_command_exists journalctl; then
  journalctl --since "$since_spec" --no-pager 2>/dev/null | tail -n "$MAX_ROWS" | while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    append_row "journal" "journalctl" "INFO" "$line" "Use as timeline seed material." "journalctl --since"
  done
else
  append_row "journal" "journalctl" "SKIPPED" "journalctl unavailable" "Journal-based activity was not included." "command -v journalctl"
fi

if lin_command_exists last; then
  last -Faiwx 2>/dev/null | head -n "$MAX_ROWS" | while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    append_row "login" "last" "INFO" "$line" "Correlate interactive sessions with system activity." "last -Faiwx"
  done
else
  append_row "login" "last" "SKIPPED" "last unavailable" "Login history was not included." "command -v last"
fi

if lin_command_exists find; then
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    append_row "file" "$entry" "INFO" "Recent filesystem change" "Review the path in the broader incident timeline." "find"
  done < <(find /etc /var /home "$HOME" -xdev -type f -mmin "-$((LOOKBACK_HOURS * 60))" 2>/dev/null | head -n "$MAX_ROWS" || true)
fi

if lin_command_exists ps; then
  ps -eo lstart,pid,ppid,user,comm,args --sort=lstart 2>/dev/null | tail -n "$MAX_ROWS" | while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    append_row "process" "ps" "INFO" "$line" "Use as process-state context for the timeline." "ps -eo lstart,pid,ppid,user,comm,args"
  done
fi

if lin_command_exists ss; then
  ss -H -tanp 2>/dev/null | head -n "$MAX_ROWS" | while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    append_row "socket" "ss" "INFO" "$line" "Correlate socket state with process activity." "ss -H -tanp"
  done
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

{
  lin_report_header "build-timeline-seed" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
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

lin_log_ok "Timeline seed exported to $OUTPUT_JSON and $OUTPUT_CSV"
