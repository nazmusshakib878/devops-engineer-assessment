#!/usr/bin/env bash
set -euo pipefail
usage() {
  cat <<'HELP'
Usage: system_health.sh [--cpu PERCENT] [--mem PERCENT] [--disk PERCENT] [--json] [--help]
Requires Linux, jq, flock, procps, coreutils and awk. LOG_FILE overrides ./health_log.txt.
Warning at the configured threshold, critical at threshold + 10 percentage points (maximum 100).
Returns 0 healthy, 1 warning, 2 critical or collection error.
HELP
}
cpu_limit=90; mem_limit=85; disk_limit=80; json=0
while (($#)); do
  case "$1" in
    --cpu|--mem|--disk)
      flag=$1; shift
      if (($# == 0)) || [[ ! $1 =~ ^[0-9]+$ ]] || ((10#$1 < 1 || 10#$1 > 100)); then echo "Invalid value for $flag" >&2; exit 2; fi
      case "$flag" in --cpu) cpu_limit=$((10#$1));; --mem) mem_limit=$((10#$1));; --disk) disk_limit=$((10#$1));; esac ;;
    --json) json=1 ;;
    --help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done
for command in jq flock awk df ps date stat; do command -v "$command" >/dev/null || { echo "Missing dependency: $command" >&2; exit 2; }; done
trap 'echo "Health collection failed" >&2; exit 2' ERR
log_file=${LOG_FILE:-./health_log.txt}
exec 9>"$log_file.lock"
flock 9
if [[ -f $log_file ]] && (( $(stat -c %s "$log_file") >= 1048576 )); then mv -f -- "$log_file" "$log_file.1"; fi
read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
total1=$((user+nice+system+idle+iowait+irq+softirq+steal)); idle1=$((idle+iowait))
sleep 1
read -r _ user nice system idle iowait irq softirq steal _ < /proc/stat
total2=$((user+nice+system+idle+iowait+irq+softirq+steal)); idle2=$((idle+iowait))
delta=$((total2-total1)); ((delta > 0)) || { echo 'CPU sample unavailable' >&2; exit 2; }
cpu=$((100*(delta-(idle2-idle1))/delta))
mem=$(awk '/^MemTotal:/ {t=$2} /^MemAvailable:/ {a=$2} END {if (!t) exit 1; printf "%d", 100*(t-a)/t}' /proc/meminfo)
load=$(awk '{print $1, $2, $3}' /proc/loadavg)
disks=$(df -P | awk 'NR>1 {mount=$6; for(i=7;i<=NF;i++) mount=mount" "$i; sub(/%/,"",$5); print $5 "\t" mount}' | jq -R -s '[split("\n")[] | select(length>0) | split("\t") | {usage_percent: (.[0]|tonumber), mount: .[1]}]')
processes=$(ps -eo pid=,comm=,rss=,%mem= --sort=-rss | awk 'NR <= 5' | jq -R -s '[split("\n")[] | select(length>0) | capture("^\\s*(?<pid>[0-9]+)\\s+(?<command>\\S+)\\s+(?<rss_kb>[0-9]+)\\s+(?<mem_percent>[0-9.]+)") | .pid |= tonumber | .rss_kb |= tonumber | .mem_percent |= tonumber]')
status=0
check() {
  local name=$1 value=$2 limit=$3 critical=$(( $3 + 10 ))
  ((critical > 100)) && critical=100
  if ((value >= critical)); then echo "[WARNING] CRITICAL $name is $value% (threshold $critical%)" >&2; status=2
  elif ((value >= limit)); then echo "[WARNING] $name is $value% (threshold $limit%)" >&2; ((status < 1)) && status=1; fi
  return 0
}
check CPU "$cpu" "$cpu_limit"
check memory "$mem" "$mem_limit"
while IFS=$'\t' read -r usage mount; do [[ -z $usage ]] || check "disk $mount" "$usage" "$disk_limit"; done < <(jq -r '.[] | [.usage_percent, .mount] | @tsv' <<< "$disks")
entry=$(jq -cn --arg timestamp "$(date -u +%FT%TZ)" --arg load "$load" --argjson cpu "$cpu" --argjson memory "$mem" --argjson disks "$disks" --argjson processes "$processes" --argjson status "$status" '{timestamp:$timestamp,cpu_percent:$cpu,memory_percent:$memory,load_average:$load,filesystems:$disks,top_processes:$processes,exit_code:$status}')
printf '%s\n' "$entry" >> "$log_file"
if ((json)); then printf '%s\n' "$entry"; else printf '%s\n' "$entry" | jq .; fi
exit "$status"
