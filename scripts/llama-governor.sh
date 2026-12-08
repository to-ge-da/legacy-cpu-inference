#!/usr/bin/env bash
# Read and switch the CPU frequency-scaling governor; report per-CPU clocks.
# status/report are read-only; apply/revert require root.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# Path is dynamic (${SCRIPT_DIR}); file lives at scripts/lib/ui.sh.
# shellcheck source=scripts/lib/ui.sh
source "${SCRIPT_DIR}/lib/ui.sh"

# Env / test hooks:
#   LLAMA_CPUFREQ_ROOT     override /sys/devices/system/cpu root (tests)
#   LLAMA_GOVERNOR_STATE   override previous-governor state path
#                          (default: /run/llama-governor-previous)

# CPU dirs under the root carry the form cpu<N> with a cpufreq subdir.
readonly CPU_GLOB_PREFIX='cpu'

DRY_RUN=0
QUIET=0
export QUIET
COMMAND="status"
APPLY_GOVERNOR=""

usage() {
  cat <<'EOF'
Usage: llama-governor.sh [<command>] [options]

Commands:
  status                 Read-only governor summary (default)
  apply [governor]       Set the governor on every CPU (default: performance)
  revert                 Restore the governor recorded by the last apply
  report                 Read-only per-CPU frequency table (A/B evidence)

Options:
  -n, --dry-run          Print planned actions; write nothing
  -q, --quiet            Suppress non-error stdout
  -h, --help             Show this help

Notes:
  revert restores one value: the governor of the first CPU, recorded before
  the most recent apply that changed something.

Examples:
  llama-governor.sh status
  llama-governor.sh apply performance
  llama-governor.sh revert
  llama-governor.sh report
EOF
}

die() { ui_die "$@"; }
usage_err() { ui_usage_err "$@"; }
say() { ui_say "$@"; }
warn() { ui_warn "$@"; }

# --- pure helpers (unit-tested) ---

# Comma/space list of governors -> newline list.
parse_governor_list() {
  # Governors list on stdin (comma/space separated) -> newline list.
  tr ' \t,' '\n' | sed '/^$/d'
}

# Reads a newline list on stdin; true when every line equals $1 (and >0 lines).
all_governors_are() {
  local want="$1"
  local line
  local seen=0
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    [[ "${line}" == "${want}" ]] || return 1
    seen=1
  done
  [[ "${seen}" -eq 1 ]]
}

# kHz -> human GHz with two decimals.
format_freq_ghz() {
  local khz="$1"
  awk -v k="${khz}" 'BEGIN { printf "%.2f GHz", k / 1000000 }'
}

# --- filesystem layer (overridable in tests) ---

cpufreq_root() {
  printf '%s' "${LLAMA_CPUFREQ_ROOT:-/sys/devices/system/cpu}"
}

list_cpu_dirs() {
  local root
  root="$(cpufreq_root)"
  find "${root}" -maxdepth 1 -type d -name "${CPU_GLOB_PREFIX}[0-9]*" -print |
    while IFS= read -r d; do
      # if/fi, not && — a cpuN without cpufreq must not fail the pipeline
      # under set -e -o pipefail.
      if [[ -d "${d}/cpufreq" ]]; then
        printf '%s\n' "${d}"
      fi
    done | sort -V
}

read_sys_file() {
  # $1 = cpu dir, $2 = file name under cpufreq/. Output always newline-terminated,
  # so multi-file concatenations keep one value per line even when a source
  # file lacks the trailing newline.
  local dir="$1"
  local name="$2"
  (cat "${dir}/cpufreq/${name}" 2>/dev/null && printf '\n') || true
}

require_root() {
  [[ "${EUID}" -eq 0 ]] || die "apply/revert require root."
}

STATE_FILE="${LLAMA_GOVERNOR_STATE:-/run/llama-governor-previous}"
readonly STATE_FILE

# --- commands ---

cmd_status() {
  local dirs
  dirs="$(list_cpu_dirs)"
  [[ -n "${dirs}" ]] || die "no cpufreq-capable CPUs found under $(cpufreq_root)."
  ui_banner "CPU governor status"
  local first
  first="$(printf '%s\n' "${dirs}" | head -n 1)"
  ui_kv "driver" "$(read_sys_file "${first}" scaling_driver)"
  ui_kv "available" "$(read_sys_file "${first}" scaling_available_governors | tr '\n' ' ' | sed 's/ *$//')"
  local d gov
  while IFS= read -r d; do
    gov="$(read_sys_file "${d}" scaling_governor)"
    ui_kv "$(basename "${d}")" "${gov}"
  done <<<"${dirs}"
}

