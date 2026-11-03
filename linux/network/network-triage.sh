#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
IFS=$'\n\t'

OUTPUT_JSON="$(lin_output_path "network-triage" "linux-network-triage.json")"
OUTPUT_CSV="$(lin_output_path "network-triage" "linux-network-triage.csv")"
MAX_CONNECTIONS=100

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
    --max-connections)
      MAX_CONNECTIONS="$2"
      shift 2
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_CSV" "$OUTPUT_JSON"
json_escape() {
  local value="$1"
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\n'/ }
  value=${value//$'\r'/ }
  value=${value//$'\t'/ }
  printf '%s' "$value"
}

csv_escape() {
  local value="$1"
  value=${value//\"/\"\"}
  printf '"%s"' "$value"
}

sanitize() {
  local value="$1"
  value=${value//$'\r'/ }
  value=${value//$'\n'/ }
  value=${value//$'\t'/ }
  printf '%s' "$value"
}

get_hostname() {
  hostname 2>/dev/null || uname -n
}

get_distro() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '%s' "${PRETTY_NAME:-unknown}"
  else
    printf 'unknown'
  fi
}

TMP_FINDINGS="$(mktemp)"
trap 'rm -f "$TMP_FINDINGS"' EXIT

INTERFACE_COUNT=0
ROUTE_COUNT=0
DNS_COUNT=0
LISTENER_COUNT=0
CONNECTION_COUNT=0
EXPOSED_LISTENER_COUNT=0

add_finding() {
  local category
  local name
  local status
  local details
  local recommendation
  local source

  category=$(sanitize "$1")
  name=$(sanitize "$2")
  status=$(sanitize "$3")
  details=$(sanitize "$4")
  recommendation=$(sanitize "$5")
  source=$(sanitize "$6")
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$category" "$name" "$status" "$details" "$recommendation" "$source" >> "$TMP_FINDINGS"
}

if command -v ip >/dev/null 2>&1; then
  while read -r iface state rest; do
    [[ -z "${iface:-}" ]] && continue

    status="INFO"
    recommendation="Interface inventory recorded."
    if [[ "$iface" == "lo" ]]; then
      status="OK"
      recommendation="Loopback interface."
    elif [[ "$state" != "UP" ]]; then
      status="WARNING"
      recommendation="Review unexpected interface state."
    fi

    add_finding "interface" "$iface" "$status" "state=$state; addresses=${rest:-none}" "$recommendation" "ip -br addr"
    INTERFACE_COUNT=$((INTERFACE_COUNT + 1))
  done < <(ip -br addr show 2>/dev/null || true)

  while read -r route; do
    [[ -z "${route:-}" ]] && continue

    status="INFO"
    recommendation="Route table entry observed."
    if [[ "$route" == default* ]]; then
      status="OK"
      recommendation="Default route present."
    fi

    add_finding "route" "$route" "$status" "$route" "$recommendation" "ip route"
    ROUTE_COUNT=$((ROUTE_COUNT + 1))
  done < <(ip route show 2>/dev/null || true)
else
  add_finding "tooling" "ip" "SKIPPED" "ip command not available" "Install iproute2 to inspect interfaces and routes." "command -v ip"
fi

if [[ -r /etc/resolv.conf ]]; then
  while read -r key value rest; do
    case "$key" in
      nameserver)
        add_finding "dns" "$value" "INFO" "nameserver=${value}" "Resolver configured." "/etc/resolv.conf"
        DNS_COUNT=$((DNS_COUNT + 1))
        ;;
      search|domain)
        add_finding "dns" "$key" "INFO" "$value ${rest:-}" "Search domain configured." "/etc/resolv.conf"
        DNS_COUNT=$((DNS_COUNT + 1))
        ;;
    esac
  done < <(grep -E '^(nameserver|search|domain)[[:space:]]+' /etc/resolv.conf 2>/dev/null || true)
fi

if command -v resolvectl >/dev/null 2>&1; then
  while read -r line; do
    [[ -z "${line:-}" ]] && continue
    if [[ "$line" =~ ^[[:space:]]*DNS[[:space:]]Servers: ]]; then
      add_finding "dns" "resolvectl" "INFO" "$line" "System resolver details available." "resolvectl status"
      DNS_COUNT=$((DNS_COUNT + 1))
    fi
  done < <(resolvectl status 2>/dev/null || true)
fi

if command -v ss >/dev/null 2>&1; then
  while read -r state recvq sendq local peer rest; do
    [[ -z "${state:-}" ]] && continue

    status="INFO"
    recommendation="Listening socket observed."
    if [[ "$local" =~ ^(0\.0\.0\.0|\[::\]):[0-9]+$ ]]; then
      status="WARNING"
      recommendation="Listener is bound to all interfaces."
      EXPOSED_LISTENER_COUNT=$((EXPOSED_LISTENER_COUNT + 1))
    fi

    add_finding "listener" "$local" "$status" "state=$state; peer=$peer; ${rest:-none}" "$recommendation" "ss -H -lntup"
    LISTENER_COUNT=$((LISTENER_COUNT + 1))
  done < <(ss -H -lntup 2>/dev/null || true)

  while read -r state recvq sendq local peer rest; do
    [[ -z "${state:-}" ]] && continue
    if (( CONNECTION_COUNT >= MAX_CONNECTIONS )); then
      break
    fi

    status="INFO"
    recommendation="Established connection observed."
    if [[ "$peer" =~ ^(127\.0\.0\.1|\[::1\]):[0-9]+$ ]]; then
      status="OK"
      recommendation="Loopback connection."
    fi

    add_finding "connection" "$local -> $peer" "$status" "state=$state; ${rest:-none}" "$recommendation" "ss -H -tan state established"
    CONNECTION_COUNT=$((CONNECTION_COUNT + 1))
  done < <(ss -H -tan state established 2>/dev/null || true)
else
  add_finding "tooling" "ss" "SKIPPED" "ss command not available" "Install iproute2 to inspect sockets." "command -v ss"
fi

GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
HOSTNAME_VALUE="$(get_hostname)"
DISTRO_VALUE="$(get_distro)"
TOTAL_FINDINGS="$(wc -l < "$TMP_FINDINGS" | tr -d ' ')"
if [[ "$TOTAL_FINDINGS" == "0" ]]; then
  TOTAL_FINDINGS=0
fi

{
  printf '{\n'
  printf '  "schemaVersion": "1.0",\n'
  printf '  "tool": "network-triage",\n'
  printf '  "generatedAt": "%s",\n' "$(json_escape "$GENERATED_AT")"
  printf '  "host": "%s",\n' "$(json_escape "$HOSTNAME_VALUE")"
  printf '  "distribution": "%s",\n' "$(json_escape "$DISTRO_VALUE")"
  printf '  "summary": {\n'
  printf '    "interfaces": %s,\n' "$INTERFACE_COUNT"
  printf '    "routes": %s,\n' "$ROUTE_COUNT"
  printf '    "dnsEntries": %s,\n' "$DNS_COUNT"
  printf '    "listeners": %s,\n' "$LISTENER_COUNT"
  printf '    "exposedListeners": %s,\n' "$EXPOSED_LISTENER_COUNT"
  printf '    "connections": %s,\n' "$CONNECTION_COUNT"
  printf '    "findings": %s\n' "$TOTAL_FINDINGS"
  printf '  },\n'
  printf '  "findings": [\n'
  first=1
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" && -z "${name:-}" && -z "${status:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"category":"%s","name":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
      "$(json_escape "$category")" \
      "$(json_escape "$name")" \
      "$(json_escape "$status")" \
      "$(json_escape "$details")" \
      "$(json_escape "$recommendation")" \
      "$(json_escape "$source")"
  done < "$TMP_FINDINGS"
  printf '\n'
  printf '  ]\n'
  printf '}\n'
} > "$OUTPUT_JSON"

{
  printf 'Category,Name,Status,Details,Recommendation,Source\n'
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" && -z "${name:-}" && -z "${status:-}" ]] && continue
    printf '%s,%s,%s,%s,%s,%s\n' \
      "$(csv_escape "$category")" \
      "$(csv_escape "$name")" \
      "$(csv_escape "$status")" \
      "$(csv_escape "$details")" \
      "$(csv_escape "$recommendation")" \
      "$(csv_escape "$source")"
  done < "$TMP_FINDINGS"
} > "$OUTPUT_CSV"

echo "Network triage exported to $OUTPUT_JSON and $OUTPUT_CSV"
