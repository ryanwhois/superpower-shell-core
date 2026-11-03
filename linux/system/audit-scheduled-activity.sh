#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit scheduled activity across timers, cron, and startup hooks.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-scheduled-activity" "linux-scheduled-activity-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-scheduled-activity" "linux-scheduled-activity-audit.csv")"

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

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

if lin_command_exists systemctl; then
  systemctl list-timers --all --no-legend 2>/dev/null | while read -r next left last passed unit activates rest; do
    [[ -z "${unit:-}" ]] && continue
    status="INFO"
    recommendation="Timer observed in scheduled-activity inventory."
    if [[ "$left" == "-" || "$passed" == "-" ]]; then
      status="WARNING"
      recommendation="Timer timing data incomplete or overdue; review as needed."
    fi
    append_row "timer" "$unit" "$status" "next=$next | left=$left | last=$last | passed=$passed" "$recommendation" "systemctl list-timers"
  done
fi

if lin_command_exists crontab; then
  user_cron="$(crontab -l 2>/dev/null || true)"
  if [[ -n "$user_cron" ]]; then
    while IFS= read -r line; do
      [[ -z "$line" || "$line" == \#* ]] && continue
      append_row "cron" "crontab" "INFO" "$line" "User cron entry observed." "crontab -l"
    done <<< "$user_cron"
  fi
fi

for cron_path in /etc/crontab /etc/cron.d/* /var/spool/cron/* /var/spool/cron/crontabs/*; do
  [[ -r "$cron_path" ]] || continue
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    append_row "cron" "$cron_path" "INFO" "$line" "System cron entry observed." "$cron_path"
  done < "$cron_path"
done

for startup_file in /etc/rc.local /etc/profile /etc/profile.d/*.sh "$HOME/.profile" "$HOME/.bashrc" "$HOME/.bash_profile"; do
  [[ -r "$startup_file" ]] || continue
  append_row "startup" "$startup_file" "INFO" "Startup file readable" "Review for shell startup commands or persistence logic." "$startup_file"
done

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"

{
  lin_report_header "audit-scheduled-activity" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "info": %s,\n' "$INFO_COUNT"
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

lin_log_ok "Scheduled activity audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
