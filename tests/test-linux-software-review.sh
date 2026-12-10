#!/usr/bin/env bash
# Synthetic package inventory, preview, dispatcher and report checks.
set -euo pipefail
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
work="$scratch/package review"
mkdir -p "$work/bin"
export SPS_OUTPUT_ROOT="$work/output" SPS_FAKE_CALLS="$work/calls"
export PATH="$work/bin:$PATH"
cat > "$work/bin/sudo" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >> "$SPS_FAKE_CALLS"
exit "${SPS_FAKE_EXIT:-0}"
STUB
chmod +x "$work/bin/sudo"
cd "$work"
printf '%s\n' '{"tool":"invest-installed-programs","findings":[]}' > inventory.json
printf '%s\n' '{"tool":"audit-package-upgrades","findings":[{"source":"apt","name":"example","currentVersion":"1.0","availableVersion":"2.1","breakingRisk":"Low"},{"source":"apt","name":"routine","currentVersion":"1.1","availableVersion":"1.2","breakingRisk":"Low"}]}' > upgrades.json
plan() { bash "$root/linux/software/plan-software-cleanup.sh" --program-inventory-json inventory.json --upgrades-json upgrades.json --output-plan-csv plan.csv --output-plan-json plan.json; }
execute() { bash "$root/linux/software/execute-software-cleanup.sh" --plan-json plan.json "$@"; }
apply=(--execute --confirm-token I_UNDERSTAND_THE_RISK)
plan
python3 -I -c 'import json; d=json.load(open("plan.json")); assert [r["requiresReview"] for r in d["actions"]] == [True,False]; d["actions"][1]["commandPreview"]="display only"; json.dump(d,open("plan.json","w"))'
execute
[[ ! -e "$SPS_FAKE_CALLS" ]]
execute "${apply[@]}"
[[ "$(cat "$SPS_FAKE_CALLS")" == 'apt-get install --only-upgrade -y -- routine=1.2' ]]
if SPS_FAKE_EXIT=17 execute "${apply[@]}" --action-ids LIN-ACT-1; then exit 1; fi
python3 -I -c 'import json; d=json.load(open("plan.execution-results.json")); assert d["status"]=="Failed" and d["results"][0]["exitCode"]==17'
rm -- "$SPS_FAKE_CALLS"
python3 -I -c 'import json; d=json.load(open("plan.json")); d["actions"][1]["packageId"]="--invalid"; json.dump(d,open("plan.json","w"))'
if execute "${apply[@]}" --action-ids LIN-ACT-1; then exit 1; fi
[[ ! -e "$SPS_FAKE_CALLS" ]]
printf '%s\n' 'ActionId,Name,ActionType,CommandPreview' 'LIN-ACT-1,"quoted, display",UpgradePackage,readonly' > old.csv
bash "$root/linux/software/execute-software-cleanup.sh" --plan-csv old.csv
if bash "$root/linux/software/execute-software-cleanup.sh" --plan-csv old.csv "${apply[@]}"; then exit 1; fi
[[ ! -e "$SPS_FAKE_CALLS" ]]
printf '%s\n' '{"tool":"audit-package-upgrades","findings":[]}' > upgrades.json
plan
execute
python3 -I -c 'import json; assert json.load(open("plan.execution-results.json"))["results"] == []'
bash "$root/linux/tasks/generate-linux-security-report.sh" --input-dir "$work" --output-markdown "$work/report.md"
grep -q 'plan.json' "$work/report.md"
if bash "$root/linux/tasks/generate-linux-security-report.sh" --input-dir "$work/absent" --output-markdown "$work/missing.md"; then exit 1; fi
printf '%s\n' 'Linux saved-inventory, typed execution and report fixtures passed.'
