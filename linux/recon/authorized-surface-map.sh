#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "authorized-surface-map" "authorized-surface-map.json")"
OUTPUT_CSV="$(lin_output_path "authorized-surface-map" "authorized-surface-map.csv")"
TARGETS=()
TARGETS_FILE=""
TOP_PORTS=20
TIMEOUT_SECONDS=5
ENABLE_PORT_SCAN=false
ACKNOWLEDGE=""

usage() {
  cat <<'EOF'
Usage: authorized-surface-map.sh [options]
  --target VALUE
  --targets-file FILE
  --output-json FILE
  --output-csv FILE
  --top-ports N
  --timeout-seconds N
  --enable-port-scan
  --acknowledge-authorized-use AUTHORIZED_LAB_USE
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --target)
      TARGETS+=("$2")
      shift 2
      ;;
    --targets-file)
      TARGETS_FILE="$2"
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
    --top-ports)
      TOP_PORTS="$2"
      shift 2
      ;;
    --timeout-seconds)
      TIMEOUT_SECONDS="$2"
      shift 2
      ;;
    --enable-port-scan)
      ENABLE_PORT_SCAN=true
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
if [[ -n "$TARGETS_FILE" ]]; then
  [[ -f "$TARGETS_FILE" ]] || { lin_log_error "Targets file not found: $TARGETS_FILE"; exit 1; }
  while IFS= read -r line; do
    [[ -z "$line" || "$line" =~ ^[[:space:]]*# ]] && continue
    TARGETS+=("$line")
  done < "$TARGETS_FILE"
fi

if [[ ${#TARGETS[@]} -eq 0 ]]; then
  lin_log_error "At least one --target or --targets-file entry is required."
  exit 1
fi

if [[ "$ENABLE_PORT_SCAN" == true && "$ACKNOWLEDGE" != "AUTHORIZED_LAB_USE" ]]; then
  lin_log_error "Port scanning requires --acknowledge-authorized-use AUTHORIZED_LAB_USE"
  exit 1
fi

TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

append_row() {
  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" >> "$TMP_ROWS"
}

resolve_target() {
  if lin_command_exists dig; then
    dig +short "$1" A 2>/dev/null | head -n 1
  elif lin_command_exists getent; then
    getent ahostsv4 "$1" 2>/dev/null | awk 'NR==1 {print $1}'
  fi
}

probe_http() {
  lin_command_exists curl || return 0
  curl -k -I --max-time "$TIMEOUT_SECONDS" -sS "$1" 2>/dev/null | head -n 5 | tr -d '\r'
}

probe_tls() {
  lin_command_exists openssl || return 0
  # Pass the target as data; interpolating it into shell source permits code execution.
  local tls_probe='openssl s_client -servername "$1" -connect "$1:443" </dev/null 2>/dev/null | openssl x509 -noout -subject -issuer -dates 2>/dev/null'
  if lin_command_exists timeout; then
    timeout "$TIMEOUT_SECONDS" bash -c "$tls_probe" sps-tls-probe "$1" || true
  else
    bash -c "$tls_probe" sps-tls-probe "$1" || true
  fi
}

{
  lin_csv_row "Target" "Category" "Status" "Details" "Recommendation"
} > "$OUTPUT_CSV"

for target in "${TARGETS[@]}"; do
  lin_log_info "Collecting authorized metadata for $target"
  ip_value="$(resolve_target "$target" || true)"
  if [[ -n "$ip_value" ]]; then
    append_row "$target" "Resolution" "INFO" "Resolved IPv4: $ip_value" "Validate ownership and scope before deeper testing."
  else
    append_row "$target" "Resolution" "WARNING" "No IPv4 address resolved" "Confirm DNS or use a direct IP target."
  fi

  https_headers="$(probe_http "https://$target" || true)"
  if [[ -n "$https_headers" ]]; then
    append_row "$target" "HTTPS" "INFO" "$https_headers" "Review banner disclosure and security headers."
  else
    append_row "$target" "HTTPS" "SKIPPED" "No HTTPS response within timeout" "No action required if HTTPS is intentionally absent."
  fi

  http_headers="$(probe_http "http://$target" || true)"
  if [[ -n "$http_headers" ]]; then
    append_row "$target" "HTTP" "INFO" "$http_headers" "Review server banner leakage."
  else
    append_row "$target" "HTTP" "SKIPPED" "No HTTP response within timeout" "No action required if HTTP is intentionally absent."
  fi

  tls_details="$(probe_tls "$target")"
  if [[ -n "$tls_details" ]]; then
    append_row "$target" "TLS" "INFO" "$tls_details" "Confirm certificate issuer, subject, and validity."
  else
    append_row "$target" "TLS" "SKIPPED" "TLS certificate details unavailable" "No action required if port 443 is closed."
  fi

  if [[ "$ENABLE_PORT_SCAN" == true ]]; then
    if lin_command_exists nmap; then
      scan_output="$(nmap -Pn -sT --top-ports "$TOP_PORTS" --open "$target" 2>/dev/null || true)"
      open_ports="$(printf '%s\n' "$scan_output" | awk '/^[0-9]+\/tcp/ {print $1, $3, $4, $5}' | paste -sd '; ' -)"
      if [[ -n "$open_ports" ]]; then
        append_row "$target" "PortScan" "INFO" "$open_ports" "Validate exposed services against the engagement scope."
      else
        append_row "$target" "PortScan" "INFO" "No open TCP ports found in selected range" "Increase --top-ports only for approved lab targets."
      fi
    else
      append_row "$target" "PortScan" "SKIPPED" "nmap is not installed" "Use the Kali image or install nmap for approved lab scans."
    fi
  else
    append_row "$target" "PortScan" "SKIPPED" "Port scanning disabled by default" "Use --enable-port-scan only for authorized lab targets."
  fi
done

while IFS=$'\t' read -r target category status details recommendation; do
  [[ -z "${target:-}" ]] && continue
  lin_csv_row "$target" "$category" "$status" "$details" "$recommendation"
done < "$TMP_ROWS" >> "$OUTPUT_CSV"

TOTAL="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNINGS="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
GENERATED_AT="$(lin_now_utc)"
HOSTNAME_VALUE="$(lin_host)"

{
  lin_report_header "authorized-surface-map" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "targets": %s,\n' "${#TARGETS[@]}"
  printf '    "findings": %s,\n' "$TOTAL"
  printf '    "warnings": %s,\n' "$WARNINGS"
  printf '    "skipped": %s,\n' "$SKIPPED"
  printf '    "portScanEnabled": %s\n' "$( [[ "$ENABLE_PORT_SCAN" == true ]] && echo true || echo false )"
  printf '  },\n'
  printf '  "findings": [\n'
  first=1
  while IFS=$'\t' read -r target category status details recommendation; do
    [[ -z "${target:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"target":"%s","category":"%s","status":"%s","details":"%s","recommendation":"%s"}' \
      "$(lin_json_escape "$target")" \
      "$(lin_json_escape "$category")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$details")" \
      "$(lin_json_escape "$recommendation")"
  done < "$TMP_ROWS"
  printf '\n  ]\n'
  printf '}\n'
} > "$OUTPUT_JSON"

lin_log_ok "Authorized surface map exported to $OUTPUT_JSON and $OUTPUT_CSV"
