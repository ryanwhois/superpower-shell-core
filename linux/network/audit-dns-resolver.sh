#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit local DNS resolver posture without changing the host.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-dns-resolver" "linux-dns-resolver-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-dns-resolver" "linux-dns-resolver-audit.csv")"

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

if [[ -r /etc/resolv.conf ]]; then
  nameserver_count="$(grep -Eci '^\s*nameserver\s+' /etc/resolv.conf 2>/dev/null || true)"
  append_row "resolver" "/etc/resolv.conf" "INFO" "nameserver_count=$nameserver_count" "Confirm resolver entries are expected." "/etc/resolv.conf"
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    case "${line%% *}" in
      nameserver)
        append_row "resolver" "$line" "INFO" "Static resolver entry detected" "Validate the resolver is approved for this host." "/etc/resolv.conf"
        ;;
      search|domain)
        append_row "resolver" "$line" "INFO" "Search domain entry detected" "Search domains can leak context; verify necessity." "/etc/resolv.conf"
        ;;
    esac
  done < <(grep -E '^(nameserver|search|domain)\s+' /etc/resolv.conf 2>/dev/null || true)
else
  append_row "resolver" "/etc/resolv.conf" "SKIPPED" "File not readable" "Resolver configuration could not be inspected." "/etc/resolv.conf"
fi

if lin_command_exists resolvectl; then
  if resolvectl status 2>/dev/null | grep -q .; then
    append_row "resolver-state" "resolvectl" "INFO" "systemd-resolved status available" "Review per-link DNS configuration and fallback DNS." "resolvectl status"
  else
    append_row "resolver-state" "resolvectl" "SKIPPED" "No resolvectl output available" "Systemd resolver state was not exposed." "resolvectl status"
  fi
else
  append_row "resolver-state" "resolvectl" "SKIPPED" "resolvectl unavailable" "Install systemd-resolved tools if deeper resolver state inspection is needed." "command -v resolvectl"
fi

if [[ -r /etc/hosts ]]; then
  while IFS= read -r line; do
    [[ -z "$line" || "$line" == \#* ]] && continue
    append_row "hosts" "/etc/hosts" "INFO" "$line" "Review manual host mappings for unexpected overrides." "/etc/hosts"
  done < /etc/hosts
else
  append_row "hosts" "/etc/hosts" "SKIPPED" "File not readable" "Local host mappings could not be inspected." "/etc/hosts"
fi

if [[ -r /etc/nsswitch.conf ]]; then
  hosts_line="$(grep -E '^\s*hosts:' /etc/nsswitch.conf 2>/dev/null || true)"
  [[ -n "$hosts_line" ]] && append_row "nsswitch" "hosts" "INFO" "$hosts_line" "Confirm the resolver order matches the host policy." "/etc/nsswitch.conf"
fi

if lin_command_exists dig; then
  append_row "tooling" "dig" "OK" "Available for local DNS diagnostics" "Useful for ad hoc verification." "command -v dig"
else
  append_row "tooling" "dig" "SKIPPED" "dig unavailable" "Install dnsutils if DNS diagnostics are needed." "command -v dig"
fi

if lin_command_exists getent; then
  lookup_hosts="$(getent hosts localhost 2>/dev/null || true)"
  if [[ -n "$lookup_hosts" ]]; then
    append_row "lookup" "localhost" "OK" "$lookup_hosts" "Verify local name resolution works as expected." "getent hosts localhost"
  else
    append_row "lookup" "localhost" "WARNING" "getent could not resolve localhost" "Inspect resolver and NSS configuration." "getent hosts localhost"
  fi
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

{
  lin_report_header "audit-dns-resolver" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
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

lin_log_ok "DNS resolver audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
