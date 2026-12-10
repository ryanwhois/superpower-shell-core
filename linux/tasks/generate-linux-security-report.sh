#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
# Summarize Linux security JSON artifacts into a markdown report.
# This generator reads the `schemaVersion` and `summary` fields from each JSON artifact.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

INPUT_DIR="$SPS_OUTPUT_ROOT/run-linux-security-suite"
OUTPUT_MARKDOWN="$(lin_output_path "generate-linux-security-report" "linux-security-report.md")"

while [[ $# -gt 0 ]]; do
  case "$1" in
    --input-dir)
      INPUT_DIR="$2"
      shift 2
      ;;
    --output-markdown)
      OUTPUT_MARKDOWN="$2"
      shift 2
      ;;
    -h|--help)
      cat <<'EOF'
Usage: generate-linux-security-report.sh [--input-dir DIR] [--output-markdown FILE]
EOF
      exit 0
      ;;
    *)
      lin_log_error "Unknown argument: $1"
      exit 1
      ;;
  esac
done


[[ -d "$INPUT_DIR" && -r "$INPUT_DIR" && -x "$INPUT_DIR" ]] || { lin_log_error "Unreadable input directory: $INPUT_DIR"; exit 1; }
lin_prepare_output_paths "$OUTPUT_MARKDOWN"
mkdir -p "$(dirname "$OUTPUT_MARKDOWN")"

json_summary() {
  local file="$1"
  local tool generated_at summary
  if lin_command_exists jq; then
    tool="$(jq -r '.tool // "unknown"' "$file" 2>/dev/null || printf '%s' 'unknown')"
    generated_at="$(jq -r '.generatedAt // "unknown"' "$file" 2>/dev/null || printf '%s' 'unknown')"
    summary="$(jq -r '.summary | to_entries | map("\(.key)=\(.value)") | join(", ")' "$file" 2>/dev/null || printf '%s' 'summary unavailable')"
  else
    tool="$(grep -o '"tool":[[:space:]]*"[^"]*"' "$file" | head -n1 | sed -E 's/.*"tool":[[:space:]]*"([^"]*)"/\1/' || printf '%s' 'unknown')"
    generated_at="$(grep -o '"generatedAt":[[:space:]]*"[^"]*"' "$file" | head -n1 | sed -E 's/.*"generatedAt":[[:space:]]*"([^"]*)"/\1/' || printf '%s' 'unknown')"
    summary="summary unavailable"
  fi
  printf '%s|%s|%s' "$tool" "$generated_at" "$summary"
}

{
  printf '# Linux Security Report\n\n'
  printf 'Generated from JSON artifacts in `%s`.\n\n' "$INPUT_DIR"
  printf '| Tool | Generated At | Summary | File |\n'
  printf '| --- | --- | --- | --- |\n'

  while IFS= read -r -d '' file; do
    info="$(json_summary "$file")"
    tool="${info%%|*}"
    rest="${info#*|}"
    generated_at="${rest%%|*}"
    summary="${rest#*|}"
    rel_file="${file#"$INPUT_DIR"/}"
    printf '| %s | %s | %s | %s |\n' \
      "$(lin_squash_ws "$tool")" \
      "$(lin_squash_ws "$generated_at")" \
      "$(lin_squash_ws "$summary")" \
      "$rel_file"
  done < <(find "$INPUT_DIR" -maxdepth 1 -name '*.json' -print0 | sort -z)
} > "$OUTPUT_MARKDOWN"

lin_log_ok "Linux security markdown report written to $OUTPUT_MARKDOWN"
