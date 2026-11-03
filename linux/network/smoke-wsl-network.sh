#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
echo "[wsl-smoke] hostname: $(hostname)"
echo "[wsl-smoke] kernel: $(uname -a)"

TARGETS=("1.1.1.1" "8.8.8.8")
for t in "${TARGETS[@]}"; do
  if ping -c 1 -W 2 "$t" >/dev/null 2>&1; then
    echo "[wsl-smoke] ping $t: OK"
  else
    echo "[wsl-smoke] ping $t: FAIL" >&2
  fi
done

if command -v ip >/dev/null 2>&1; then
  echo "[wsl-smoke] interfaces:"
  ip -br a
else
  echo "[wsl-smoke] ip command not found" >&2
fi
