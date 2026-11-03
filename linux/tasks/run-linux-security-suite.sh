#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Run the expanded Linux security toolkit in a bounded, read-only-friendly order.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

OUTPUT_DIR="$SPS_OUTPUT_ROOT/run-linux-security-suite"
REPORT_JSON="$OUTPUT_DIR/linux-security-suite.json"
REPORT_CSV="$OUTPUT_DIR/linux-security-suite.csv"
GENERATE_REPORT=true
INCLUDE_RECON=false
TARGET=""
TARGETS_FILE=""
RECON_TOKEN=""

usage() {
  cat <<'EOF'
Usage: run-linux-security-suite.sh [options]
  --output-dir DIR
  --include-recon
  --target VALUE
  --targets-file FILE
  --recon-token AUTHORIZED_LAB_USE
  --no-report
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir)
      OUTPUT_DIR="$2"
      REPORT_JSON="$OUTPUT_DIR/linux-security-suite.json"
      REPORT_CSV="$OUTPUT_DIR/linux-security-suite.csv"
      shift 2
      ;;
    --include-recon)
      INCLUDE_RECON=true
      shift
      ;;
    --target)
      TARGET="$2"
      shift 2
      ;;
    --targets-file)
      TARGETS_FILE="$2"
      shift 2
      ;;
    --recon-token)
      RECON_TOKEN="$2"
      shift 2
      ;;
    --no-report)
      GENERATE_REPORT=false
      shift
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


lin_prepare_output_paths "$OUTPUT_DIR" "$REPORT_CSV" "$REPORT_JSON"
mkdir -p "$OUTPUT_DIR"
TMP_RESULTS="$(mktemp)"
trap 'rm -f "$TMP_RESULTS"' EXIT

add_result() {
  local script="$1"
  local status="$2"
  local output_json="$3"
  local output_csv="$4"
  local message="$5"
  printf '%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$script")" \
    "$(lin_squash_ws "$status")" \
    "$(lin_squash_ws "$output_json")" \
    "$(lin_squash_ws "$output_csv")" \
    "$(lin_squash_ws "$message")" >> "$TMP_RESULTS"
}

run_json_csv_script() {
  local script_path="$1"
  shift
  local script_name="$(basename "$script_path")"
  local output_json="$OUTPUT_DIR/${script_name%.sh}.json"
  local output_csv="$OUTPUT_DIR/${script_name%.sh}.csv"

  if [[ ! -f "$script_path" ]]; then
    add_result "$script_path" "SKIPPED" "$output_json" "$output_csv" "Script not present in repository"
    return 0
  fi

  lin_log_info "Running $script_name"
  if bash "$script_path" --output-json "$output_json" --output-csv "$output_csv" "$@"; then
    add_result "$script_path" "OK" "$output_json" "$output_csv" "Completed successfully"
  else
    add_result "$script_path" "ERROR" "$output_json" "$output_csv" "Execution failed"
  fi
}

run_json_only_script() {
  local script_path="$1"
  shift
  local script_name="$(basename "$script_path")"
  local output_json="$OUTPUT_DIR/${script_name%.sh}.json"

  if [[ ! -f "$script_path" ]]; then
    add_result "$script_path" "SKIPPED" "$output_json" "" "Script not present in repository"
    return 0
  fi

  lin_log_info "Running $script_name"
  if bash "$script_path" --output-json "$output_json" "$@"; then
    add_result "$script_path" "OK" "$output_json" "" "Completed successfully"
  else
    add_result "$script_path" "ERROR" "$output_json" "" "Execution failed"
  fi
}

run_bundle_script() {
  local script_path="$1"
  shift
  local script_name="$(basename "$script_path")"
  local bundle_dir="$OUTPUT_DIR/${script_name%.sh}-bundle"
  local manifest_json="$OUTPUT_DIR/${script_name%.sh}.json"

  if [[ ! -f "$script_path" ]]; then
    add_result "$script_path" "SKIPPED" "$manifest_json" "" "Script not present in repository"
    return 0
  fi

  lin_log_info "Running $script_name"
  if bash "$script_path" --output-dir "$bundle_dir" --manifest-json "$manifest_json" "$@"; then
    add_result "$script_path" "OK" "$manifest_json" "" "Bundle collected to $bundle_dir"
  else
    add_result "$script_path" "ERROR" "$manifest_json" "" "Bundle collection failed"
  fi
}

