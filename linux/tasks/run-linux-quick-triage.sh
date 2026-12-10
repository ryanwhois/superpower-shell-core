#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Run a compact, read-only Linux triage pass that chains the core audit scripts.

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

OUTPUT_DIR="$SPS_OUTPUT_ROOT/run-linux-quick-triage"
REPORT_JSON="$OUTPUT_DIR/linux-quick-triage.json"
REPORT_CSV="$OUTPUT_DIR/linux-quick-triage.csv"

usage() {
  cat <<'EOF'
Usage: run-linux-quick-triage.sh [options]
  --output-dir DIR
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-dir)
      OUTPUT_DIR="$2"
      REPORT_JSON="$OUTPUT_DIR/linux-quick-triage.json"
      REPORT_CSV="$OUTPUT_DIR/linux-quick-triage.csv"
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


lin_prepare_output_paths "$OUTPUT_DIR" "$REPORT_CSV" "$REPORT_JSON"
mkdir -p "$OUTPUT_DIR"
ARTIFACT_DIR="$(mktemp -d "$OUTPUT_DIR/artifacts.XXXXXXXX")"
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
  local stem="${script_name%.sh}"
  local output_json="$ARTIFACT_DIR/${stem}.json"
  local output_csv="$ARTIFACT_DIR/${stem}.csv"

  if [[ ! -f "$script_path" ]]; then
    add_result "$script_path" "ERROR" "$output_json" "$output_csv" "Required script is absent"
    return 0
  fi

  lin_log_info "Running $script_name"
  if bash "$script_path" --output-json "$output_json" --output-csv "$output_csv" "$@"; then
    if [[ -s "$output_json" && -s "$output_csv" && -f "$output_json" && -f "$output_csv" ]]; then
      add_result "$script_path" "OK" "$output_json" "$output_csv" "Completed successfully"
    else
      add_result "$script_path" "ERROR" "$output_json" "$output_csv" "Required current-run artifact is missing or empty"
    fi
  else
    add_result "$script_path" "ERROR" "$output_json" "$output_csv" "Execution failed (exit $?)"
  fi
}

# Fast triage covers host, package, system, network, process, and persistence posture.
run_json_csv_script "$ROOT_DIR/linux/utils/check-tool-prereqs.sh"
run_json_csv_script "$ROOT_DIR/linux/utils/collect-host-facts.sh"
run_json_csv_script "$ROOT_DIR/linux/software/snapshot-package-state.sh"
run_json_csv_script "$ROOT_DIR/linux/system/system-security-baseline.sh"
run_json_csv_script "$ROOT_DIR/linux/network/network-triage.sh"
run_json_csv_script "$ROOT_DIR/linux/detection/scan-recent-executables.sh" --lookback-hours 48 --max-rows 120
run_json_csv_script "$ROOT_DIR/linux/forensics/persistence-audit.sh"

TOTAL="$(wc -l < "$TMP_RESULTS" | tr -d ' ')"
OK_COUNT="$(grep -c $'\tOK\t' "$TMP_RESULTS" || true)"
ERROR_COUNT="$(grep -c $'\tERROR\t' "$TMP_RESULTS" || true)"
SKIPPED_COUNT="$(grep -c $'\tSKIPPED\t' "$TMP_RESULTS" || true)"
GENERATED_AT="$(lin_now_utc)"
HOST="$(lin_host)"

{
  lin_report_header "run-linux-quick-triage" "$GENERATED_AT" "$HOST"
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

# Preserve artifacts while propagating any child failure to automation.
if [[ "$ERROR_COUNT" -gt 0 ]]; then
  lin_log_error "Workflow recorded $ERROR_COUNT failed step(s); inspect $REPORT_JSON"
  exit 1
fi
lin_log_ok "Linux quick triage completed with artifacts in $OUTPUT_DIR"