cmd_report() {
  local dirs
  dirs="$(list_cpu_dirs)"
  [[ -n "${dirs}" ]] || die "no cpufreq-capable CPUs found under $(cpufreq_root)."
  ui_banner "CPU frequency report"
  ui_kv "governor" "$(read_sys_file "$(printf '%s\n' "${dirs}" | head -n 1)" scaling_governor)"
  local d cur min max
  while IFS= read -r d; do
    cur="$(read_sys_file "${d}" scaling_cur_freq)"
    min="$(read_sys_file "${d}" scaling_min_freq)"
    max="$(read_sys_file "${d}" scaling_max_freq)"
    ui_row info "$(basename "${d}")" "$(format_freq_ghz "${cur:-0}")  [$(format_freq_ghz "${min:-0}") - $(format_freq_ghz "${max:-0}")]"
  done <<<"${dirs}"
  say ""
  say "Capture before and after the governor change; compare the idle clock"
  say "floor and the prefill latency in benchmarks/ (protocol there)."
}

set_governor_on_all() {
  # $1 = governor; root already checked when not dry-run. Idempotent.
  local want="$1"
  local dirs
  dirs="$(list_cpu_dirs)"
  [[ -n "${dirs}" ]] || die "no cpufreq-capable CPUs found under $(cpufreq_root)."
  local current
  current="$(printf '%s\n' "${dirs}" | while IFS= read -r d; do
    read_sys_file "${d}" scaling_governor
  done)"
  if printf '%s\n' "${current}" | all_governors_are "${want}"; then
    say "unchanged"
    return 0
  fi
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    local d
    while IFS= read -r d; do
      say "would: set $(basename "${d}") governor -> ${want}"
    done <<<"${dirs}"
    return 0
  fi
  # Real change ahead: record the pre-change governor for revert.
  mkdir -p "$(dirname "${STATE_FILE}")"
  printf '%s\n' "$(read_sys_file "$(printf '%s\n' "${dirs}" | head -n 1)" scaling_governor)" >"${STATE_FILE}"
  local d
  while IFS= read -r d; do
    printf '%s' "${want}" >"${d}/cpufreq/scaling_governor"
  done <<<"${dirs}"
  say "set ${want} on $(printf '%s\n' "${dirs}" | wc -l) CPUs"
}

cmd_apply() {
  local want="${APPLY_GOVERNOR:-performance}"
  local dirs first avail
  dirs="$(list_cpu_dirs)"
  [[ -n "${dirs}" ]] || die "no cpufreq-capable CPUs found under $(cpufreq_root)."
  first="$(printf '%s\n' "${dirs}" | head -n 1)"
  avail="$(read_sys_file "${first}" scaling_available_governors)"
  if [[ -n "${avail}" ]] && ! printf '%s\n' "${avail}" | parse_governor_list | grep -qxF "${want}"; then
    die "governor '${want}' not offered by the driver (available: $(printf '%s' "${avail}" | tr '\n' ' '))."
  fi
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    require_root
  fi
  ui_banner "CPU governor apply"
  set_governor_on_all "${want}"
}

cmd_revert() {
  if [[ "${DRY_RUN}" -eq 0 ]]; then
    require_root
  fi
  ui_banner "CPU governor revert"
  [[ -f "${STATE_FILE}" ]] || die "no previous governor recorded; nothing to revert."
  local previous
  previous="$(cat "${STATE_FILE}")"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    say "would: restore governor -> ${previous}"
  else
    set_governor_on_all "${previous}"
    rm -f "${STATE_FILE}"
  fi
}

# --- CLI ---

parse_args() {
  local positional=()
  while [[ $# -gt 0 ]]; do
    case "$1" in
      -h | --help)
        usage
        exit 0
        ;;
      -n | --dry-run)
        DRY_RUN=1
        shift
        ;;
      -q | --quiet)
        QUIET=1
        shift
        ;;
      --)
        shift
        positional+=("$@")
        break
        ;;
      -*)
        usage_err "unknown option: $1."
        ;;
      *)
        positional+=("$1")
        shift
        ;;
    esac
  done
  if [[ "${#positional[@]}" -gt 0 ]]; then
    COMMAND="${positional[0]}"
    if [[ "${COMMAND}" == "apply" ]]; then
      [[ "${#positional[@]}" -le 2 ]] || usage_err "apply takes at most one governor."
      [[ "${#positional[@]}" -eq 2 ]] && APPLY_GOVERNOR="${positional[1]}"
    else
      [[ "${#positional[@]}" -eq 1 ]] || usage_err "command ${COMMAND} takes no arguments."
    fi
  fi
  case "${COMMAND}" in
    status | apply | revert | report) ;;
    *) usage_err "unknown command: ${COMMAND}." ;;
  esac
}

main() {
  parse_args "$@"
  case "${COMMAND}" in
    status) cmd_status ;;
    report) cmd_report ;;
    apply) cmd_apply ;;
    revert) cmd_revert ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
