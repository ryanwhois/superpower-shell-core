#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit filesystem permissions with bounded searches for world-writable and SUID/SGID exposure.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-filesystem-permissions" "linux-filesystem-permissions-audit.json")"
OUTPUT_CSV="$(lin_output_path "audit-filesystem-permissions" "linux-filesystem-permissions-audit.csv")"
MAX_FINDINGS=200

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
    --max-findings)
      MAX_FINDINGS="$2"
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

record_path() {
  local category="$1"
  local path="$2"
  local status="$3"
  local details="$4"
  local recommendation="$5"
  local source="$6"
  if [[ "$(wc -l < "$TMP_ROWS" | tr -d ' ')" -ge "$MAX_FINDINGS" ]]; then
    return 0
  fi
  append_row "$category" "$path" "$status" "$details" "$recommendation" "$source"
}

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

for root in / /etc /usr /opt /var /home; do
  [[ -d "$root" ]] || continue
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    record_path "world-writable" "$entry" "WARNING" "World-writable path detected" "Review whether write access should be restricted." "find -xdev"
  done < <(find "$root" -xdev -type d -perm -0002 2>/dev/null | head -n "$MAX_FINDINGS" || true)
done

for root in /bin /sbin /usr/bin /usr/sbin /usr/local/bin /usr/local/sbin /opt; do
  [[ -d "$root" ]] || continue
  while IFS= read -r entry; do
    [[ -z "$entry" ]] && continue
    record_path "suid-sgid" "$entry" "WARNING" "SUID/SGID bit set" "Confirm privileged binaries are required and current." "find -xdev"
  done < <(find "$root" -xdev \( -perm -4000 -o -perm -2000 \) -type f 2>/dev/null | head -n "$MAX_FINDINGS" || true)
done

if lin_command_exists stat; then
  record_path "tooling" "stat" "OK" "stat available for manual permission review" "Useful for deeper inspection of individual files." "command -v stat"
fi

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"

{
  lin_report_header "audit-filesystem-permissions" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "warnings": %s\n' "$WARNING_COUNT"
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

lin_log_ok "Filesystem permission audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
