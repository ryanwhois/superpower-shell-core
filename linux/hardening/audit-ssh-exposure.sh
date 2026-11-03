#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
IFS=$'\n\t'

OUTPUT_JSON="$(lin_output_path "audit-ssh-exposure" "linux-ssh-exposure-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-ssh-exposure" "linux-ssh-exposure-audit.csv")"

# Argument Parsing
# Resolve overrides before directory preparation so custom paths and repository
# defaults follow the same creation and validation path.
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
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_CSV" "$OUTPUT_JSON"

# Serialization Helpers
# Findings are staged as tab-delimited rows, then escaped independently for the
# JSON and CSV renderers at the end of the script.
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

trim() {
  local value="$1"
  value="${value#"${value%%[![:space:]]*}"}"
  value="${value%"${value##*[![:space:]]}"}"
  printf '%s' "$value"
}

TMP_FINDINGS="$(mktemp)"
trap 'rm -f "$TMP_FINDINGS"' EXIT

# Audit State
# Counters are updated only through add_finding so summary totals cannot drift
# from the staged finding rows.
HOSTNAME_VALUE="$(hostname 2>/dev/null || uname -n)"
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TOTAL_CHECKS=0
WARNING_COUNT=0
INFO_COUNT=0
OK_COUNT=0
SKIPPED_COUNT=0

declare -A EFFECTIVE_CFG=()
declare -a SSH_PORTS=()
declare -a SSH_LISTEN_ADDRESSES=()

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

  case "$status" in
    OK) OK_COUNT=$((OK_COUNT + 1)) ;;
    INFO) INFO_COUNT=$((INFO_COUNT + 1)) ;;
    WARNING) WARNING_COUNT=$((WARNING_COUNT + 1)) ;;
    SKIPPED) SKIPPED_COUNT=$((SKIPPED_COUNT + 1)) ;;
  esac
  TOTAL_CHECKS=$((TOTAL_CHECKS + 1))

  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$category" "$name" "$status" "$details" "$recommendation" "$source" >> "$TMP_FINDINGS"
}

