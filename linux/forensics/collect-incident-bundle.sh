#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Collect a read-only incident response bundle into a local directory.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_DIR="$SPS_OUTPUT_ROOT/collect-incident-bundle"
MANIFEST_JSON=""
LIMIT_LINES=200

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir)
      OUTPUT_DIR="$2"
      shift 2
      ;;
    --manifest-json)
      MANIFEST_JSON="$2"
      shift 2
      ;;
    --limit-lines)
      LIMIT_LINES="$2"
      shift 2
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$MANIFEST_JSON" "$OUTPUT_DIR"
[[ -n "$MANIFEST_JSON" ]] || MANIFEST_JSON="$OUTPUT_DIR/manifest.json"
mkdir -p "$OUTPUT_DIR"

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"
TMP_MANIFEST="$(mktemp)"
trap 'rm -f "$TMP_MANIFEST"' EXIT

add_manifest() {
  printf '%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" >> "$TMP_MANIFEST"
}

capture_command() {
  local name="$1"
  local filename="$2"
  shift 2
  local path="$OUTPUT_DIR/$filename"
  if "$@" >"$path" 2>&1; then
    add_manifest "artifact" "$name" "OK" "$filename"
  else
    add_manifest "artifact" "$name" "WARNING" "$filename"
  fi
}

capture_file() {
  local name="$1"
  local source="$2"
  local filename="$3"
  local path="$OUTPUT_DIR/$filename"
  if [[ -r "$source" ]]; then
    cp -f "$source" "$path"
    add_manifest "artifact" "$name" "OK" "$filename"
  else
    add_manifest "artifact" "$name" "SKIPPED" "$filename"
  fi
}

capture_command "hostname" "hostname.txt" hostname
capture_command "kernel" "uname.txt" uname -a
capture_command "uptime" "uptime.txt" uptime
capture_command "users" "who.txt" who
capture_command "processes" "ps.txt" ps -ef
capture_command "listeners" "ss-listeners.txt" ss -H -lntup
capture_command "connections" "ss-established.txt" ss -H -tan state established
capture_command "mounts" "mount.txt" mount
capture_command "df" "df.txt" df -hT
capture_command "journal" "journal.txt" journalctl -n "$LIMIT_LINES" --no-pager
capture_command "crontab" "crontab.txt" sh -c 'crontab -l 2>/dev/null || true'

capture_file "os-release" /etc/os-release "os-release.txt"
capture_file "passwd" /etc/passwd "passwd.txt"
capture_file "group" /etc/group "group.txt"

TOTAL_ARTIFACTS="$(wc -l < "$TMP_MANIFEST" | tr -d ' ')"

{
  lin_report_header "collect-incident-bundle" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "outputDir": "%s",\n' "$(lin_json_escape "$OUTPUT_DIR")"
  printf '    "artifacts": %s\n' "$TOTAL_ARTIFACTS"
  printf '  },\n'
  printf '  "artifacts": [\n'
  first=1
  while IFS=$'\t' read -r category name status path; do
    [[ -z "${category:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"category":"%s","name":"%s","status":"%s","path":"%s"}' \
      "$(lin_json_escape "$category")" \
      "$(lin_json_escape "$name")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$path")"
  done < "$TMP_MANIFEST"
  printf '\n  ]\n'
  printf '}\n'
} > "$MANIFEST_JSON"

lin_log_ok "Incident bundle written to $OUTPUT_DIR"
