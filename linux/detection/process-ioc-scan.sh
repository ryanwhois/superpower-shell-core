#!/usr/bin/env bash
#
# Personal Contact
# Email   : about.whoisryan.chatgpt.site
# GitHub  : https://github.com/rhughes42

set -euo pipefail

# shellcheck disable=SC1091
source "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/../utils/common.sh"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

OUTPUT_JSON="$(lin_output_path "process-ioc-scan" "linux-process-ioc-scan.json")"
OUTPUT_CSV="$(lin_output_path "process-ioc-scan" "linux-process-ioc-scan.csv")"

usage() {
  cat <<'EOF'
Usage: process-ioc-scan.sh [--output-json FILE] [--output-csv FILE]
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

declare -A PROC_PPID PROC_EUID PROC_USER PROC_COMM PROC_ARGS PROC_EXE PROC_SOCKET

is_temp_path() {
  case "$1" in
    /tmp/*|/var/tmp/*|/dev/shm/*|/run/user/*|/home/*/.cache/*)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

is_interpreter_parent() {
  case "$1" in
    bash|sh|dash|zsh|fish|python|python3|perl|ruby|php|node|lua|nc|socat)
      return 0
      ;;
    *)
      return 1
      ;;
  esac
}

build_socket_map() {
  local line state pid

  if ! lin_command_exists ss; then
    return 0
  fi

  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    state="$(awk '{print $1}' <<< "$line")"
    while IFS= read -r pid; do
      [[ -z "$pid" ]] && continue
      if [[ -n "${PROC_SOCKET[$pid]:-}" ]]; then
        case " ${PROC_SOCKET[$pid]} " in
          *" $state "*) ;;
          *) PROC_SOCKET[$pid]="${PROC_SOCKET[$pid]} $state" ;;
        esac
      else
        PROC_SOCKET[$pid]="$state"
      fi
    done < <(grep -o 'pid=[0-9]\+' <<< "$line" | cut -d= -f2 | sort -u)
  done < <(ss -H -tupn 2>/dev/null || true)
}

collect_processes() {
  local pid ppid euid user comm args exe
  while IFS= read -r line; do
    [[ -z "$line" ]] && continue
    read -r pid ppid euid user comm args <<< "$line"
    pid="$(lin_squash_ws "$pid")"
    ppid="$(lin_squash_ws "$ppid")"
    euid="$(lin_squash_ws "$euid")"
    user="$(lin_squash_ws "$user")"
    comm="$(lin_squash_ws "$comm")"
    args="$(lin_squash_ws "$args")"
    exe="$(readlink "/proc/$pid/exe" 2>/dev/null || true)"

    PROC_PPID["$pid"]="$ppid"
    PROC_EUID["$pid"]="$euid"
    PROC_USER["$pid"]="$user"
    PROC_COMM["$pid"]="$comm"
    PROC_ARGS["$pid"]="$args"
    PROC_EXE["$pid"]="$exe"
  done < <(ps -eo pid=,ppid=,euid=,user=,comm=,args= 2>/dev/null || true)
}

append_row() {
  local pid="$1"
  local ppid="$2"
  local euid="$3"
  local user="$4"
  local comm="$5"
  local exe="$6"
  local status="$7"
  local reasons="$8"
  local network="$9"
  local cmdline="${10}"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$(lin_squash_ws "$pid")" \
    "$(lin_squash_ws "$ppid")" \
    "$(lin_squash_ws "$euid")" \
    "$(lin_squash_ws "$user")" \
    "$(lin_squash_ws "$comm")" \
    "$(lin_squash_ws "$exe")" \
    "$(lin_squash_ws "$status")" \
    "$(lin_squash_ws "$reasons")" \
    "$(lin_squash_ws "$network")" \
    "$(lin_squash_ws "$cmdline")" >> "$TMP_ROWS"
}

evaluate_processes() {
  local pid ppid euid user comm exe args parent_comm network status suspicious_count=0
  local -a reasons

  for pid in "${!PROC_COMM[@]}"; do
    ppid="${PROC_PPID[$pid]}"
    euid="${PROC_EUID[$pid]}"
    user="${PROC_USER[$pid]}"
    comm="${PROC_COMM[$pid]}"
    args="${PROC_ARGS[$pid]}"
    exe="${PROC_EXE[$pid]}"
    parent_comm="${PROC_COMM[$ppid]:-}"
    network="${PROC_SOCKET[$pid]:-}"
    reasons=()
    status="OK"

    if [[ -n "$exe" && "$exe" == *" (deleted)"* ]]; then
      reasons+=("Executable deleted on disk")
    fi

    if is_temp_path "$exe"; then
      reasons+=("Executable running from user-writable temp path")
    fi

    if [[ "$euid" == "0" ]]; then
      if [[ "$exe" == *" (deleted)"* ]] || is_temp_path "$exe"; then
        reasons+=("Privileged process with suspicious path")
      fi
    fi

    if [[ -n "$parent_comm" ]] && is_interpreter_parent "$parent_comm" && is_temp_path "$exe"; then
      reasons+=("Interpreter-backed child launched from temp path")
    fi

    if [[ -z "$parent_comm" || "$ppid" == "0" || "$ppid" == "1" ]]; then
      if is_temp_path "$exe" || [[ -n "$network" ]]; then
        reasons+=("Odd or missing parent chain")
      fi
    fi

    if [[ -n "$network" ]]; then
      case " $network " in
        *" LISTEN "*)
          reasons+=("Listening socket visible")
          ;;
        *" ESTAB "*|*" ESTABLISHED "*)
          reasons+=("Established socket activity visible")
          ;;
      esac
    fi

    if [[ -n "$args" ]]; then
      case "$args" in
        *'/tmp/'*|*'/var/tmp/'*|*'/dev/shm/'*|*'curl '*|*'wget '*|*'base64 '*|*'nc '*|*'socat '*)
          reasons+=("Command line includes staged execution indicators")
          ;;
      esac
    fi

    if (( ${#reasons[@]} > 0 )); then
      status="WARNING"
      suspicious_count=$((suspicious_count + 1))
      append_row "$pid" "$ppid" "$euid" "$user" "$comm" "$exe" "$status" "${reasons[*]}" "$network" "$args"
      lin_log_warning "pid=$pid comm=$comm reasons=${reasons[*]}"
    fi
  done

  printf '%s' "$suspicious_count"
}

write_csv() {
  {
    lin_csv_row "PID" "PPID" "EUID" "User" "Comm" "ExePath" "Status" "Reasons" "NetworkExposure" "CommandLine"
    while IFS=$'\t' read -r pid ppid euid user comm exe status reasons network cmdline; do
      [[ -z "${pid:-}" ]] && continue
      lin_csv_row "$pid" "$ppid" "$euid" "$user" "$comm" "$exe" "$status" "$reasons" "$network" "$cmdline"
    done < "$TMP_ROWS"
  } > "$OUTPUT_CSV"
}

write_json() {
  local generated_at host total suspicious first=1
  generated_at="$(lin_now_utc)"
  host="$(lin_host)"
  total="$(ps -eo pid= 2>/dev/null | wc -l | tr -d ' ')"
  suspicious="$(wc -l < "$TMP_ROWS" | tr -d ' ')"

  {
    lin_report_header "process-ioc-scan" "$generated_at" "$host"
    printf '  "summary": {\n'
    printf '    "inspectedProcesses": %s,\n' "$total"
    printf '    "suspiciousProcesses": %s\n' "$suspicious"
    printf '  },\n'
    printf '  "findings": [\n'
    while IFS=$'\t' read -r pid ppid euid user comm exe status reasons network cmdline; do
      [[ -z "${pid:-}" ]] && continue
      if [[ $first -eq 0 ]]; then
        printf ',\n'
      fi
      first=0
      printf '    {"pid":"%s","ppid":"%s","euid":"%s","user":"%s","comm":"%s","exePath":"%s","status":"%s","reasons":"%s","networkExposure":"%s","commandLine":"%s"}' \
        "$(lin_json_escape "$pid")" \
        "$(lin_json_escape "$ppid")" \
        "$(lin_json_escape "$euid")" \
        "$(lin_json_escape "$user")" \
        "$(lin_json_escape "$comm")" \
        "$(lin_json_escape "$exe")" \
        "$(lin_json_escape "$status")" \
        "$(lin_json_escape "$reasons")" \
        "$(lin_json_escape "$network")" \
        "$(lin_json_escape "$cmdline")"
    done < "$TMP_ROWS"
    printf '\n  ]\n'
    printf '}\n'
  } > "$OUTPUT_JSON"
}

main() {
  lin_log_info "Scanning running processes for IOC-style triage indicators"
  collect_processes
  build_socket_map
  suspicious_count="$(evaluate_processes)"
  write_csv
  write_json
  if [[ "$suspicious_count" -eq 0 ]]; then
    lin_log_ok "No suspicious processes found"
  else
    lin_log_warning "Suspicious processes exported to $OUTPUT_JSON and $OUTPUT_CSV"
  fi
}

main "$@"