load_effective_config() {
  local key
  local value
  local rest
  local raw
  local file

  # Prefer sshd's resolved configuration because it includes defaults and
  # Include directives. Fall back to readable source files when unavailable.
  if command -v sshd >/dev/null 2>&1; then
    while read -r key value rest; do
      [[ -z "${key:-}" ]] && continue
      key="${key,,}"
      case "$key" in
        port)
          SSH_PORTS+=("$value")
          ;;
        listenaddress)
          SSH_LISTEN_ADDRESSES+=("$value")
          ;;
        *)
          if [[ -n "${rest:-}" ]]; then
            EFFECTIVE_CFG["$key"]="$value $rest"
          else
            EFFECTIVE_CFG["$key"]="$value"
          fi
          ;;
      esac
    done < <(sshd -T 2>/dev/null || true)
    if [[ ${#EFFECTIVE_CFG[@]} -gt 0 || ${#SSH_PORTS[@]} -gt 0 || ${#SSH_LISTEN_ADDRESSES[@]} -gt 0 ]]; then
      return 0
    fi
  fi

  for file in /etc/ssh/sshd_config /etc/ssh/sshd_config.d/*.conf; do
    [[ -r "$file" ]] || continue
    while read -r raw; do
      raw="${raw%%#*}"
      raw="$(trim "$raw")"
      [[ -z "$raw" ]] && continue
      read -r key value rest <<< "$raw"
      [[ -z "${key:-}" ]] && continue
      key="${key,,}"
      case "$key" in
        port)
          SSH_PORTS+=("$value")
          ;;
        listenaddress)
          SSH_LISTEN_ADDRESSES+=("$value")
          ;;
        *)
          if [[ -n "${rest:-}" ]]; then
            EFFECTIVE_CFG["$key"]="$value $rest"
          else
            EFFECTIVE_CFG["$key"]="$value"
          fi
          ;;
      esac
    done < "$file"
  done
}

cfg_get() {
  local key="$1"
  printf '%s' "${EFFECTIVE_CFG[$key]:-}"
}

check_boolean() {
  local key="$1"
  local expected="$2"
  local severity_on_mismatch="$3"
  local recommendation="$4"
  local value
  value="$(cfg_get "$key")"

  if [[ -z "$value" ]]; then
    add_finding "config" "$key" "WARNING" "directive not found" "$recommendation" "sshd config"
    return
  fi

  if [[ "${value,,}" == "${expected,,}" ]]; then
    add_finding "config" "$key" "OK" "$value" "$recommendation" "sshd config"
  else
    add_finding "config" "$key" "$severity_on_mismatch" "$value" "$recommendation" "sshd config"
  fi
}

check_numeric_max() {
  local key="$1"
  local max_value="$2"
  local warning_status="$3"
  local recommendation="$4"
  local value
  value="$(cfg_get "$key")"

  if [[ -z "$value" || ! "$value" =~ ^[0-9]+$ ]]; then
    add_finding "config" "$key" "WARNING" "${value:-not set}" "$recommendation" "sshd config"
    return
  fi

  if (( value <= max_value )); then
    add_finding "config" "$key" "OK" "$value" "$recommendation" "sshd config"
  else
    add_finding "config" "$key" "$warning_status" "$value" "$recommendation" "sshd config"
  fi
}

check_numeric_min() {
  local key="$1"
  local min_value="$2"
  local warning_status="$3"
  local recommendation="$4"
  local value
  value="$(cfg_get "$key")"

  if [[ -z "$value" || ! "$value" =~ ^[0-9]+$ ]]; then
    add_finding "config" "$key" "INFO" "${value:-not set}" "$recommendation" "sshd config"
    return
  fi

  if (( value >= min_value )); then
    add_finding "config" "$key" "OK" "$value" "$recommendation" "sshd config"
  else
    add_finding "config" "$key" "$warning_status" "$value" "$recommendation" "sshd config"
  fi
}

check_weak_algorithms() {
  local key="$1"
  local value
  value="$(cfg_get "$key")"

  if [[ -z "$value" ]]; then
    add_finding "crypto" "$key" "INFO" "directive not set" "No explicit algorithm list found." "sshd config"
    return
  fi

  if [[ "${value,,}" =~ (cbc|3des|arcfour|blowfish|diffie-hellman-group1-sha1|sha1|hmac-md5|ssh-rsa) ]]; then
    add_finding "crypto" "$key" "WARNING" "$value" "Review weak or legacy algorithms." "sshd config"
  else
    add_finding "crypto" "$key" "OK" "$value" "Algorithms appear modern." "sshd config"
  fi
}

load_effective_config

# Service and Listener Posture
# Establish runtime exposure before evaluating individual hardening directives.
if command -v systemctl >/dev/null 2>&1; then
  service_name=""
  for candidate in ssh.service sshd.service; do
    if systemctl list-unit-files "$candidate" >/dev/null 2>&1; then
      service_name="$candidate"
      break
    fi
  done

  if [[ -n "$service_name" ]]; then
    service_status="$(systemctl is-active "$service_name" 2>/dev/null || echo unknown)"
    service_enabled="$(systemctl is-enabled "$service_name" 2>/dev/null || echo unknown)"
    add_finding "service" "$service_name" "INFO" "active=$service_status; enabled=$service_enabled" "Track service state for exposure context." "systemctl"
  else
    add_finding "service" "ssh" "SKIPPED" "No ssh.service or sshd.service unit found" "Install or identify the SSH service unit to assess runtime state." "systemctl"
  fi
else
  add_finding "service" "systemctl" "SKIPPED" "systemd not available" "Runtime state checks skipped." "command -v systemctl"
fi

if [[ ${#SSH_PORTS[@]} -eq 0 ]]; then
  SSH_PORTS=("22")
fi

if command -v ss >/dev/null 2>&1; then
  for port in "${SSH_PORTS[@]}"; do
    exposure_count=0
    while read -r line; do
      [[ -z "${line:-}" ]] && continue
      exposure_count=$((exposure_count + 1))
      if [[ "$line" =~ ^(0\.0\.0\.0|\[::\]):$port$ ]]; then
        add_finding "exposure" "port $port" "WARNING" "$line" "SSH is listening on all interfaces." "ss -H -ltn"
      else
        add_finding "exposure" "port $port" "INFO" "$line" "SSH socket observed." "ss -H -ltn"
      fi
    done < <(ss -H -ltn 2>/dev/null | awk -v port="$port" '$4 ~ ":"port"$" {print $4}' || true)

    if (( exposure_count == 0 )); then
      add_finding "exposure" "port $port" "INFO" "no listener observed" "Socket not visible in ss output." "ss -H -ltn"
    fi
  done
else
  add_finding "exposure" "ss" "SKIPPED" "ss command unavailable" "Install iproute2 for socket exposure checks." "command -v ss"
fi

check_boolean "permitrootlogin" "no" "WARNING" "Root login should remain disabled or tightly constrained."
check_boolean "passwordauthentication" "no" "WARNING" "Prefer key-based authentication."
check_boolean "kbdinteractiveauthentication" "no" "INFO" "Interactive auth should be limited when possible."
check_boolean "pubkeyauthentication" "yes" "WARNING" "Public key auth should be enabled."
check_boolean "x11forwarding" "no" "INFO" "Disable X11 forwarding unless explicitly needed."
check_boolean "permitemptypasswords" "no" "WARNING" "Empty passwords must stay disabled."
check_boolean "usepam" "yes" "INFO" "PAM is usually expected on Linux hosts."
check_boolean "permittunnel" "no" "INFO" "Tunnel support should remain disabled unless needed."
check_boolean "allowagentforwarding" "no" "INFO" "Agent forwarding expands lateral movement risk."
check_boolean "allowtcpforwarding" "no" "INFO" "TCP forwarding should be constrained if not required."

check_numeric_max "maxauthtries" 4 "WARNING" "Reduce authentication attempts to limit brute-force impact."
check_numeric_max "clientalivecountmax" 3 "INFO" "Keep session keepalive retries low."
check_numeric_min "clientaliveinterval" 30 "INFO" "Set a positive keepalive interval if idle sessions should expire."
check_numeric_max "logingracetime" 60 "INFO" "Shorter login grace periods reduce exposure."

check_weak_algorithms "ciphers"
check_weak_algorithms "macs"
check_weak_algorithms "kexalgorithms"
check_weak_algorithms "hostkeyalgorithms"
check_weak_algorithms "pubkeyacceptedalgorithms"

# Policy and Binding Checks
banner_value="$(cfg_get "banner")"
if [[ -n "$banner_value" ]]; then
  add_finding "policy" "banner" "INFO" "$banner_value" "Login banners can support authorized-use notices." "sshd config"
else
  add_finding "policy" "banner" "INFO" "not configured" "A banner may be useful for legal notice or warning text." "sshd config"
fi

if [[ ${#SSH_LISTEN_ADDRESSES[@]} -gt 0 ]]; then
  if printf '%s\n' "${SSH_LISTEN_ADDRESSES[@]}" | grep -Eq '^(0\.0\.0\.0|::|\*)$'; then
    add_finding "exposure" "listenaddress" "WARNING" "${SSH_LISTEN_ADDRESSES[*]}" "SSH is bound broadly by configuration." "sshd config"
  else
    add_finding "exposure" "listenaddress" "INFO" "${SSH_LISTEN_ADDRESSES[*]}" "Specific listen addresses are configured." "sshd config"
  fi
else
  add_finding "exposure" "listenaddress" "INFO" "not explicitly configured" "Binding may be controlled by the system default." "sshd config"
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_FINDINGS" | tr -d ' ')"
if [[ "$TOTAL_FINDINGS" == "0" ]]; then
  TOTAL_FINDINGS=0
fi

# Report Serialization
# Render both artifacts from the same staged rows to keep their findings and
# summary counts aligned.
{
  printf '{\n'
  printf '  "schemaVersion": "1.0",\n'
  printf '  "tool": "audit-ssh-exposure",\n'
  printf '  "generatedAt": "%s",\n' "$(json_escape "$GENERATED_AT")"
  printf '  "host": "%s",\n' "$(json_escape "$HOSTNAME_VALUE")"
  printf '  "summary": {\n'
  printf '    "checks": %s,\n' "$TOTAL_CHECKS"
  printf '    "ok": %s,\n' "$OK_COUNT"
  printf '    "info": %s,\n' "$INFO_COUNT"
  printf '    "warnings": %s,\n' "$WARNING_COUNT"
  printf '    "skipped": %s,\n' "$SKIPPED_COUNT"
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

echo "SSH exposure audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
