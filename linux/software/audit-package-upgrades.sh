#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
OUTPUT_JSON="$(lin_output_path "audit-package-upgrades" "linux-package-upgrades.json")"
OUTPUT_CSV="$(lin_output_path "audit-package-upgrades" "linux-package-upgrades.csv")"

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

echo "Name,CurrentVersion,AvailableVersion,Source,BreakingRisk,SuggestedAction" > "$OUTPUT_CSV"

major_version() {
  local input="$1"
  local major
  major=$(echo "$input" | sed -E 's/^[^0-9]*([0-9]+).*/\1/')
  if [[ -z "$major" || "$major" == "$input" ]]; then
    echo -1
  else
    echo "$major"
  fi
}

append_upgrade() {
  local name="$1"
  local current="$2"
  local available="$3"
  local source="$4"

  local current_major available_major risk action
  current_major=$(major_version "$current")
  available_major=$(major_version "$available")
  risk="Low"
  action="SafeToSchedule"
  if [[ "$current_major" -ge 0 && "$available_major" -gt "$current_major" ]]; then
    risk="Medium"
    action="StageAndValidateBeforeProd"
  fi

  printf '%s|%s|%s|%s|%s|%s\n' "$name" "$current" "$available" "$source" "$risk" "$action" >> "$TMP_FILE"
  printf '"%s","%s","%s","%s","%s","%s"\n' "$name" "$current" "$available" "$source" "$risk" "$action" >> "$OUTPUT_CSV"
}

if command -v apt >/dev/null 2>&1; then
  while read -r line; do
    [[ -z "$line" || "$line" == Listing* ]] && continue
    name=$(echo "$line" | cut -d/ -f1)
    available=$(echo "$line" | awk '{print $2}')
    current=$(echo "$line" | sed -E 's/.*\[upgradable from: ([^]]+)\].*/\1/')
    append_upgrade "$name" "$current" "$available" "apt"
  done < <(apt list --upgradable 2>/dev/null || true)
fi

if command -v dnf >/dev/null 2>&1; then
  while read -r name version repo; do
    [[ -z "$name" || "$name" == Last* || "$name" == Obsoleting* || "$name" == Security:* ]] && continue
    base_name=$(echo "$name" | sed -E 's/\.[^.]+$//')
    current=$(rpm -q --qf '%{VERSION}-%{RELEASE}' "$base_name" 2>/dev/null || echo "unknown")
    append_upgrade "$base_name" "$current" "$version" "dnf"
  done < <(dnf check-update -q 2>/dev/null || true)
fi

if command -v checkupdates >/dev/null 2>&1; then
  while read -r pkg current available; do
    [[ -z "$pkg" ]] && continue
    append_upgrade "$pkg" "$current" "$available" "pacman"
  done < <(checkupdates 2>/dev/null | awk '{print $1" "$2" "$4}' || true)
fi

if command -v snap >/dev/null 2>&1; then
  while read -r name current available _; do
    [[ "$name" == Name || -z "$name" ]] && continue
    append_upgrade "$name" "$current" "$available" "snap"
  done < <(snap refresh --list 2>/dev/null || true)
fi

if command -v flatpak >/dev/null 2>&1; then
  while IFS=$'\t' read -r name appid current available _; do
    [[ -z "$name" || "$name" == "Name" ]] && continue
    append_upgrade "$name" "$current" "$available" "flatpak"
  done < <(flatpak remote-ls --updates --columns=name,application,version,branch,origin 2>/dev/null || true)
fi

TOTAL=$(wc -l < "$TMP_FILE" | tr -d ' ')
MEDIUM=$(grep -c '|Medium|' "$TMP_FILE" || true)
HOSTNAME_VALUE="$(hostname)"
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"

{
  echo '{'
  echo '  "schemaVersion": "1.0",'
  echo '  "tool": "audit-package-upgrades",'
  echo "  \"generatedAt\": \"$GENERATED_AT\","
  echo "  \"host\": \"$HOSTNAME_VALUE\","
  echo '  "summary": {'
  echo "    \"totalUpgrades\": $TOTAL,"
  echo "    \"majorVersionRisks\": $MEDIUM"
  echo '  },'
  echo '  "findings": ['
  first=1
  while IFS='|' read -r name current available source risk action; do
    safe_name=${name//"/\\"}
    safe_current=${current//"/\\"}
    safe_available=${available//"/\\"}
    safe_source=${source//"/\\"}
    safe_risk=${risk//"/\\"}
    safe_action=${action//"/\\"}
    if [[ $first -eq 0 ]]; then
      echo '    ,'
    fi
    first=0
    printf '    {"name":"%s","currentVersion":"%s","availableVersion":"%s","source":"%s","breakingRisk":"%s","suggestedAction":"%s"}' \
      "$safe_name" "$safe_current" "$safe_available" "$safe_source" "$safe_risk" "$safe_action"
    echo
  done < "$TMP_FILE"
  echo '  ]'
  echo '}'
} > "$OUTPUT_JSON"

echo "Upgrade audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
