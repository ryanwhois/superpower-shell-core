#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Audit APT repository posture without changing the host.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "audit-third-party-repos" "linux-third-party-repos.json")"
OUTPUT_CSV="$(lin_output_path "audit-third-party-repos" "linux-third-party-repos.csv")"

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
Usage: audit-third-party-repos.sh [--output-json FILE] [--output-csv FILE]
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

repo_is_official() {
  local value="${1,,}"
  case "$value" in
    *debian.org*|*security.ubuntu.com*|*archive.ubuntu.com*|*ubuntu.com*|*kali.org*|*kali.download*|*mirror.kali.org*|*kali-repo*|*packages.microsoft.com*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

repo_file_is_third_party() {
  local file="${1,,}"
  case "$file" in
    *debian*|*ubuntu*|*kali*)
      return 1
      ;;
    *)
      return 0
      ;;
  esac
}

scan_deb822_sources() {
  local file="$1"
  local uri="" signed_by="" status details recommendation

  while IFS= read -r line; do
    case "$line" in
      URIs:*)
        uri="${line#URIs: }"
        ;;
      Signed-By:*)
        signed_by="${line#Signed-By: }"
        ;;
      '')
        if [[ -n "$uri" ]]; then
          if repo_is_official "$uri"; then
            status="INFO"
            recommendation="Official distribution repository observed."
          else
            status="WARNING"
            recommendation="Review third-party origin, pinning, and update policy."
          fi
          details="uri=$uri"
          [[ -n "$signed_by" ]] && details="$details | signed-by=$signed_by"
          [[ -z "$signed_by" ]] && details="$details | unsigned-by-path"
          add_row "repo" "$file" "$status" "$details" "$recommendation" "$file"
        fi
        uri=""
        signed_by=""
        ;;
    esac
  done < "$file"

  if [[ -n "$uri" ]]; then
    if repo_is_official "$uri"; then
      status="INFO"
      recommendation="Official distribution repository observed."
    else
      status="WARNING"
      recommendation="Review third-party origin, pinning, and update policy."
    fi
    details="uri=$uri"
    [[ -n "$signed_by" ]] && details="$details | signed-by=$signed_by"
    [[ -z "$signed_by" ]] && details="$details | unsigned-by-path"
    add_row "repo" "$file" "$status" "$details" "$recommendation" "$file"
  fi
}

scan_repo_files() {
  local file line status details recommendation
  local -a sources=(
    /etc/apt/sources.list
    /etc/apt/sources.list.d/*.list
    /etc/apt/sources.list.d/*.sources
  )

  for file in "${sources[@]}"; do
    for expanded in $file; do
      [[ -r "$expanded" ]] || continue
      if [[ "$expanded" == *.sources ]]; then
        scan_deb822_sources "$expanded"
        continue
      fi
      while IFS= read -r line; do
        [[ -z "$line" || "$line" == \#* ]] && continue
        if [[ "$line" =~ ^(deb|deb-src)[[:space:]] ]]; then
          if repo_is_official "$line"; then
            status="INFO"
            recommendation="Official distribution repository observed."
          else
            status="WARNING"
            recommendation="Review third-party origin, pinning, and update policy."
          fi
          details="$line"
          if [[ "$line" != *signed-by=* ]]; then
            details="$details | unsigned-by-path"
          fi
          add_row "repo" "$expanded" "$status" "$details" "$recommendation" "$expanded"
        fi
      done < "$expanded"
    done
  done
}

scan_keyrings() {
  local file status details recommendation
  local found_legacy=false

  if [[ -r /etc/apt/trusted.gpg ]]; then
    found_legacy=true
    add_row "keys" "/etc/apt/trusted.gpg" "WARNING" "legacy trusted.gpg keyring present" "Prefer per-source signed-by keyrings." "/etc/apt/trusted.gpg"
  fi

  for file in /etc/apt/trusted.gpg.d/* /etc/apt/keyrings/*; do
    [[ -e "$file" ]] || continue
    if [[ -s "$file" ]]; then
      status="INFO"
      details="keyring file present"
      recommendation="Review whether the key is scoped to a specific repository."
      if [[ "$file" == *trusted.gpg.d* ]]; then
        status="INFO"
      fi
      add_row "keys" "$file" "$status" "$details" "$recommendation" "$file"
    fi
  done

  if [[ "$found_legacy" == false && ! -d /etc/apt/keyrings ]]; then
    add_row "keys" "apt-keyrings" "SKIPPED" "No APT keyring locations detected" "APT key inspection not available." "filesystem"
  fi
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
  local generated_at host total warnings info skipped
  generated_at="$(lin_now_utc)"
  host="$(lin_host)"
  total="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
  warnings="$(grep -c $'\tWARNING\t' "$TMP_ROWS" || true)"
  info="$(grep -c $'\tINFO\t' "$TMP_ROWS" || true)"
  skipped="$(grep -c $'\tSKIPPED\t' "$TMP_ROWS" || true)"

  {
    lin_report_header "audit-third-party-repos" "$generated_at" "$host"
    printf '  "summary": {\n'
    printf '    "findings": %s,\n' "$total"
    printf '    "warnings": %s,\n' "$warnings"
    printf '    "info": %s,\n' "$info"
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
  lin_log_info "Auditing package repositories and keyrings"
  if ! lin_command_exists apt; then
    add_row "tooling" "apt" "SKIPPED" "APT not available on this host" "Repository audit skipped." "command -v apt"
  else
    scan_repo_files
    scan_keyrings
  fi
  write_csv
  write_json
  lin_log_ok "Repository posture exported to $OUTPUT_JSON and $OUTPUT_CSV"
}

main "$@"
