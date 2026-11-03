#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Hunt for local network anomalies by correlating sockets and process context.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "hunt-network-anomalies" "linux-network-anomalies.json")"
OUTPUT_CSV="$(lin_output_path "hunt-network-anomalies" "linux-network-anomalies.csv")"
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

declare -A PROC_MAP

append_row() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" \
    "$(lin_squash_ws "$6")" >> "$TMP_ROWS"
}

classify_peer() {
  case "$1" in
    127.*|::1|localhost)
      printf '%s' "loopback"
      ;;
    10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*|169.254.*)
      printf '%s' "private"
      ;;
    *)
      printf '%s' "external"
      ;;
  esac
}

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

if lin_command_exists ps; then
  while read -r pid ppid user comm args; do
    [[ -z "${pid:-}" ]] && continue
    PROC_MAP["$pid"]="$ppid|$user|$comm|$args"
  done < <(ps -eo pid=,ppid=,user=,comm=,args= 2>/dev/null || true)
fi

if lin_command_exists ss; then
  row_count=0
  while read -r state recvq sendq local peer rest; do
    [[ -z "${state:-}" ]] && continue
    row_count=$((row_count + 1))
    [[ $row_count -gt $MAX_ROWS ]] && break

    peer_class="$(classify_peer "${peer%:*}")"
    status="INFO"
    recommendation="Network state observed."
    if [[ "$peer_class" == "external" ]]; then
      status="WARNING"
      recommendation="External peer detected; validate the owning process and service intent."
    fi

    proc_ref="none"
    if [[ "$rest" =~ pid=([0-9]+) ]]; then
      pid="${BASH_REMATCH[1]}"
      proc_ref="${PROC_MAP[$pid]:-unknown}"
    fi

    append_row "socket" "$local -> $peer" "$status" "peer-class=$peer_class" "proc=$proc_ref" "$recommendation"
  done < <(ss -H -tanp 2>/dev/null || true)
else
  append_row "tooling" "ss" "SKIPPED" "ss unavailable" "Install iproute2 to inspect sockets." "command -v ss"
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

{
  lin_report_header "hunt-network-anomalies" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "warnings": %s,\n' "$WARNING_COUNT"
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
  printf '\n  ]\n}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Network anomaly hunt exported to $OUTPUT_JSON and $OUTPUT_CSV"
