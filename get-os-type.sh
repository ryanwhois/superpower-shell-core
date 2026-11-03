#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42
#
# SYNOPSIS
#   Detect and report the current operating system type, version, and architecture.
# DESCRIPTION
#   Identifies the OS family (Linux, macOS/Darwin, or other POSIX), distro label,
#   kernel version, and CPU architecture. Writes a human-readable summary to
#   stdout by default, or a JSON object when --json is passed.
#   Exits 0 on success; 1 if detection encounters a fatal error.
# USAGE
#   ./get-os-type.sh [--json]
# OUTPUTS
#   Console table (default) or JSON object with keys: osFamily, osVersion,
#   architecture, hostname, kernel, generatedAt.

set -euo pipefail

# ---------------------------------------------------------------------------
# Bootstrap shared helpers from the Linux utilities library.
# The common.sh path is resolved relative to this script's location so that
# the script works regardless of the caller's working directory.
# ---------------------------------------------------------------------------
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# shellcheck disable=SC1091
source "$SCRIPT_DIR/linux/utils/common.sh"

# ---------------------------------------------------------------------------
# Argument Parsing
# ---------------------------------------------------------------------------
OUTPUT_JSON=false

while [[ $# -gt 0 ]]; do
  case "$1" in
    --json)
      OUTPUT_JSON=true
      shift
      ;;
    -h|--help)
      sed -n '/^# SYNOPSIS/,/^[^#]/{ /^[^#]/d; s/^# \{0,2\}//; p }' "${BASH_SOURCE[0]}"
      exit 0
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done

# ---------------------------------------------------------------------------
# OS Family Detection
# uname -s returns the kernel name: Linux, Darwin, MINGW64_NT-*, etc.
# ---------------------------------------------------------------------------
detect_os_family() {
  local kernel
  kernel="$(uname -s 2>/dev/null || printf '%s' 'Unknown')"

  case "$kernel" in
    Linux)   printf '%s' 'Linux'  ;;
    Darwin)  printf '%s' 'macOS'  ;;
    CYGWIN*) printf '%s' 'Windows (Cygwin)' ;;
    MINGW*)  printf '%s' 'Windows (MinGW/Git Bash)' ;;
    MSYS*)   printf '%s' 'Windows (MSYS)' ;;
    *)       printf '%s' "$kernel" ;;
  esac
}

# Returns the human-readable OS / distro label.
detect_os_version() {
  local family="$1"

  case "$family" in
    Linux)
      # lin_detect_os_release reads /etc/os-release or falls back to lsb_release.
      lin_detect_os_release
      ;;
    macOS)
      # sw_vers gives the branded product name and version (e.g. "macOS 14.4.1").
      if lin_command_exists sw_vers; then
        local name version
        name="$(sw_vers -productName 2>/dev/null | xargs || printf '%s' 'macOS')"
        version="$(sw_vers -productVersion 2>/dev/null | xargs || printf '')"
        printf '%s %s' "$name" "$version"
      else
        uname -sr 2>/dev/null || printf '%s' 'macOS (unknown version)'
      fi
      ;;
    *)
      uname -sr 2>/dev/null || printf '%s' 'Unknown'
      ;;
  esac
}

# ---------------------------------------------------------------------------
# Collect Facts
# ---------------------------------------------------------------------------
OS_FAMILY="$(detect_os_family)"
OS_VERSION="$(detect_os_version "$OS_FAMILY")"
KERNEL="$(lin_detect_kernel)"
ARCHITECTURE="$(uname -m 2>/dev/null || printf '%s' 'unknown')"
HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

# ---------------------------------------------------------------------------
# Output
# ---------------------------------------------------------------------------
if [[ "$OUTPUT_JSON" == true ]]; then
  printf '{\n'
  printf '  "osFamily":     "%s",\n' "$(lin_json_escape "$OS_FAMILY")"
  printf '  "osVersion":    "%s",\n' "$(lin_json_escape "$OS_VERSION")"
  printf '  "kernel":       "%s",\n' "$(lin_json_escape "$KERNEL")"
  printf '  "architecture": "%s",\n' "$(lin_json_escape "$ARCHITECTURE")"
  printf '  "hostname":     "%s",\n' "$(lin_json_escape "$HOSTNAME_VALUE")"
  printf '  "generatedAt":  "%s"\n'  "$(lin_json_escape "$GENERATED_AT")"
  printf '}\n'
else
  printf '\n'
  printf '  OS Type Detection\n'
  printf '  -----------------------------------------\n'
  printf '  %-18s %s\n' 'OS Family:'     "$OS_FAMILY"
  printf '  %-18s %s\n' 'OS Version:'    "$OS_VERSION"
  printf '  %-18s %s\n' 'Kernel:'        "$KERNEL"
  printf '  %-18s %s\n' 'Architecture:'  "$ARCHITECTURE"
  printf '  %-18s %s\n' 'Hostname:'      "$HOSTNAME_VALUE"
  printf '  %-18s %s\n' 'Generated At:'  "$GENERATED_AT"
  printf '\n'
fi
