#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/common.sh"
# Collect a compact host-facts snapshot for downstream Linux tooling.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "collect-host-facts" "linux-host-facts.json")"
OUTPUT_CSV="$(lin_output_path "collect-host-facts" "linux-host-facts.csv")"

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

hostname_value="$(lin_host)"
generated_at="$(lin_now_utc)"
distro="$(lin_detect_os_release)"
kernel="$(lin_detect_kernel)"
uptime="$(lin_detect_uptime)"
package_manager="$(lin_detect_package_manager)"

append_row "host" "hostname" "OK" "$hostname_value" "" "hostname"
append_row "host" "distribution" "OK" "$distro" "" "/etc/os-release"
append_row "host" "kernel" "OK" "$kernel" "" "uname -r"
append_row "host" "uptime" "INFO" "$uptime" "" "uptime -p"
append_row "host" "package-manager" "INFO" "$package_manager" "" "command detection"

if lin_command_exists hostnamectl; then
  append_row "host" "hostnamectl" "OK" "$(hostnamectl --static 2>/dev/null || true)" "Useful for system identity review." "hostnamectl"
fi

if lin_command_exists lscpu; then
  cpu_model="$(lscpu 2>/dev/null | awk -F: '/Model name/ {print $2; exit}' | xargs || true)"
  [[ -n "$cpu_model" ]] && append_row "hardware" "cpu-model" "INFO" "$cpu_model" "" "lscpu"
fi

if [[ -r /proc/meminfo ]]; then
  mem_total="$(awk '/MemTotal/ {print $2" "$3; exit}' /proc/meminfo)"
  append_row "hardware" "memory" "INFO" "$mem_total" "" "/proc/meminfo"
fi

if lin_command_exists ip; then
  iface_count="$(ip -br addr show 2>/dev/null | grep -c '^' || true)"
  append_row "network" "interfaces" "INFO" "$iface_count" "" "ip -br addr"
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"

{
  lin_report_header "collect-host-facts" "$generated_at" "$hostname_value"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "ok": %s,\n' "$OK_COUNT"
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

lin_log_ok "Host facts exported to $OUTPUT_JSON and $OUTPUT_CSV"
