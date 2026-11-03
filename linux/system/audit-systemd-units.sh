#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit systemd units for state, masking, and potentially risky exposure.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-systemd-units" "linux-systemd-units-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-systemd-units" "linux-systemd-units-audit.csv")"
MAX_UNITS=100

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
    --max-units)
      MAX_UNITS="$2"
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
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" \
    "$(lin_squash_ws "$6")" \
    "$(lin_squash_ws "$7")" >> "$TMP_ROWS"
}

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

if lin_command_exists systemctl; then
  systemctl list-unit-files --type=service --type=socket --type=timer --no-legend 2>/dev/null | head -n "$MAX_UNITS" | while read -r unit state preset; do
    [[ -z "${unit:-}" ]] && continue
    status="INFO"
    recommendation="Unit observed in unit-file inventory."
    if [[ "$state" == "masked" ]]; then
      status="WARNING"
      recommendation="Masked units are often intentional, but review if unexpected."
    elif [[ "$state" == "enabled" ]]; then
      status="OK"
      recommendation="Enabled unit noted."
    fi
    append_row "unit-file" "$unit" "$status" "$state" "preset=${preset:-unknown}" "$recommendation" "systemctl list-unit-files"
  done

  systemctl list-units --failed --all --no-legend 2>/dev/null | while read -r unit load active sub rest; do
    [[ -z "${unit:-}" ]] && continue
    append_row "runtime" "$unit" "WARNING" "failed unit active=$active sub=$sub" "${rest:-failed unit}" "systemctl list-units --failed"
  done
else
  append_row "tooling" "systemctl" "SKIPPED" "systemctl unavailable" "Systemd unit inspection skipped." "command -v systemctl" ""
fi

for unit_root in /etc/systemd/system /usr/lib/systemd/system /lib/systemd/system; do
  [[ -d "$unit_root" ]] || continue
  while IFS= read -r unit_file; do
    [[ -r "$unit_file" ]] || continue
    if grep -Eq '(^|[^#])\b(ExecStart=.*(curl|wget|bash -c|sh -c)|Environment=.*(http://|https://)|User=root|CapabilityBoundingSet=.*ALL)\b' "$unit_file" 2>/dev/null; then
      append_row "unit-file" "$unit_file" "WARNING" "Potentially risky unit directives present" "Review the service definition carefully." "$unit_file" "unit file scan"
    fi
  done < <(find "$unit_root" -maxdepth 2 -type f \( -name '*.service' -o -name '*.timer' -o -name '*.socket' \) 2>/dev/null | head -n "$MAX_UNITS" || true)
done

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"

{
  lin_report_header "audit-systemd-units" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "ok": %s,\n' "$OK_COUNT"
  printf '    "warnings": %s\n' "$WARNING_COUNT"
  printf '  },\n'
  printf '  "findings": [\n'
  first=1
  while IFS=$'\t' read -r category name status details recommendation source extra; do
    [[ -z "${category:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"category":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s","extra":"%s"}' \
      "$(lin_json_escape "$category")" \
      "$(lin_json_escape "$name")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$details")" \
      "$(lin_json_escape "$recommendation")" \
      "$(lin_json_escape "$source")" \
      "$(lin_json_escape "$extra")"
  done < "$TMP_ROWS"
  printf '\n  ]\n}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Details" "Recommendation" "Source" "Extra"
  while IFS=$'\t' read -r category name status details recommendation source extra; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source" "$extra"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Systemd unit audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
