#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# Shared Bash helpers for the Linux security toolkit.
SPS_REPOSITORY_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
SPS_OUTPUT_ROOT="${SPS_OUTPUT_ROOT:-$SPS_REPOSITORY_ROOT/output}"

lin_initialize_tool() {
  # Retain the initialization hook without rewriting a running script. Branding
  # migration belongs to explicit maintenance; editing here corrupts Bash offsets.
  return 0
}

lin_output_path() {
  local tool_name="$1"
  local file_name="$2"
  local tool_directory="$SPS_OUTPUT_ROOT/$tool_name"

  mkdir -p "$tool_directory"
  printf '%s/%s' "$tool_directory" "$file_name"
}

lin_prepare_output_paths() {
  local path
  for path in "$@"; do
    if [[ -n "$path" ]]; then
      if [[ "$(basename "$path")" == *.* ]]; then
        mkdir -p "$(dirname "$path")"
      else
        mkdir -p "$path"
      fi
    fi
  done
}

lin_command_exists() {
  command -v "$1" >/dev/null 2>&1
}

lin_now_utc() {
  date -u +%Y-%m-%dT%H:%M:%SZ
}

lin_host() {
  hostname 2>/dev/null || uname -n 2>/dev/null || printf '%s' 'unknown'
}

lin_squash_ws() {
  local value="${1-}"
  value=${value//$'\r'/ }
  value=${value//$'\n'/ }
  value=${value//$'\t'/ }
  printf '%s' "$value"
}

lin_json_escape() {
  local value="${1-}"
  value=${value//\\/\\\\}
  value=${value//\"/\\\"}
  value=${value//$'\r'/\\r}
  value=${value//$'\n'/\\n}
  value=${value//$'\t'/\\t}
  printf '%s' "$value"
}

lin_csv_escape() {
  local value="${1-}"
  value=${value//\"/\"\"}
  printf '"%s"' "$value"
}

lin_log() {
  local status="${1:-INFO}"
  shift || true
  printf '[%s] %s\n' "$status" "$*"
}

lin_log_ok() {
  lin_log OK "$*"
}

lin_log_info() {
  lin_log INFO "$*"
}

lin_log_warning() {
  lin_log WARNING "$*"
}

lin_log_error() {
  lin_log ERROR "$*" >&2
}

lin_log_skipped() {
  lin_log SKIPPED "$*"
}

lin_detect_os_release() {
  if [[ -r /etc/os-release ]]; then
    # shellcheck disable=SC1091
    . /etc/os-release
    printf '%s' "${PRETTY_NAME:-${NAME:-Unknown Linux}}"
    return 0
  fi

  if lin_command_exists lsb_release; then
    lsb_release -ds 2>/dev/null | tr -d '"'
    return 0
  fi

  printf '%s' "$(uname -s 2>/dev/null || printf '%s' 'Unknown Linux')"
}

lin_detect_kernel() {
  uname -r 2>/dev/null || printf '%s' 'unknown'
}

lin_detect_uptime() {
  if lin_command_exists uptime; then
    local pretty
    pretty="$(uptime -p 2>/dev/null || true)"
    if [[ -n "$pretty" ]]; then
      printf '%s' "${pretty#up }"
      return 0
    fi
  fi

  if [[ -r /proc/uptime ]]; then
    local raw days hours minutes seconds total
    read -r raw _ < /proc/uptime
    total=${raw%.*}
    days=$((total / 86400))
    hours=$(((total % 86400) / 3600))
    minutes=$(((total % 3600) / 60))
    seconds=$((total % 60))
    printf '%sd %sh %sm %ss' "$days" "$hours" "$minutes" "$seconds"
    return 0
  fi

  printf '%s' 'unknown'
}

lin_detect_package_manager() {
  local candidate
  for candidate in apt dnf yum pacman zypper apk microdnf; do
    if lin_command_exists "$candidate"; then
      printf '%s' "$candidate"
      return 0
    fi
  done

  printf '%s' 'unknown'
}

lin_csv_row() {
  local field output=()
  for field in "$@"; do
    output+=("$(lin_csv_escape "$field")")
  done
  (IFS=,; printf '%s\n' "${output[*]}")
}

lin_report_header() {
  local tool="$1"
  local generated_at="$2"
  local host="$3"

  printf '{\n'
  printf '  "schemaVersion": "1.0",\n'
  printf '  "tool": "%s",\n' "$(lin_json_escape "$tool")"
  printf '  "generatedAt": "%s",\n' "$(lin_json_escape "$generated_at")"
  printf '  "host": "%s",\n' "$(lin_json_escape "$host")"
}

lin_report_footer() {
  printf '}\n'
}

lin_initialize_tool "${BASH_SOURCE[1]:-${BASH_SOURCE[0]}}"
