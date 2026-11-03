#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "system-security-baseline" "linux-system-security-baseline.json")"
OUTPUT_CSV="$(lin_output_path "system-security-baseline" "linux-system-security-baseline.csv")"

usage() {
  cat <<'EOF'
Usage: system-security-baseline.sh [--output-json FILE] [--output-csv FILE]
EOF
}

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
TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

append_row() {
  local section="$1"
  local item="$2"
  local status="$3"
  local details="$4"
  local recommendation="$5"
  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$section")" \
    "$(lin_squash_ws "$item")" \
    "$(lin_squash_ws "$status")" \
    "$(lin_squash_ws "$details")" \
    "$(lin_squash_ws "$recommendation")" >> "$TMP_ROWS"
}

add_basic_findings() {
  local hostname_value distro kernel uptime package_manager package_status package_details
  hostname_value="$(lin_host)"
  distro="$(lin_detect_os_release)"
  kernel="$(lin_detect_kernel)"
  uptime="$(lin_detect_uptime)"
  package_manager="$(lin_detect_package_manager)"

  if [[ "$package_manager" == "unknown" ]]; then
    package_status="SKIPPED"
    package_details="No common package manager detected"
  else
    package_status="INFO"
    package_details="Detected package manager: $package_manager"
  fi

  append_row "Host" "Hostname" "OK" "$hostname_value" ""
  append_row "Host" "Distribution" "OK" "$distro" ""
  append_row "Host" "Kernel" "OK" "$kernel" ""
  append_row "Host" "Uptime" "INFO" "$uptime" ""
  append_row "Package" "Package Manager" "$package_status" "$package_details" ""
}

add_listening_socket_finding() {
  local count status details recommendation

  if lin_command_exists ss; then
    count="$(ss -H -lntu 2>/dev/null | wc -l | tr -d ' ')"
    status="INFO"
    details="Listening sockets visible: $count"
    recommendation="Review exposed services and bind addresses."
  elif lin_command_exists netstat; then
    count="$(netstat -lntu 2>/dev/null | awk 'NR>2 {count++} END {print count+0}')"
    status="INFO"
    details="Listening sockets visible via netstat: $count"
    recommendation="Review exposed services and bind addresses."
  else
    status="SKIPPED"
    details="No socket inventory tool available"
    recommendation="Install iproute2 or net-tools if socket inspection is needed."
  fi

  append_row "Network" "Listening Sockets" "$status" "$details" "$recommendation"
}

add_firewall_finding() {
  local status details recommendation

  if lin_command_exists ufw; then
    if ufw status 2>/dev/null | grep -qi '^Status: active'; then
      status="OK"
      details="UFW is active"
      recommendation=""
    else
      status="WARNING"
      details="UFW is installed but inactive"
      recommendation="Enable a host firewall or validate alternate packet filtering."
    fi
  elif lin_command_exists firewall-cmd; then
    if firewall-cmd --state 2>/dev/null | grep -qi '^running$'; then
      status="OK"
      details="firewalld is running"
      recommendation=""
    else
      status="WARNING"
      details="firewalld is installed but not running"
      recommendation="Enable firewalld or validate alternate packet filtering."
    fi
  elif lin_command_exists nft; then
    if nft list ruleset 2>/dev/null | grep -q .; then
      status="INFO"
      details="nftables ruleset detected"
      recommendation=""
    else
      status="WARNING"
      details="nftables is available but no ruleset was detected"
      recommendation="Review nftables policy for this host."
    fi
  elif lin_command_exists iptables; then
    if iptables -S 2>/dev/null | grep -q .; then
      status="INFO"
      details="iptables rules detected"
      recommendation=""
    else
      status="WARNING"
      details="iptables is available but no rules were detected"
      recommendation="Review iptables policy for this host."
    fi
  else
    status="SKIPPED"
    details="No firewall control tool detected"
    recommendation="Install or validate a host firewall stack."
  fi

  append_row "Security" "Firewall" "$status" "$details" "$recommendation"
}

add_service_findings() {
  local service state enabled details recommendation
  local services=(ssh sshd cron crond auditd fail2ban rsyslog firewalld)

  if ! lin_command_exists systemctl; then
    append_row "Services" "systemctl" "SKIPPED" "systemd is not available on this host" "Service state checks were skipped."
    return 0
  fi

  for service in "${services[@]}"; do
    state="$(systemctl is-active "$service" 2>/dev/null || true)"
    enabled="$(systemctl is-enabled "$service" 2>/dev/null || true)"

    case "$state" in
      active)
        append_row "Services" "$service" "OK" "active; enabled=${enabled:-unknown}" ""
        ;;
      inactive|failed|deactivating|activating)
        details="state=$state; enabled=${enabled:-unknown}"
        recommendation="Review whether this service should be running."
        append_row "Services" "$service" "WARNING" "$details" "$recommendation"
        ;;
      unknown|"")
        append_row "Services" "$service" "SKIPPED" "unit not present" ""
        ;;
      *)
        append_row "Services" "$service" "INFO" "state=$state; enabled=${enabled:-unknown}" ""
        ;;
    esac
  done
}

write_csv() {
  {
    lin_csv_row "Section" "Item" "Status" "Details" "Recommendation"
    while IFS=$'\t' read -r section item status details recommendation; do
      [[ -z "${section:-}" ]] && continue
      lin_csv_row "$section" "$item" "$status" "$details" "$recommendation"
    done < "$TMP_ROWS"
  } > "$OUTPUT_CSV"
}

write_json() {
  local generated_at host total ok warning info skipped error first=1
  generated_at="$(lin_now_utc)"
  host="$(lin_host)"
  total="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
  ok="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"
  warning="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
  info="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
  skipped="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
  error="$(grep -c $'\tERROR\t' "$TMP_ROWS" || true)"

  {
    lin_report_header "system-security-baseline" "$generated_at" "$host"
    printf '  "summary": {\n'
    printf '    "totalFindings": %s,\n' "$total"
    printf '    "ok": %s,\n' "$ok"
    printf '    "warning": %s,\n' "$warning"
    printf '    "info": %s,\n' "$info"
    printf '    "skipped": %s,\n' "$skipped"
    printf '    "error": %s\n' "$error"
    printf '  },\n'
    printf '  "findings": [\n'
    while IFS=$'\t' read -r section item status details recommendation; do
      [[ -z "${section:-}" ]] && continue
      if [[ $first -eq 0 ]]; then
        printf ',\n'
      fi
      first=0
      printf '    {"section":"%s","item":"%s","status":"%s","details":"%s","recommendation":"%s"}' \
        "$(lin_json_escape "$section")" \
        "$(lin_json_escape "$item")" \
        "$(lin_json_escape "$status")" \
        "$(lin_json_escape "$details")" \
        "$(lin_json_escape "$recommendation")"
    done < "$TMP_ROWS"
    printf '\n  ]\n'
    printf '}\n'
  } > "$OUTPUT_JSON"
}

main() {
  lin_log_info "Collecting Linux security baseline"
  add_basic_findings
  add_listening_socket_finding
  add_firewall_finding
  add_service_findings
  write_csv
  write_json
  lin_log_ok "Baseline exported to $OUTPUT_JSON and $OUTPUT_CSV"
}

main "$@"
