#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Investigate installed programs/packages across common Linux managers.
# Outputs JSON and CSV with basic parity to Windows inventory tooling.

OUTPUT_JSON="$(lin_output_path "invest-installed-programs" "linux-program-inventory.json")"
OUTPUT_CSV="$(lin_output_path "invest-installed-programs" "linux-program-inventory.csv")"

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
TMP_FILE="$(mktemp)"
trap 'rm -f "$TMP_FILE"' EXIT

echo "Id,Name,Version,Source,EntryState,SuggestedAction" > "$OUTPUT_CSV"

append_row() {
  local id="$1"
  local name="$2"
  local version="$3"
  local source="$4"
  local state="$5"
  local action="$6"
  printf '%s|%s|%s|%s|%s|%s\n' "$id" "$name" "$version" "$source" "$state" "$action" >> "$TMP_FILE"
  printf '"%s","%s","%s","%s","%s","%s"\n' "$id" "$name" "$version" "$source" "$state" "$action" >> "$OUTPUT_CSV"
}

if command -v dpkg-query >/dev/null 2>&1; then
  while IFS=$'\t' read -r pkg ver; do
    [[ -z "$pkg" ]] && continue
    append_row "$pkg" "$pkg" "$ver" "dpkg" "Healthy" "Keep"
  done < <(dpkg-query -W -f='${binary:Package}\t${Version}\n' 2>/dev/null)
fi

if command -v rpm >/dev/null 2>&1; then
  while IFS=$'\t' read -r pkg ver; do
    [[ -z "$pkg" ]] && continue
    append_row "$pkg" "$pkg" "$ver" "rpm" "Healthy" "Keep"
  done < <(rpm -qa --qf '%{NAME}\t%{VERSION}-%{RELEASE}\n' 2>/dev/null)
fi

if command -v snap >/dev/null 2>&1; then
  while read -r name ver _; do
    [[ "$name" == "Name" || -z "$name" ]] && continue
    append_row "$name" "$name" "$ver" "snap" "Healthy" "Keep"
  done < <(snap list 2>/dev/null)
fi

if command -v flatpak >/dev/null 2>&1; then
  while IFS=$'\t' read -r app ref origin install; do
    [[ -z "$app" ]] && continue
    append_row "$ref" "$app" "$install" "flatpak" "Healthy" "Keep"
  done < <(flatpak list --columns=application,ref,origin,installation 2>/dev/null)
fi

# Residual config packages on Debian/Ubuntu show as rc and can be cleaned with purge.
if command -v dpkg >/dev/null 2>&1; then
  while read -r status pkg _; do
    if [[ "$status" == "rc" && -n "$pkg" ]]; then
      append_row "$pkg" "$pkg" "n/a" "dpkg" "ResidualConfig" "ReviewForPurge"
    fi
  done < <(dpkg -l 2>/dev/null | awk '/^rc/{print $1" "$2" "$3}')
fi

TOTAL=$(wc -l < "$TMP_FILE" | tr -d ' ')
RESIDUAL=$(grep -c 'ResidualConfig' "$TMP_FILE" || true)
HOSTNAME_VALUE="$(hostname)"
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

{
  echo '{'
  echo '  "schemaVersion": "1.0",'
  echo '  "tool": "invest-installed-programs",'
  echo "  \"generatedAt\": \"$GENERATED_AT\","
  echo "  \"host\": \"$HOSTNAME_VALUE\","
  echo '  "summary": {'
  echo "    \"totalEntries\": $TOTAL,"
  echo "    \"residualConfigEntries\": $RESIDUAL"
  echo '  },'
  echo '  "findings": ['
  first=1
  while IFS='|' read -r id name version source state action; do
    safe_id=${id//"/\\"}
    safe_name=${name//"/\\"}
    safe_version=${version//"/\\"}
    safe_source=${source//"/\\"}
    safe_state=${state//"/\\"}
    safe_action=${action//"/\\"}
    if [[ $first -eq 0 ]]; then
      echo '    ,'
    fi
    first=0
    printf '    {"id":"%s","name":"%s","version":"%s","source":"%s","entryState":"%s","suggestedAction":"%s"}' \
      "$safe_id" "$safe_name" "$safe_version" "$safe_source" "$safe_state" "$safe_action"
    echo
  done < "$TMP_FILE"
  echo '  ]'
  echo '}'
} > "$OUTPUT_JSON"

echo "Inventory exported to $OUTPUT_JSON and $OUTPUT_CSV"
