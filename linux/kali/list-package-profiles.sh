#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Summarize the logical package profiles used across the Kali workflow without
# making any host changes.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "list-package-profiles" "linux-package-profiles.json")"
OUTPUT_CSV="$(lin_output_path "list-package-profiles" "linux-package-profiles.csv")"

CORE_PACKAGES=(bash ca-certificates curl jq openssl procps iproute2 iputils-ping net-tools lsof)
RECON_PACKAGES=(dnsutils dnsrecon netcat-traditional nikto nmap socat whatweb whois)
BLUE_TEAM_PACKAGES=(lynis rkhunter yara)
PURPLE_PACKAGES=(logger systemd-container inotify-tools)
HARDENING_PACKAGES=(auditd auditd-plugins sudo aide apparmor)
FORENSICS_PACKAGES=(rsync tar gzip bzip2 xz-utils file)

PROFILES=(
  "core|Baseline runtime and inspection tooling|${CORE_PACKAGES[*]}"
  "recon|Authorized metadata collection and exposure review|${RECON_PACKAGES[*]}"
  "blue-team|Host triage and defensive assessment|${BLUE_TEAM_PACKAGES[*]}"
  "purple-team|Benign validation and telemetry exercises|${PURPLE_PACKAGES[*]}"
  "hardening|Policy and posture review helpers|${HARDENING_PACKAGES[*]}"
  "forensics|Read-only evidence collection helpers|${FORENSICS_PACKAGES[*]}"
)

TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

add_row() {
  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$1")" \
    "$(lin_squash_ws "$2")" \
    "$(lin_squash_ws "$3")" \
    "$(lin_squash_ws "$4")" \
    "$(lin_squash_ws "$5")" >> "$TMP_ROWS"
}

profile_count=0
for entry in "${PROFILES[@]}"; do
  IFS='|' read -r name description packages <<< "$entry"
  set -- $packages
  package_count=$#
  add_row "$name" "$description" "$package_count" "$packages" "Logical Kali profile"
  profile_count=$((profile_count + 1))
done

HOSTNAME_VALUE="$(lin_host)"
GENERATED_AT="$(lin_now_utc)"

{
  lin_report_header "list-package-profiles" "$GENERATED_AT" "$HOSTNAME_VALUE"
  printf '  "summary": {\n'
  printf '    "profiles": %s\n' "$profile_count"
  printf '  },\n'
  printf '  "profiles": [\n'
  first=1
  while IFS=$'\t' read -r name description package_count packages recommendation; do
    [[ -z "${name:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"name":"%s","description":"%s","packageCount":%s,"packages":"%s","recommendation":"%s"}' \
      "$(lin_json_escape "$name")" \
      "$(lin_json_escape "$description")" \
      "$package_count" \
      "$(lin_json_escape "$packages")" \
      "$(lin_json_escape "$recommendation")"
  done < "$TMP_ROWS"
  printf '\n  ]\n}\n'
} > "$OUTPUT_JSON"

{
  lin_csv_row "Name" "Description" "PackageCount" "Packages" "Recommendation"
  while IFS=$'\t' read -r name description package_count packages recommendation; do
    [[ -z "${name:-}" ]] && continue
    lin_csv_row "$name" "$description" "$package_count" "$packages" "$recommendation"
  done < "$TMP_ROWS"
} > "$OUTPUT_CSV"

lin_log_ok "Package profiles exported to $OUTPUT_JSON and $OUTPUT_CSV"
