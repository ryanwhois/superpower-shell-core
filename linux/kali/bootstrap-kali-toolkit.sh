#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
OUTPUT_JSON="$(lin_output_path "bootstrap-kali-toolkit" "kali-toolkit-bootstrap.json")"
INSTALL=false
CONFIRM_TOKEN=""
WITH_RECON=true
WITH_BLUE_TEAM=true

COMMON_PACKAGES=(bash curl dnsutils git iproute2 jq lsof openssl python3 rsync sudo tcpdump tshark wget)
RECON_PACKAGES=(dnsrecon netcat-traditional nikto nmap socat whatweb whois)
BLUE_TEAM_PACKAGES=(lynis rkhunter yara)

usage() {
  cat <<'EOF'
Usage: bootstrap-kali-toolkit.sh [options]
  --output-json FILE
  --install
  --confirm-token I_UNDERSTAND_THE_RISK
  --without-recon
  --without-blue-team
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --output-json)
      OUTPUT_JSON="$2"
      shift 2
      ;;
    --install)
      INSTALL=true
      shift
      ;;
    --confirm-token)
      CONFIRM_TOKEN="$2"
      shift 2
      ;;
    --without-recon)
      WITH_RECON=false
      shift
      ;;
    --without-blue-team)
      WITH_BLUE_TEAM=false
      shift
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      echo "Unknown argument: $1" >&2
      exit 1
      ;;
  esac
done


lin_prepare_output_paths "$OUTPUT_JSON"
if [[ "$INSTALL" == true && "$CONFIRM_TOKEN" != "I_UNDERSTAND_THE_RISK" ]]; then
  echo "Installation blocked: pass --confirm-token I_UNDERSTAND_THE_RISK" >&2
  exit 1
fi

HOSTNAME_VALUE="$(hostname)"
GENERATED_AT="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
DISTRO_NAME="unknown"
DISTRO_ID="unknown"

if [[ -f /etc/os-release ]]; then
  # shellcheck disable=SC1091
  . /etc/os-release
  DISTRO_NAME="${PRETTY_NAME:-unknown}"
  DISTRO_ID="${ID:-unknown}"
fi

PACKAGES=("${COMMON_PACKAGES[@]}")
if [[ "$WITH_RECON" == true ]]; then
  PACKAGES+=("${RECON_PACKAGES[@]}")
fi
if [[ "$WITH_BLUE_TEAM" == true ]]; then
  PACKAGES+=("${BLUE_TEAM_PACKAGES[@]}")
fi

TMP_ROWS="$(mktemp)"
trap 'rm -f "$TMP_ROWS"' EXIT

is_installed() {
  dpkg -s "$1" >/dev/null 2>&1
}

for package_name in "${PACKAGES[@]}"; do
  if is_installed "$package_name"; then
    status="Installed"
  else
    status="Planned"
  fi
  printf '%s|%s\n' "$package_name" "$status" >> "$TMP_ROWS"
done

if [[ "$INSTALL" == true ]]; then
  if [[ "$DISTRO_ID" != "kali" && "$DISTRO_ID" != "debian" && "$DISTRO_ID" != "ubuntu" ]]; then
    echo "Unsupported distro for apt-based install: $DISTRO_NAME" >&2
    exit 1
  fi
  sudo apt-get update
  install_list=()
  while IFS='|' read -r package_name status; do
    [[ "$status" == "Planned" ]] && install_list+=("$package_name")
  done < "$TMP_ROWS"
  if [[ ${#install_list[@]} -gt 0 ]]; then
    sudo apt-get install -y "${install_list[@]}"
    sed -i 's/|Planned$/|Installed/g' "$TMP_ROWS"
  fi
fi

TOTAL="$(wc -l < "$TMP_ROWS" | tr -d ' ')"
INSTALLED="$(grep -c '|Installed$' "$TMP_ROWS" || true)"
PLANNED="$(grep -c '|Planned$' "$TMP_ROWS" || true)"

echo "[bootstrap] distro: $DISTRO_NAME"
echo "[bootstrap] selected packages: $TOTAL"
echo "[bootstrap] installed: $INSTALLED"
echo "[bootstrap] planned: $PLANNED"

{
  echo '{'
  echo '  "schemaVersion": "1.0",'
  echo '  "tool": "bootstrap-kali-toolkit",'
  echo "  \"generatedAt\": \"$GENERATED_AT\","
  echo "  \"host\": \"$HOSTNAME_VALUE\","
  echo '  "summary": {'
  echo "    \"distribution\": \"$DISTRO_NAME\","
  echo "    \"selectedPackages\": $TOTAL,"
  echo "    \"alreadyInstalled\": $INSTALLED,"
  echo "    \"plannedInstalls\": $PLANNED,"
  echo "    \"installMode\": $( [[ \"$INSTALL\" == true ]] && echo true || echo false )"
  echo '  },'
  echo '  "packages": ['
  first=1
  while IFS='|' read -r package_name status; do
    if [[ $first -eq 0 ]]; then
      echo '    ,'
    fi
    first=0
    printf '    {"name":"%s","status":"%s"}' "$package_name" "$status"
    echo
  done < "$TMP_ROWS"
  echo '  ]'
  echo '}'
} > "$OUTPUT_JSON"

echo "[bootstrap] report written to $OUTPUT_JSON"
