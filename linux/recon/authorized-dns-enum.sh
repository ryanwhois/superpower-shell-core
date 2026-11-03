#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Enumerate DNS metadata for an explicitly provided target without attempting
# brute force, stealth, or exploitation workflows.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "authorized-dns-enum" "authorized-dns-enum.json")"
OUTPUT_CSV="$(lin_output_path "authorized-dns-enum" "authorized-dns-enum.csv")"
TARGET=""
RECORD_TYPES="A AAAA MX NS SOA TXT CAA"
ALLOW_AXFR=false
ACKNOWLEDGE=""

usage() {
  cat <<'EOF'
Usage: authorized-dns-enum.sh --target VALUE [options]
  --output-json FILE
  --output-csv FILE
  --record-types "A AAAA MX NS SOA TXT CAA"
  --allow-axfr
  --acknowledge-authorized-use AUTHORIZED_LAB_USE
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGET="$2"
      shift 2
      ;;
    --output-json)
      OUTPUT_JSON="$2"
      shift 2
      ;;
    --output-csv)
      OUTPUT_CSV="$2"
      shift 2
      ;;
    --record-types)
      RECORD_TYPES="$2"
      shift 2
      ;;
    --allow-axfr)
      ALLOW_AXFR=true
      shift
      ;;
    --acknowledge-authorized-use)
      ACKNOWLEDGE="$2"
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_CSV" "$OUTPUT_JSON"
if [[ -z "$TARGET" ]]; then
  lin_log_error "--target is required."
  exit 1
fi

if [[ "$ALLOW_AXFR" == true && "$ACKNOWLEDGE" != "AUTHORIZED_LAB_USE" ]]; then
  lin_log_error "Zone transfer probing requires --acknowledge-authorized-use AUTHORIZED_LAB_USE"
  exit 1
fi

TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

add_row() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" \
    "$(lin_squash_ws "$6")" >> "$TMP_ROWS"
}

if ! lin_command_exists dig; then
  add_row "tooling" "dig" "SKIPPED" "dig command unavailable" "Install dnsutils for DNS enumeration." "command -v dig"
else
  for record_type in $RECORD_TYPES; do
    # Query the record type directly so the output stays tied to the supplied target.
    answers="$(dig +short "$TARGET" "$record_type" 2>/dev/null || true)"
    if [[ -n "$answers" ]]; then
      while IFS= read -r answer; do
        [[ -z "$answer" ]] && continue
        add_row "$record_type" "$TARGET" "INFO" "$answer" "Record returned from the configured resolver." "dig"
      done <<< "$answers"
    else
      add_row "$record_type" "$TARGET" "SKIPPED" "No $record_type answers returned" "No record data was available for this target." "dig"
    fi
  done

  if [[ "$TARGET" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ || "$TARGET" == *:* ]]; then
    ptr_answer="$(dig +short -x "$TARGET" 2>/dev/null | head -n 1 || true)"
    if [[ -n "$ptr_answer" ]]; then
      add_row "PTR" "$TARGET" "INFO" "$ptr_answer" "Reverse lookup completed." "dig"
    else
      add_row "PTR" "$TARGET" "SKIPPED" "No PTR record returned" "Reverse lookup was not available." "dig"
    fi
  fi

  if [[ "$ALLOW_AXFR" == true ]]; then
    ns_hosts="$(dig +short NS "$TARGET" 2>/dev/null || true)"
    if [[ -n "$ns_hosts" ]]; then
      while IFS= read -r ns_host; do
        [[ -z "$ns_host" ]] && continue
        axfr_output="$(dig @"$ns_host" axfr "$TARGET" 2>/dev/null | head -n 20 || true)"
        if [[ -n "$axfr_output" ]]; then
          add_row "AXFR" "$ns_host" "WARNING" "Zone transfer returned data" "Review whether the zone transfer is intentionally allowed." "dig"
        else
          add_row "AXFR" "$ns_host" "INFO" "Zone transfer refused or empty" "The upstream name server did not disclose zone contents." "dig"
        fi
      done <<< "$ns_hosts"
    else
      add_row "AXFR" "$TARGET" "SKIPPED" "No NS hosts discovered" "Zone transfer probing was not attempted." "dig"
    fi
  else
    add_row "AXFR" "$TARGET" "SKIPPED" "Zone transfer probing disabled by default" "Use --allow-axfr only for authorized lab review." "authorization"
  fi
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

{
  lin_report_header "authorized-dns-enum" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "target": "%s",\n' "$(lin_json_escape "$TARGET")"
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "info": %s,\n' "$INFO_COUNT"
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
    printf '    {"recordType":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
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
  lin_csv_row "RecordType" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "DNS enumeration exported to $OUTPUT_JSON and $OUTPUT_CSV"
