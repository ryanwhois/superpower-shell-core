#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Check whether the current environment has the prerequisites and key scripts
# needed for the Linux security toolkit to run cleanly on a Kali-like host.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "toolkit-self-check" "linux-toolkit-self-check.json")"
OUTPUT_CSV="$(lin_output_path "toolkit-self-check" "linux-toolkit-self-check.csv")"
SCRIPT_ROOT="linux"

usage() {
  cat <<'EOF'
Usage: toolkit-self-check.sh [options]
  --output-json FILE
  --output-csv FILE
  --script-root PATH
EOF
}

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
    --script-root)
      SCRIPT_ROOT="$2"
      shift 2
      ;;
    -h|--help)
      usage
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

REQUIRED_TOOLS=(bash curl dig openssl jq ss ip logger sed awk grep stat sha256sum)
RECOMMENDED_TOOLS=(inotifywait lsof pgrep systemd-cat timeout)
CORE_SCRIPTS=(
  "$SCRIPT_ROOT/utils/common.sh"
  "$SCRIPT_ROOT/system/system-security-baseline.sh"
  "$SCRIPT_ROOT/system/audit-systemd-units.sh"
  "$SCRIPT_ROOT/system/audit-scheduled-activity.sh"
  "$SCRIPT_ROOT/network/network-triage.sh"
  "$SCRIPT_ROOT/network/audit-dns-resolver.sh"
  "$SCRIPT_ROOT/network/snapshot-socket-exposure.sh"
  "$SCRIPT_ROOT/hardening/audit-ssh-exposure.sh"
  "$SCRIPT_ROOT/hardening/audit-sudoers-posture.sh"
  "$SCRIPT_ROOT/hardening/audit-filesystem-permissions.sh"
  "$SCRIPT_ROOT/detection/process-ioc-scan.sh"
  "$SCRIPT_ROOT/detection/hunt-network-anomalies.sh"
  "$SCRIPT_ROOT/detection/scan-recent-executables.sh"
  "$SCRIPT_ROOT/forensics/persistence-audit.sh"
  "$SCRIPT_ROOT/forensics/collect-incident-bundle.sh"
  "$SCRIPT_ROOT/forensics/build-timeline-seed.sh"
  "$SCRIPT_ROOT/recon/authorized-surface-map.sh"
  "$SCRIPT_ROOT/recon/authorized-dns-enum.sh"
  "$SCRIPT_ROOT/recon/authorized-http-fingerprint.sh"
  "$SCRIPT_ROOT/recon/authorized-tls-review.sh"
  "$SCRIPT_ROOT/kali/bootstrap-kali-toolkit.sh"
  "$SCRIPT_ROOT/kali/toolkit-self-check.sh"
  "$SCRIPT_ROOT/kali/list-package-profiles.sh"
)

add_row() {
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" \
    "$(lin_squash_ws "$6")" >> "$TMP_ROWS"
}

os_release="$(lin_detect_os_release)"
package_manager="$(lin_detect_package_manager)"
kali_like=false
case "${os_release,,}" in
  *kali*|*debian*|*ubuntu*)
    kali_like=true
    ;;
esac

add_row "environment" "os-release" "INFO" "$os_release" "Distribution fingerprint captured." "os-release"
add_row "environment" "package-manager" "INFO" "$package_manager" "Package manager detection completed." "package-manager"

if [[ "$kali_like" == true ]]; then
  add_row "environment" "kali-compatible" "OK" "$os_release" "The host looks compatible with Kali-oriented tooling." "environment"
else
  add_row "environment" "kali-compatible" "WARNING" "$os_release" "The host does not look Kali-like, but many scripts may still run." "environment"
fi

for tool in "${REQUIRED_TOOLS[@]}"; do
  if lin_command_exists "$tool"; then
    add_row "tool" "$tool" "OK" "available" "Required tooling is present." "command -v"
  else
    add_row "tool" "$tool" "WARNING" "missing" "Install the missing prerequisite before running the full toolkit." "command -v"
  fi
done

for tool in "${RECOMMENDED_TOOLS[@]}"; do
  if lin_command_exists "$tool"; then
    add_row "tool" "$tool" "INFO" "available" "Optional helper is present." "command -v"
  else
    add_row "tool" "$tool" "SKIPPED" "missing" "Optional helper not found." "command -v"
  fi
done

for script in "${CORE_SCRIPTS[@]}"; do
  if [[ -f "$script" ]]; then
    add_row "script" "$script" "OK" "present" "Core toolkit script is available." "filesystem"
  else
    add_row "script" "$script" "WARNING" "missing" "Expected toolkit script is absent." "filesystem"
  fi
done

TOTAL_FINDINGS="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_ROWS" || true)"
INFO_COUNT="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
WARNING_COUNT="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"
HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

{
  lin_report_header "toolkit-self-check" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "kaliCompatible": %s,\n' "$kali_like"
  printf '    "packageManager": "%s",\n' "$(lin_json_escape "$package_manager")"
  printf '    "findings": %s,\n' "$TOTAL_FINDINGS"
  printf '    "ok": %s,\n' "$OK_COUNT"
  printf '    "info": %s,\n' "$INFO_COUNT"
  printf '    "warnings": %s,\n' "$WARNING_COUNT"
  printf '    "skipped": %s\n' "$SKIPPED_COUNT"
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
  printf '\n  ]\n}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Category" "Name" "Status" "Details" "Recommendation" "Source"
  while IFS=$'\t' read -r category name status details recommendation source; do
    [[ -z "${category:-}" ]] && continue
    lin_csv_row "$category" "$name" "$status" "$details" "$recommendation" "$source"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Toolkit self-check exported to $OUTPUT_JSON and $OUTPUT_CSV"