run_cleanup_plan() {
  local script_path="$ROOT_DIR/linux/software/plan-software-cleanup.sh"
  local output_json="$OUTPUT_DIR/linux-software-cleanup-plan.json"
  local output_csv="$OUTPUT_DIR/linux-software-cleanup-plan.csv"
  local inventory_json="$OUTPUT_DIR/invest-installed-programs.json"
  local upgrades_json="$OUTPUT_DIR/audit-package-upgrades.json"

  if [[ ! -f "$script_path" ]]; then
    add_result "$script_path" "SKIPPED" "$output_json" "$output_csv" "Script not present in repository"
    return 0
  fi

  lin_log_info "Running $(basename "$script_path")"
  if bash "$script_path" \
    --program-inventory-json "$inventory_json" \
    --upgrades-json "$upgrades_json" \
    --output-plan-json "$output_json" \
    --output-plan-csv "$output_csv"; then
    add_result "$script_path" "OK" "$output_json" "$output_csv" "Completed successfully"
  else
    add_result "$script_path" "ERROR" "$output_json" "$output_csv" "Execution failed"
  fi
}

# Utility and package posture coverage.
run_json_csv_script "$ROOT_DIR/linux/utils/check-tool-prereqs.sh"
run_json_csv_script "$ROOT_DIR/linux/utils/collect-host-facts.sh"
run_json_csv_script "$ROOT_DIR/linux/software/audit-third-party-repos.sh"
run_json_csv_script "$ROOT_DIR/linux/software/snapshot-package-state.sh"
run_json_csv_script "$ROOT_DIR/linux/software/invest-installed-programs.sh"
run_json_csv_script "$ROOT_DIR/linux/software/audit-package-upgrades.sh"
run_cleanup_plan

# Core host, network, hardening, and detection coverage.
run_json_csv_script "$ROOT_DIR/linux/system/system-security-baseline.sh"
run_json_csv_script "$ROOT_DIR/linux/system/audit-systemd-units.sh"
run_json_csv_script "$ROOT_DIR/linux/system/audit-scheduled-activity.sh"
run_json_csv_script "$ROOT_DIR/linux/network/network-triage.sh"
run_json_csv_script "$ROOT_DIR/linux/network/audit-dns-resolver.sh"
run_json_csv_script "$ROOT_DIR/linux/network/snapshot-socket-exposure.sh"
run_json_csv_script "$ROOT_DIR/linux/detection/process-ioc-scan.sh"
run_json_csv_script "$ROOT_DIR/linux/detection/scan-recent-executables.sh"
run_json_csv_script "$ROOT_DIR/linux/detection/hunt-network-anomalies.sh"
run_json_csv_script "$ROOT_DIR/linux/hardening/audit-ssh-exposure.sh"
run_json_csv_script "$ROOT_DIR/linux/hardening/audit-sudoers-posture.sh"
run_json_csv_script "$ROOT_DIR/linux/hardening/audit-filesystem-permissions.sh"

# Read-only forensic coverage. Private validation is invoked separately.
run_json_csv_script "$ROOT_DIR/linux/forensics/persistence-audit.sh"
run_json_csv_script "$ROOT_DIR/linux/forensics/build-timeline-seed.sh"
run_bundle_script "$ROOT_DIR/linux/forensics/collect-incident-bundle.sh" --limit-lines 200

# Kali profile and readiness coverage.
run_json_csv_script "$ROOT_DIR/linux/kali/toolkit-self-check.sh" --script-root "$ROOT_DIR/linux"
run_json_csv_script "$ROOT_DIR/linux/kali/list-package-profiles.sh"
run_json_only_script "$ROOT_DIR/linux/kali/bootstrap-kali-toolkit.sh"

