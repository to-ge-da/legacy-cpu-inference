#!/usr/bin/env bash
# Unit tests for pure helpers in scripts/llama-governor.sh (sourced; no sysfs).
# Fixtures are generic only (no real hostnames, IPs, or CPU models).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Path is dynamic (${ROOT}); file lives at scripts/llama-governor.sh.
# shellcheck source=scripts/llama-governor.sh
source "${ROOT}/scripts/llama-governor.sh"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

pass() {
  printf 'ok: %s\n' "$*"
}

# parse_governor_list: comma/space separated stdin -> newline list
[[ "$(printf 'performance powersave,ondemand\n' | parse_governor_list)" == $'performance\npowersave\nondemand' ]] ||
  fail "parse_governor_list comma/space"
[[ "$(printf '  a  \n\n b\n' | parse_governor_list)" == $'a\nb' ]] ||
  fail "parse_governor_list trims and drops empties"
[[ -z "$(printf '\n' | parse_governor_list)" ]] || fail "parse_governor_list empty"
pass "parse_governor_list"

# all_governors_are: every line equals want, at least one line
printf 'performance\nperformance\n' | all_governors_are performance || fail "all match"
printf 'performance\nondemand\n' | all_governors_are performance && fail "one differs"
printf '' | all_governors_are performance && fail "empty list must not match"
printf '\n' | all_governors_are performance && fail "blank line must not match"
pass "all_governors_are"

# format_freq_ghz
[[ "$(format_freq_ghz 3600000)" == "3.60 GHz" ]] || fail "3.6 GHz"
[[ "$(format_freq_ghz 1200000)" == "1.20 GHz" ]] || fail "1.2 GHz"
[[ "$(format_freq_ghz 800000)" == "0.80 GHz" ]] || fail "0.8 GHz"
pass "format_freq_ghz"

# Filesystem layer against a fixture tree (no trailing newline in governor files)
FIXTURE="$(mktemp -d)"
trap 'rm -rf "${FIXTURE}"' EXIT
for cpu in cpu0 cpu1 cpu3; do
  mkdir -p "${FIXTURE}/${cpu}/cpufreq"
  printf 'generic_gov' >"${FIXTURE}/${cpu}/cpufreq/scaling_governor"
  printf 'performance powersave\n' >"${FIXTURE}/${cpu}/cpufreq/scaling_available_governors"
done
mkdir -p "${FIXTURE}/cpu2" # no cpufreq subdir -> must be skipped

export LLAMA_CPUFREQ_ROOT="${FIXTURE}"
mapfile -t dirs < <(list_cpu_dirs)
[[ "${#dirs[@]}" -eq 3 ]] || fail "list_cpu_dirs skipped cpu2 without cpufreq"
[[ "$(basename "${dirs[0]}")" == "cpu0" && "$(basename "${dirs[2]}")" == "cpu3" ]] ||
  fail "list_cpu_dirs sort order"

out="$(list_cpu_dirs | while IFS= read -r d; do read_sys_file "${d}" scaling_governor; done)"
# all_governors_are signals by exit status, not stdout.
printf '%s\n' "${out}" | all_governors_are generic_gov ||
  fail "read_sys_file newline normalization keeps one value per line"

[[ "$(read_sys_file "${FIXTURE}/cpu9" scaling_governor)" == "" ]] ||
  fail "read_sys_file missing file -> empty"
pass "filesystem layer"

# Default state path is under /run; env override is documented for tests/hosts.
[[ "${STATE_FILE}" == /run/llama-governor-previous ]] ||
  fail "default STATE_FILE is /run/llama-governor-previous (got ${STATE_FILE})"
pass "STATE_FILE default"

# cmd_apply must reject an empty cpufreq tree before reading governors.
empty_fx="$(mktemp -d)"
export LLAMA_CPUFREQ_ROOT="${empty_fx}"
mkdir -p "${empty_fx}/cpu0" # no cpufreq subdir
set +e
apply_out="$(QUIET=1 DRY_RUN=1 cmd_apply 2>&1)"
apply_ec=$?
set -e
[[ "${apply_ec}" -eq 1 ]] || fail "cmd_apply with no cpufreq CPUs exited ${apply_ec}, expected 1"
printf '%s\n' "${apply_out}" | grep -q 'no cpufreq-capable CPUs' ||
  fail "cmd_apply empty tree message"
export LLAMA_CPUFREQ_ROOT="${FIXTURE}"
pass "cmd_apply empty cpufreq tree"

pass "all governor unit tests"
