#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Review a TLS endpoint's certificate chain and negotiated session details for
# an explicitly authorized target.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "authorized-tls-review" "authorized-tls-review.json")"
OUTPUT_CSV="$(lin_output_path "authorized-tls-review" "authorized-tls-review.csv")"
TARGET=""
PORT=443
SERVER_NAME=""

usage() {
  cat <<'EOF'
Usage: authorized-tls-review.sh --target VALUE [options]
  --output-json FILE
  --output-csv FILE
  --port N
  --server-name VALUE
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
    --port)
      PORT="$2"
      shift 2
      ;;
    --server-name)
      SERVER_NAME="$2"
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

SERVER_NAME="${SERVER_NAME:-$TARGET}"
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

if ! lin_command_exists openssl; then
  add_row "tooling" "openssl" "SKIPPED" "openssl command unavailable" "Install openssl for TLS review." "command -v openssl"
else
  s_client_output="$(printf '' | openssl s_client -servername "$SERVER_NAME" -connect "$TARGET:$PORT" -showcerts -brief 2>/dev/null || true)"
  cert_block="$(printf '%s\n' "$s_client_output" | sed -n '/BEGIN CERTIFICATE/,/END CERTIFICATE/p' | head -n 200)"
  brief_line="$(printf '%s\n' "$s_client_output" | grep -m 1 '^Protocol version:' || true)"
  cipher_line="$(printf '%s\n' "$s_client_output" | grep -m 1 '^Ciphersuite:' || true)"

  if [[ -n "$cert_block" ]]; then
    cert_subject="$(printf '%s\n' "$cert_block" | openssl x509 -noout -subject 2>/dev/null || true)"
    cert_issuer="$(printf '%s\n' "$cert_block" | openssl x509 -noout -issuer 2>/dev/null || true)"
    cert_dates="$(printf '%s\n' "$cert_block" | openssl x509 -noout -dates 2>/dev/null || true)"
    cert_san="$(printf '%s\n' "$cert_block" | openssl x509 -noout -ext subjectAltName 2>/dev/null || true)"
    cert_serial="$(printf '%s\n' "$cert_block" | openssl x509 -noout -serial 2>/dev/null || true)"
    cert_fp="$(printf '%s\n' "$cert_block" | openssl x509 -noout -fingerprint -sha256 2>/dev/null || true)"
    not_after="$(printf '%s\n' "$cert_block" | openssl x509 -noout -enddate 2>/dev/null | cut -d= -f2 || true)"
    days_left=""
    if [[ -n "$not_after" ]] && command -v date >/dev/null 2>&1; then
      expiry_epoch="$(date -u -d "$not_after" +%s 2>/dev/null || true)"
      now_epoch="$(date -u +%s)"
      if [[ -n "$expiry_epoch" ]]; then
        days_left="$(( (expiry_epoch - now_epoch) / 86400 ))"
      fi
    fi

    add_row "certificate" "$SERVER_NAME:$PORT" "INFO" "$cert_subject" "Certificate subject recorded." "openssl x509"
    add_row "issuer" "$SERVER_NAME:$PORT" "INFO" "$cert_issuer" "Issuer recorded for chain review." "openssl x509"
    add_row "dates" "$SERVER_NAME:$PORT" "INFO" "$cert_dates" "Validity window captured." "openssl x509"
    add_row "san" "$SERVER_NAME:$PORT" "INFO" "$cert_san" "Subject alternative names captured when present." "openssl x509"
    add_row "serial" "$SERVER_NAME:$PORT" "INFO" "$cert_serial" "Serial number captured for inventory correlation." "openssl x509"
    add_row "fingerprint" "$SERVER_NAME:$PORT" "INFO" "$cert_fp" "Fingerprint captured for trust comparison." "openssl x509"
    add_row "expiry" "$SERVER_NAME:$PORT" "INFO" "notAfter=$not_after daysLeft=${days_left:-unknown}" "Track certificate renewal posture." "openssl x509"
    if [[ -n "$brief_line" || -n "$cipher_line" ]]; then
      add_row "session" "$SERVER_NAME:$PORT" "INFO" "${brief_line:-unknown}; ${cipher_line:-unknown}" "Negotiated TLS session details captured." "openssl s_client"
    fi
  else
    add_row "certificate" "$SERVER_NAME:$PORT" "WARNING" "No certificate chain returned" "Confirm the target, port, and server name are correct." "openssl s_client"
  fi
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

{
  lin_report_header "authorized-tls-review" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "target": "%s",\n' "$(lin_json_escape "$TARGET")"
  printf '    "serverName": "%s",\n' "$(lin_json_escape "$SERVER_NAME")"
  printf '    "port": %s,\n' "$PORT"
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
    printf '    {"item":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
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
  lin_csv_row "Item" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "TLS review exported to $OUTPUT_JSON and $OUTPUT_CSV"