if [[ "$INCLUDE_RECON" == true ]]; then
  if [[ "$RECON_TOKEN" != "AUTHORIZED_LAB_USE" ]]; then
    add_result "$ROOT_DIR/linux/recon/authorized-surface-map.sh" "SKIPPED" "$OUTPUT_DIR/authorized-surface-map.json" "$OUTPUT_DIR/authorized-surface-map.csv" "Recon requested without the authorized-use token"
    add_result "$ROOT_DIR/linux/recon/authorized-dns-enum.sh" "SKIPPED" "$OUTPUT_DIR/authorized-dns-enum.json" "$OUTPUT_DIR/authorized-dns-enum.csv" "Recon requested without the authorized-use token"
    add_result "$ROOT_DIR/linux/recon/authorized-http-fingerprint.sh" "SKIPPED" "$OUTPUT_DIR/authorized-http-fingerprint.json" "$OUTPUT_DIR/authorized-http-fingerprint.csv" "Recon requested without the authorized-use token"
    add_result "$ROOT_DIR/linux/recon/authorized-tls-review.sh" "SKIPPED" "$OUTPUT_DIR/authorized-tls-review.json" "$OUTPUT_DIR/authorized-tls-review.csv" "Recon requested without the authorized-use token"
  else
    if [[ -n "$TARGET" ]]; then
      run_json_csv_script "$ROOT_DIR/linux/recon/authorized-dns-enum.sh" --target "$TARGET"
      run_json_csv_script "$ROOT_DIR/linux/recon/authorized-http-fingerprint.sh" --target "$TARGET"
      run_json_csv_script "$ROOT_DIR/linux/recon/authorized-tls-review.sh" --target "$TARGET"
    else
      add_result "$ROOT_DIR/linux/recon/authorized-dns-enum.sh" "SKIPPED" "$OUTPUT_DIR/authorized-dns-enum.json" "$OUTPUT_DIR/authorized-dns-enum.csv" "Single-target recon script requires --target"
      add_result "$ROOT_DIR/linux/recon/authorized-http-fingerprint.sh" "SKIPPED" "$OUTPUT_DIR/authorized-http-fingerprint.json" "$OUTPUT_DIR/authorized-http-fingerprint.csv" "Single-target recon script requires --target"
      add_result "$ROOT_DIR/linux/recon/authorized-tls-review.sh" "SKIPPED" "$OUTPUT_DIR/authorized-tls-review.json" "$OUTPUT_DIR/authorized-tls-review.csv" "Single-target recon script requires --target"
    fi

    surface_args=(--enable-port-scan --acknowledge-authorized-use AUTHORIZED_LAB_USE)
    [[ -n "$TARGET" ]] && surface_args+=(--target "$TARGET")
    [[ -n "$TARGETS_FILE" ]] && surface_args+=(--targets-file "$TARGETS_FILE")
    if [[ -n "$TARGET" || -n "$TARGETS_FILE" ]]; then
      run_json_csv_script "$ROOT_DIR/linux/recon/authorized-surface-map.sh" "${surface_args[@]}"
    else
      add_result "$ROOT_DIR/linux/recon/authorized-surface-map.sh" "SKIPPED" "$OUTPUT_DIR/authorized-surface-map.json" "$OUTPUT_DIR/authorized-surface-map.csv" "Recon requested without --target or --targets-file"
    fi
  fi
fi

TOTAL="$(wc -l < "$TMP_RESULTS" | tr -d ' ')"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_RESULTS" || true)"
ERROR_COUNT="$(grep -c $'\tERROR\t' "$TMP_RESULTS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_RESULTS" || true)"
GENERATED_AT="$(lin_now_utc)"
HOST="$(lin_host)"

{
  lin_report_header "run-linux-security-suite" "$GENERATED_AT" "$HOST"
  printf '  "summary": {\n'
  printf '    "scripts": %s,\n' "$TOTAL"
  printf '    "ok": %s,\n' "$OK_COUNT"
  printf '    "error": %s,\n' "$ERROR_COUNT"
  printf '    "skipped": %s,\n' "$SKIPPED_COUNT"
  printf '    "outputDir": "%s"\n' "$(lin_json_escape "$OUTPUT_DIR")"
  printf '  },\n'
  printf '  "results": [\n'
  first=1
  while IFS=$'\t' read -r script status output_json output_csv message; do
    [[ -z "${script:-}" ]] && continue
    if [[ $first -eq 0 ]]; then
      printf ',\n'
    fi
    first=0
    printf '    {"script":"%s","status":"%s","outputJson":"%s","outputCsv":"%s","message":"%s"}' \
      "$(lin_json_escape "$script")" \
      "$(lin_json_escape "$status")" \
      "$(lin_json_escape "$output_json")" \
      "$(lin_json_escape "$output_csv")" \
      "$(lin_json_escape "$message")"
  done < "$TMP_RESULTS"
  printf '\n  ]\n'
  printf '}\n'
} > "$REPORT_JSON"

{
  printf 'Script,Status,OutputJson,OutputCsv,Message\n'
  while IFS=$'\t' read -r script status output_json output_csv message; do
    [[ -z "${script:-}" ]] && continue
    lin_csv_row "$script" "$status" "$output_json" "$output_csv" "$message"
  done < "$TMP_RESULTS"
} > "$REPORT_CSV"

if [[ "$GENERATE_REPORT" == true ]]; then
  bash "$ROOT_DIR/linux/tasks/generate-linux-security-report.sh" --input-dir "$OUTPUT_DIR" --output-markdown "$OUTPUT_DIR/linux-security-report.md"
fi

# Preserve artifacts while propagating any child failure to automation.
if [[ "$ERROR_COUNT" -gt 0 ]]; then
  lin_log_error "Workflow recorded $ERROR_COUNT failed step(s); inspect $REPORT_JSON"
  exit 1
fi
lin_log_ok "Linux security suite completed with artifacts in $OUTPUT_DIR"
