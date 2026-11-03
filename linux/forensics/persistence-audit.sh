#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
IFS=$'\n\t'

OUTPUT_JSON="$(lin_output_path "persistence-audit" "linux-persistence-audit.json")"
OUTPUT_CSV="$(lin_output_path "persistence-audit" "linux-persistence-audit.csv")"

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

HOSTNAME_VALUE="$(hostname 2>/dev/null || uname -n)"
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
SCAN_COUNT=0
INFO_COUNT=0
WARNING_COUNT=0
SKIPPED_COUNT=0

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
    INFO) INFO_COUNT=$((INFO_COUNT + 1)) ;;
    WARNING) WARNING_COUNT=$((WARNING_COUNT + 1)) ;;
    SKIPPED) SKIPPED_COUNT=$((SKIPPED_COUNT + 1)) ;;
  esac
  SCAN_COUNT=$((SCAN_COUNT + 1))

  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$category" "$name" "$status" "$details" "$recommendation" "$source" >> "$TMP_FINDINGS"
}

scan_line_file() {
  local category="$1"
  local file="$2"
  local source="$3"
  local line
  local lowered
  local suspicious_regex='(curl|wget|nc[[:space:]]|netcat|socat|/dev/shm|/tmp/|base64|python[[:space:]]-c|perl[[:space:]]-e|bash[[:space:]]-c|sh[[:space:]]-c|nohup|mkfifo|/dev/tcp|chattr|chmod[[:space:]]+\+x|systemctl[[:space:]]+enable|service[[:space:]].*enable|@reboot|ExecStart|ExecStartPre|ExecStartPost|OnBootSec|OnUnitActiveSec|WantedBy|Autostart)'

  [[ -r "$file" ]] || return 0

  while IFS= read -r line; do
    lowered="${line,,}"
    if [[ "$lowered" =~ $suspicious_regex ]]; then
      add_finding "$category" "$file" "WARNING" "$line" "Inspect for unauthorized persistence or remote payload staging." "$source"
    fi
  done < <(grep -nE '.' "$file" 2>/dev/null || true)
}

scan_pattern_file() {
  local category="$1"
  local file="$2"
  local source="$3"
  local pattern='(^[^#[:space:]]|^[[:space:]]*@reboot|Exec(Start|StartPre|StartPost|Reload)|OnBootSec|OnUnitActiveSec|WantedBy|EnvironmentFile|PathChanged|PathExists|Autostart|X-GNOME-Autostart-enabled)'
  local entry
  local line
  local lowered

  [[ -r "$file" ]] || return 0

  while IFS= read -r entry; do
    line="${entry#*:}"
    lowered="${line,,}"
    if [[ "$lowered" =~ (curl|wget|nc[[:space:]]|netcat|socat|/dev/shm|/tmp/|base64|python[[:space:]]-c|perl[[:space:]]-e|bash[[:space:]]-c|sh[[:space:]]-c|nohup|mkfifo|/dev/tcp|chattr|chmod[[:space:]]+\+x|systemctl[[:space:]]+enable|service[[:space:]].*enable) ]]; then
      add_finding "$category" "$file:${entry%%:*}" "WARNING" "$line" "Inspect for unauthorized persistence or payload staging." "$source"
    else
      add_finding "$category" "$file:${entry%%:*}" "INFO" "$line" "Scheduled or startup entry observed." "$source"
    fi
  done < <(grep -nE "$pattern" "$file" 2>/dev/null || true)
}

scan_text_glob() {
  local category="$1"
  local source_root="$2"
  local file

  for file in "$source_root"; do
    [[ -e "$file" ]] || continue
    if [[ -f "$file" ]]; then
      scan_pattern_file "$category" "$file" "$file"
    fi
  done
}

scan_pattern_file "cron" "/etc/crontab" "/etc/crontab"
for path in /etc/cron.d/* /var/spool/cron/* /var/spool/cron/crontabs/*; do
  [[ -e "$path" ]] || continue
  scan_pattern_file "cron" "$path" "$path"
done

if command -v crontab >/dev/null 2>&1; then
  user_crontab="$(crontab -l 2>/dev/null || true)"
  if [[ -n "$user_crontab" ]]; then
    while IFS= read -r line; do
      [[ -z "$line" || "$line" == \#* ]] && continue
      lowered="${line,,}"
      if [[ "$lowered" =~ (curl|wget|nc[[:space:]]|netcat|socat|/dev/shm|/tmp/|base64|python[[:space:]]-c|perl[[:space:]]-e|bash[[:space:]]-c|sh[[:space:]]-c|nohup|mkfifo|/dev/tcp|chattr|chmod[[:space:]]+\+x) ]]; then
        add_finding "cron" "crontab -l" "WARNING" "$line" "Inspect the user cron job for suspicious behavior." "crontab"
      else
        add_finding "cron" "crontab -l" "INFO" "$line" "User cron entry observed." "crontab"
      fi
    done <<< "$user_crontab"
  fi
else
  add_finding "tooling" "crontab" "SKIPPED" "crontab command unavailable" "Install cron tools to inspect user scheduled tasks." "command -v crontab"
fi

for unit_root in /etc/systemd/system /usr/lib/systemd/system /lib/systemd/system; do
  [[ -d "$unit_root" ]] || continue
  while IFS= read -r unit_file; do
    [[ -r "$unit_file" ]] || continue
    scan_pattern_file "systemd" "$unit_file" "$unit_file"
  done < <(find "$unit_root" -maxdepth 2 -type f \( -name '*.service' -o -name '*.timer' -o -name '*.path' -o -name '*.socket' \) 2>/dev/null || true)
done

for rc_file in /etc/rc.local /etc/profile /etc/bash.bashrc /etc/profile.d/*.sh "$HOME/.profile" "$HOME/.bashrc" "$HOME/.bash_profile" "$HOME/.config/autostart/"*.desktop; do
  [[ -e "$rc_file" ]] || continue
  scan_pattern_file "startup" "$rc_file" "$rc_file"
done

TOTAL_FINDINGS="$(wc -l < "$TMP_FINDINGS" | tr -d ' ')"
if [[ "$TOTAL_FINDINGS" == "0" ]]; then
  add_finding "summary" "no-findings" "INFO" "No obvious persistence entries matched the scan rules." "Review the system manually if a deeper sweep is needed." "persistence-audit"
  TOTAL_FINDINGS=1
fi

{
  printf '{\n'
  printf '  "schemaVersion": "1.0",\n'
  printf '  "tool": "persistence-audit",\n'
  printf '  "generatedAt": "%s",\n' "$(json_escape "$GENERATED_AT")"
  printf '  "host": "%s",\n' "$(json_escape "$HOSTNAME_VALUE")"
  printf '  "summary": {\n'
  printf '    "scannedMatches": %s,\n' "$SCAN_COUNT"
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

echo "Persistence audit exported to $OUTPUT_JSON and $OUTPUT_CSV"
