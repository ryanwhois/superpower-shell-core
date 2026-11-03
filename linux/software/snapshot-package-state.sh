#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Snapshot package-manager state without making changes.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "snapshot-package-state" "linux-package-state-snapshot.json")"
OUTPUT_CSV="$(lin_output_path "snapshot-package-state" "linux-package-state-snapshot.csv")"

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
      cat <<'EOF'
Usage: snapshot-package-state.sh [--output-json FILE] [--output-csv FILE]
EOF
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

add_row() {
  local category="$1"
  local item="$2"
  local status="$3"
  local details="$4"
  local recommendation="$5"
  local source="$6"
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$category")" \
    "$(lin_squash_ws "$item")" \
    "$(lin_squash_ws "$status")" \
    "$(lin_squash_ws "$details")" \
    "$(lin_squash_ws "$recommendation")" \
    "$(lin_squash_ws "$source")" >> "$TMP_ROWS"
}

count_lines() {
  local input="$1"
  if [[ -z "$input" ]]; then
    printf '0'
  else
    printf '%s' "$input" | grep -c '^' || true
  fi
}

scan_dpkg_state() {
  if ! lin_command_exists dpkg-query; then
    add_row "package-manager" "dpkg" "SKIPPED" "dpkg-query unavailable" "Package state snapshot is partial." "command -v dpkg-query"
    return 0
  fi

  local installed_count held_count residual_count broken_count
  installed_count="$(dpkg-query -W -f='${binary:Package}\n' 2>/dev/null | grep -c '^' || true)"
  held_count="$(apt-mark showhold 2>/dev/null | grep -c '^' || true)"
  residual_count="$(dpkg -l 2>/dev/null | awk '/^rc/ {count++} END {print count+0}')"
  broken_count="$(dpkg --audit 2>/dev/null | grep -c '^' || true)"

  add_row "package-manager" "dpkg" "OK" "installed-packages=$installed_count" "Track held and residual packages over time." "dpkg-query"
  add_row "package-state" "held-packages" "$( [[ "$held_count" -gt 0 ]] && echo WARNING || echo OK )" "held-packages=$held_count" "Held packages may block upgrades." "apt-mark"
  add_row "package-state" "residual-config" "$( [[ "$residual_count" -gt 0 ]] && echo WARNING || echo OK )" "residual-config-packages=$residual_count" "Residual config packages are candidates for review." "dpkg -l"
  add_row "package-state" "broken-packages" "$( [[ "$broken_count" -gt 0 ]] && echo WARNING || echo OK )" "broken-package-notes=$broken_count" "Investigate package repair before relying on the host." "dpkg --audit"
}

scan_snap_state() {
  if ! lin_command_exists snap; then
    add_row "package-manager" "snap" "SKIPPED" "snap unavailable" "Snap state not inspected." "command -v snap"
    return 0
  fi

  local snap_count
  snap_count="$(snap list 2>/dev/null | awk 'NR>1 {count++} END {print count+0}')"
  add_row "package-manager" "snap" "INFO" "snap-packages=$snap_count" "Review confinement and auto-refresh posture separately." "snap list"
}

scan_flatpak_state() {
  if ! lin_command_exists flatpak; then
    add_row "package-manager" "flatpak" "SKIPPED" "flatpak unavailable" "Flatpak state not inspected." "command -v flatpak"
    return 0
  fi

  local flatpak_count
  flatpak_count="$(flatpak list 2>/dev/null | awk 'NR>0 {count++} END {print count+0}')"
  add_row "package-manager" "flatpak" "INFO" "flatpak-apps=$flatpak_count" "Review remote provenance and sandbox permissions." "flatpak list"
}

scan_rpm_state() {
  if ! lin_command_exists rpm; then
    add_row "package-manager" "rpm" "SKIPPED" "rpm unavailable" "RPM state not inspected." "command -v rpm"
    return 0
  fi

  local rpm_count
  rpm_count="$(rpm -qa 2>/dev/null | grep -c '^' || true)"
  add_row "package-manager" "rpm" "INFO" "rpm-packages=$rpm_count" "Cross-check package provenance and update policy." "rpm -qa"
}

write_csv() {
  {
    lin_csv_row "Category" "Item" "Status" "Details" "Recommendation" "Source"
    while IFS=$'\t' read -r category item status details recommendation source; do
      [[ -z "${category:-}" ]] && continue
      lin_csv_row "$category" "$item" "$status" "$details" "$recommendation" "$source"
    done < "$TMP_ROWS"
  } > "$OUTPUT_CSV"
}

write_json() {
  local generated_at host total warning info skipped ok
  generated_at="$(lin_now_utc)"
  host="$(lin_host)"
  total="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
  warning="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
  info="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
  skipped="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
  ok="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"

  {
    lin_report_header "snapshot-package-state" "$generated_at" "$host"
    printf '  "summary": {\n'
    printf '    "findings": %s,\n' "$total"
    printf '    "ok": %s,\n' "$ok"
    printf '    "info": %s,\n' "$info"
    printf '    "warning": %s,\n' "$warning"
    printf '    "skipped": %s\n' "$skipped"
    printf '  },\n'
    printf '  "findings": [\n'
    first=1
    while IFS=$'\t' read -r category item status details recommendation source; do
      [[ -z "${category:-}" ]] && continue
      if [[ $first -eq 0 ]]; then
        printf ',\n'
      fi
      first=0
      printf '    {"category":"%s","item":"%s","status":"%s","details":"%s","recommendation":"%s","source":"%s"}' \
        "$(lin_json_escape "$category")" \
        "$(lin_json_escape "$item")" \
        "$(lin_json_escape "$status")" \
        "$(lin_json_escape "$details")" \
        "$(lin_json_escape "$recommendation")" \
        "$(lin_json_escape "$source")"
    done < "$TMP_ROWS"
    printf '\n'
    printf '  ]\n'
    lin_report_footer
  } > "$OUTPUT_JSON"
}

main() {
  lin_log_info "Snapshotting package-manager state"
  scan_dpkg_state
  scan_snap_state
  scan_flatpak_state
  scan_rpm_state
  write_csv
  write_json
  lin_log_ok "Package state exported to $OUTPUT_JSON and $OUTPUT_CSV"
}

main "$@"
