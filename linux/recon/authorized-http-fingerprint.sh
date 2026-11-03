#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Collect a small, explicit HTTP fingerprint for an approved target without
# moving into any exploit or credential-related behavior.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "authorized-http-fingerprint" "authorized-http-fingerprint.json")"
OUTPUT_CSV="$(lin_output_path "authorized-http-fingerprint" "authorized-http-fingerprint.csv")"
TARGET=""
SCHEME="auto"
PATH_SUFFIX="/"
FOLLOW_REDIRECTS=false

usage() {
  cat <<'EOF'
Usage: authorized-http-fingerprint.sh --target VALUE [options]
  --output-json FILE
  --output-csv FILE
  --scheme auto|http|https
  --path /value
  --follow-redirects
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
    --scheme)
      SCHEME="$2"
      shift 2
      ;;
    --path)
      PATH_SUFFIX="$2"
      shift 2
      ;;
    --follow-redirects)
      FOLLOW_REDIRECTS=true
      shift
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

if [[ "$SCHEME" != "auto" && "$SCHEME" != "http" && "$SCHEME" != "https" ]]; then
  lin_log_error "Invalid scheme: $SCHEME"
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

resolve_scheme() {
  if [[ "$SCHEME" != "auto" ]]; then
    printf '%s' "$SCHEME"
    return 0
  fi
  printf 'https'
}

SCHEME_VALUE="$(resolve_scheme)"
URL="${SCHEME_VALUE}://${TARGET}${PATH_SUFFIX}"

if [[ "$FOLLOW_REDIRECTS" == true ]]; then
  CURL_FOLLOW=(-L)
else
  CURL_FOLLOW=()
fi

if ! lin_command_exists curl; then
  add_row "tooling" "curl" "SKIPPED" "curl command unavailable" "Install curl for HTTP fingerprinting." "command -v curl"
else
  header_dump="$(curl -I -sS --max-time 8 "${CURL_FOLLOW[@]}" "$URL" 2>/dev/null || true)"
  if [[ -n "$header_dump" ]]; then
    status_line="$(printf '%s\n' "$header_dump" | head -n 1)"
    response_code="$(printf '%s\n' "$status_line" | awk '{print $2}' || true)"
    server_header="$(printf '%s\n' "$header_dump" | awk -F': ' 'tolower($1)=="server" {print $2; exit}')"
    powered_by="$(printf '%s\n' "$header_dump" | awk -F': ' 'tolower($1)=="x-powered-by" {print $2; exit}')"
    content_type="$(printf '%s\n' "$header_dump" | awk -F': ' 'tolower($1)=="content-type" {print $2; exit}')"
    location_header="$(printf '%s\n' "$header_dump" | awk -F': ' 'tolower($1)=="location" {print $2; exit}')"
    security_headers="$(printf '%s\n' "$header_dump" | awk -F': ' 'tolower($1) ~ /^(strict-transport-security|content-security-policy|x-frame-options|x-content-type-options|referrer-policy|permissions-policy)$/ {print $1}' | paste -sd '; ' -)"
    title_sample=""

    if [[ "$content_type" == *"html"* ]]; then
      title_sample="$(curl -sS --max-time 8 "${CURL_FOLLOW[@]}" "$URL" 2>/dev/null | sed -n 's:.*<title>\(.*\)</title>.*:\1:Ip' | head -n 1 || true)"
    fi

    add_row "http" "$URL" "INFO" "$status_line" "HTTP response observed." "curl"
    add_row "server" "$URL" "INFO" "${server_header:-not present}" "Server banner captured from headers." "curl"
    add_row "content-type" "$URL" "INFO" "${content_type:-not present}" "MIME type captured from headers." "curl"
    add_row "powered-by" "$URL" "INFO" "${powered_by:-not present}" "Framework hints may aid inventory." "curl"
    add_row "location" "$URL" "INFO" "${location_header:-not present}" "Redirect location recorded when present." "curl"
    add_row "security-headers" "$URL" "INFO" "${security_headers:-not present}" "Presence of common hardening headers noted." "curl"
    if [[ -n "$title_sample" ]]; then
      add_row "title" "$URL" "INFO" "$title_sample" "Page title captured from the document body." "curl"
    else
      add_row "title" "$URL" "SKIPPED" "No HTML title captured" "The response did not look like HTML." "curl"
    fi
    if [[ -n "$response_code" && "$response_code" =~ ^[0-9]+$ && "$response_code" -ge 300 ]]; then
      add_row "redirect" "$URL" "INFO" "HTTP $response_code" "Redirect behavior observed." "curl"
    fi
  else
    add_row "http" "$URL" "WARNING" "No HTTP headers returned" "Confirm the target and scheme are correct." "curl"
  fi
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

{
  lin_report_header "authorized-http-fingerprint" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "target": "%s",\n' "$(lin_json_escape "$TARGET")"
  printf '    "url": "%s",\n' "$(lin_json_escape "$URL")"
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
    printf '    {"indicator":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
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
  lin_csv_row "Indicator" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "HTTP fingerprint exported to $OUTPUT_JSON and $OUTPUT_CSV"
