#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Snapshot local socket exposure and classify visible listeners.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "snapshot-socket-exposure" "linux-socket-exposure-snapshot.json")"
OUTPUT_CSV="$(lin_output_path "snapshot-socket-exposure" "linux-socket-exposure-snapshot.csv")"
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

classify_address() {
  case "$1" in
    127.*|::1|localhost)
      printf '%s' "loopback"
      ;;
    10.*|192.168.*|172.1[6-9].*|172.2[0-9].*|172.3[0-1].*|169.254.*)
      printf '%s' "private"
      ;;
    0.0.0.0|[::])
      printf '%s' "public"
      ;;
    *)
      printf '%s' "unknown"
      ;;
  esac
}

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

if lin_command_exists ss; then
  row_count=0
  while read -r state recvq sendq local_address peer_address procinfo; do
    [[ -z "${state:-}" ]] && continue
    row_count=$((row_count + 1))
    [[ $row_count -gt $MAX_ROWS ]] && break

    local_host="${local_address%:*}"
    exposure="$(classify_address "$local_host")"
    status="INFO"
    recommendation="Listener observed for exposure mapping."
    if [[ "$exposure" == "public" ]]; then
      status="WARNING"
      recommendation="Listener appears broadly exposed; validate intended bindings."
    fi
    append_row "listener" "$local_address" "$status" "$exposure" "state=$state; peer=${peer_address:-none}; proc=${procinfo:-none}" "$recommendation" "ss -H -lntup"
  done < <(ss -H -lntup 2>/dev/null || true)
else
  append_row "tooling" "ss" "SKIPPED" "ss unavailable" "Install iproute2 to inspect socket exposure." "command -v ss" ""
fi

if lin_command_exists lsof; then
  if lsof -nP -iTCP -sTCP:LISTEN 2>/dev/null | grep -q .; then
    append_row "tooling" "lsof" "OK" "LISTEN sockets available via lsof" "Use for per-process socket attribution." "lsof -nP -iTCP -sTCP:LISTEN" "lsof"
  fi
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

{
  lin_report_header "snapshot-socket-exposure" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "warnings": %s,\n' "$WARNING_COUNT"
  printf '    "skipped": %s\n' "$SKIPPED_COUNT"
  printf '  },\n'
  printf '  "findings": [\n'
  first=1
  while IFS=$'\t' read -r category name status exposure details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"category":"%s","name":"%s","status":"%s","exposure":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
      "$(lin_json_escape "$category")" \
      "$(lin_json_escape "$name")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$exposure")" \
      "$(lin_json_escape "$details")" \
      "$(lin_json_escape "$recommendation")" \
      "$(lin_json_escape "$source")"
  done < "$TMP_ROWS"
  printf '\n  ]\n'
  printf '}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Exposure" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status exposure details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$exposure" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Socket exposure snapshot exported to $OUTPUT_JSON and $OUTPUT_CSV"
