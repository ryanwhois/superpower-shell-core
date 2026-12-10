#!/usr/bin/env bash
# Inert Linux integration checks. Real collectors are replaced with local stubs.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
count=0
while IFS= read -r -d '' file; do bash -n "$file"; count=$((count+1)); done < <(find "$ROOT/linux" -type f -name '*.sh' -print0)
[[ "$count" -gt 30 ]]
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/source/linux/tasks" "$scratch/source/linux/utils"
cp "$ROOT/linux/utils/common.sh" "$scratch/source/linux/utils/common.sh"
printf '\nlin_host() { printf fixture-host; }\n' >> "$scratch/source/linux/utils/common.sh"
for workflow in run-linux-quick-triage run-linux-security-suite; do
  cp "$ROOT/linux/tasks/$workflow.sh" "$scratch/source/linux/tasks/"
  while IFS= read -r relative; do
    target="$scratch/source/$relative"
    mkdir -p "$(dirname "$target")"
    cat > "$target" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
if [[ "${SPS_FIXTURE_FAIL:-false}" == true && "$0" == *collect-host-facts.sh ]]; then exit 7; fi
if [[ "$0" == *collect-host-facts.sh ]]; then
  case "${SPS_FIXTURE_ARTIFACT:-valid}" in
    absent) exit 0 ;;
    denied) printf 'fixture permission denied\n' >&2; exit 13 ;;
  esac
fi
while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-json) printf '{"summary":{},"findings":[]}\n' > "$2"; shift 2 ;;
    --output-csv) printf 'Status\nFixture\n' > "$2"; shift 2 ;;
    *) shift ;;
  esac
done
STUB
  done < <(grep -oE '\$ROOT_DIR/linux/[a-z0-9/_-]+\.sh' "$ROOT/linux/tasks/$workflow.sh" | sed 's|\$ROOT_DIR/||' | sort -u)
  arguments=(--output-dir "$scratch/run artifacts/$workflow")
  if [[ "$workflow" == run-linux-security-suite ]]; then arguments+=(--no-report); fi
  SPS_FIXTURE_FAIL=false bash "$scratch/source/linux/tasks/$workflow.sh" "${arguments[@]}" > "$scratch/success.log" 2>&1
  if SPS_FIXTURE_FAIL=true bash "$scratch/source/linux/tasks/$workflow.sh" "${arguments[@]}" > "$scratch/failure.log" 2>&1; then
    printf 'Workflow concealed child failure: %s\n' "$workflow" >&2; exit 1
  fi
  report="$scratch/run artifacts/$workflow/${workflow#run-}.json"
  [[ -s "$report" ]]
  grep -q 'ERROR' "$report"
  if [[ "$workflow" == run-linux-quick-triage ]]; then
    for mode in absent denied; do
      if SPS_FIXTURE_ARTIFACT="$mode" bash "$scratch/source/linux/tasks/$workflow.sh" "${arguments[@]}" > "$scratch/partial.log" 2>&1; then exit 1; fi
      python3 -I -c 'import json,sys; d=json.load(open(sys.argv[1])); assert d["summary"]["error"]==1; assert d["summary"]["ok"]==6' "$report"
    done
  fi
done
OUTPUT_DIR="$scratch/package" bash "$ROOT/linux/build-linux-package.sh" > "$scratch/package.log"
archive="$(find "$scratch/package" -maxdepth 1 -name '*.tar.gz' -print -quit)"
[[ -n "$archive" ]]
tar -tzf "$archive" > "$scratch/entries.txt"
for item in INSTALLATION.md LICENSE .sps-core-distribution; do grep -Fxq "./$item" "$scratch/entries.txt"; done
if grep -Eq '/(purple|_restricted_red|node_modules|output)/' "$scratch/entries.txt"; then echo 'Private/generated payload in Linux archive' >&2; exit 1; fi
mkdir -p "$scratch/relocated package"
mv -- "$archive" "$archive.sha256" "$scratch/relocated package/"
(cd "$scratch/relocated package" && sha256sum -c "$(basename "$archive").sha256")
bash "$ROOT/tests/test-linux-software-review.sh"
printf 'Linux integration passed: %s Bash files parsed, two workflows retained failure reports, real core-only archive and checksum verified.\n' "$count"
