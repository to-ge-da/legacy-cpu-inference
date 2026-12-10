#!/usr/bin/env bash
# End-to-end CLI smoke tests for scripts/ (no network, no root, no host mutation).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly ROOT

TMP_ROOT="$(mktemp -d)"
readonly TMP_ROOT
trap 'rm -rf "${TMP_ROOT}"' EXIT

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

pass() {
  printf 'ok: %s\n' "$*"
}

last_nonempty_line() {
  awk 'NF { line = $0 } END { print line }' "$1"
}

run_capture() {
  local out_file="$1"
  shift
  local ec=0
  "$@" >"${out_file}" 2>&1 || ec=$?
  printf '%s' "${ec}"
}

run_capture_stdout() {
  local out_file="$1"
  shift
  local ec=0
  "$@" >"${out_file}" || ec=$?
  printf '%s' "${ec}"
}

assert_check_exit() {
  local label="$1"
  local ec="$2"
  if [[ "${ec}" -ne 0 && "${ec}" -ne 1 ]]; then
    fail "${label} exited ${ec}, expected 0 or 1"
  fi
}

# --- llama.sh: CLI usage & help ---
bash "${ROOT}/scripts/llama.sh" --help >/dev/null

ec="$(run_capture "${TMP_ROOT}/llama-help.out" bash "${ROOT}/scripts/llama.sh" help)"
[[ "${ec}" -eq 2 ]] || fail "llama.sh bare help exited ${ec}, expected 2"

ec="$(run_capture "${TMP_ROOT}/llama-flag.out" bash "${ROOT}/scripts/llama.sh" --nope)"
[[ "${ec}" -eq 2 ]] || fail "llama.sh unknown flag exited ${ec}, expected 2"
pass "llama.sh CLI help and exit codes"

# --- llama.sh check: output shape and ordering ---
llama_check="${TMP_ROOT}/llama-check.out"
ec="$(run_capture_stdout "${llama_check}" bash "${ROOT}/scripts/llama.sh" check)"
assert_check_exit "llama.sh check" "${ec}"

grep -E -q 'verdict:[[:space:]]+(ready|not ready)$' <<<"$(last_nonempty_line "${llama_check}")" ||
  fail "verdict must be last non-empty line"
grep -E -q '^  \[[^]]+\] ram[[:space:]]+[0-9]+ GB total / [0-9]+ GB available$' "${llama_check}" ||
  fail "missing or malformed ram row"
grep -E -q '^  \[[^]]+\] disk[[:space:]]+' "${llama_check}" ||
  fail "missing disk row"
grep -E -q '^  \[[^]]+\] gpu[[:space:]]+' "${llama_check}" ||
  fail "missing gpu row"
grep -E -q '^  \[[^]]+\] service[[:space:]]+' "${llama_check}" ||
  fail "missing service row"
if grep -E -q '^  \[no\] gpu[[:space:]]' "${llama_check}"; then
  fail "gpu row must not use [no]"
fi

gpu_line="$(grep -nE '^  \[[^]]+\] gpu[[:space:]]' "${llama_check}" | head -n1 | cut -d: -f1)"
cores_line="$(grep -nE '^  \[[^]]+\] cores[[:space:]]' "${llama_check}" | head -n1 | cut -d: -f1)"
sse_line="$(grep -nE '^  \[[^]]+\] sse4\.2[[:space:]]' "${llama_check}" | head -n1 | cut -d: -f1)"
if [[ -z "${gpu_line}" || -z "${cores_line}" || -z "${sse_line}" ]]; then
  fail "missing gpu/cores/sse4.2 rows"
fi
if [[ "${gpu_line}" -le "${sse_line}" || "${gpu_line}" -ge "${cores_line}" ]]; then
  fail "gpu must sit after sse4.2 and before cores (${sse_line}/${gpu_line}/${cores_line})"
fi

if grep -E -q '^  \[.*[[:space:]]$' "${llama_check}"; then
  fail "check rows have trailing whitespace"
fi
if grep -E -q '^  \[!!\] avx512f[[:space:]]' "${llama_check}"; then
  fail "avx512f must not use [!!]"
fi
pass "llama.sh check layout"

# --- llama.sh check: GPU, disk & missing-llama fixtures ---
empty_home="${TMP_ROOT}/empty-home"
setup_stub="${TMP_ROOT}/setup-stub"
curl_stub="${TMP_ROOT}/curl-stub"
mise_stub="${TMP_ROOT}/mise-stub"
hf_stub="${TMP_ROOT}/hf-stub"
mkdir -p "${empty_home}" "${setup_stub}" "${curl_stub}" "${mise_stub}" "${hf_stub}"

if [[ ! -x /usr/bin/llama-server && ! -x /bin/llama-server && ! -x /usr/bin/llama && ! -x /bin/llama ]]; then
  missing_llama="${TMP_ROOT}/check-missing-llama.out"
  ec="$(run_capture_stdout "${missing_llama}" env HOME="${empty_home}" PATH="/usr/bin:/bin" bash "${ROOT}/scripts/llama.sh" check)"
  [[ "${ec}" -eq 1 ]] || fail "check without llama exited ${ec}, expected 1"
  grep -E -q '^  \[no\] llama[[:space:]]+not found -> \./scripts/llama\.sh setup$' "${missing_llama}" ||
    fail "missing llama without inline setup fix"
  if [[ "$(grep -c 'not found -> \./scripts/llama\.sh setup' "${missing_llama}")" -ne 1 ]]; then
    fail "llama fix repeated"
  fi
fi

gpu_none="${TMP_ROOT}/gpu-none.out"
ec="$(run_capture_stdout "${gpu_none}" env LLAMA_GPU_LSPCI='' LLAMA_NVIDIA_SMI_OUT='' bash "${ROOT}/scripts/llama.sh" check)"
assert_check_exit "gpu-none check" "${ec}"
grep -E -q '^  \[i \] gpu[[:space:]]+none \(CPU only\)$' "${gpu_none}" ||
  fail "gpu-none row mismatch"
grep -E -q 'verdict:[[:space:]]+(ready|not ready)$' <<<"$(last_nonempty_line "${gpu_none}")" ||
  fail "gpu-none verdict not last"

gpu_fx="${TMP_ROOT}/gpu-fx.out"
ec="$(run_capture_stdout "${gpu_fx}" env \
  LLAMA_GPU_LSPCI='01:00.0 VGA compatible controller [0300]: Generic NVIDIA GPU [10de:2504] (rev a1)' \
  LLAMA_NVIDIA_SMI_OUT='Generic NVIDIA GPU, 12288 MiB' \
  bash "${ROOT}/scripts/llama.sh" check)"
assert_check_exit "nvidia gpu fixture check" "${ec}"
grep -E -q '^  \[ok\] gpu[[:space:]]+Generic NVIDIA GPU \(12 GB, cuda\)$' "${gpu_fx}" ||
  fail "nvidia gpu fixture mismatch"
if grep -E -q 'gpu[[:space:]].*->' "${gpu_fx}"; then
  fail "gpu row must not use arrow fix syntax"
fi

disk_out="${TMP_ROOT}/disk-sata.out"
ec="$(run_capture_stdout "${disk_out}" env \
  LLAMA_DF_SOURCE=/dev/testdisk LLAMA_LSBLK_ROTA=0 LLAMA_LSBLK_TRAN=sata \
  bash "${ROOT}/scripts/llama.sh" check)"
assert_check_exit "disk SATA fixture check" "${ec}"
grep -E -q 'GB free \(SATA SSD\)' "${disk_out}" || fail "SATA SSD override mismatch"

nvme_out="${TMP_ROOT}/disk-nvme.out"
ec="$(run_capture_stdout "${nvme_out}" env \
  LLAMA_DF_SOURCE=/dev/nvme0n1 LLAMA_LSBLK_ROTA=0 LLAMA_LSBLK_TRAN=nvme \
  bash "${ROOT}/scripts/llama.sh" check)"
assert_check_exit "disk NVMe fixture check" "${ec}"
grep -E -q 'GB free \(NVMe\)' "${nvme_out}" || fail "NVMe override mismatch"
pass "llama.sh check fixtures"

# --- llama.sh setup & model fixtures ---

printf '%s\n' '#!/bin/sh' 'exit 0' >"${setup_stub}/llama-server"
printf '%s\n' '#!/bin/sh' 'exit 0' >"${curl_stub}/llama"
printf '%s\n' '#!/bin/sh' 'exit 0' >"${mise_stub}/mise"
printf '%s\n' '#!/bin/sh' 'exit 0' >"${hf_stub}/hf"
chmod +x "${setup_stub}/llama-server" "${curl_stub}/llama" "${mise_stub}/mise" "${hf_stub}/hf"

setup_out="${TMP_ROOT}/setup-path.out"
HOME="${empty_home}" PATH="${setup_stub}:/usr/bin:/bin" \
  bash "${ROOT}/scripts/llama.sh" setup >"${setup_out}"
grep -E -q 'already installed \(PATH\)' "${setup_out}" || fail "setup PATH detection"
grep -E -q 'verdict:[[:space:]]+nothing to do$' <<<"$(last_nonempty_line "${setup_out}")" ||
  fail "setup PATH verdict"

curl_setup="${TMP_ROOT}/setup-curl.out"
HOME="${empty_home}" PATH="${curl_stub}:/usr/bin:/bin" \
  bash "${ROOT}/scripts/llama.sh" setup >"${curl_setup}"
grep -E -q 'already installed \(curl\)' "${curl_setup}" || fail "setup curl detection"

no_mise_out="${TMP_ROOT}/setup-nomise.out"
ec="$(run_capture_stdout "${no_mise_out}" env HOME="${empty_home}" PATH="/usr/bin:/bin" bash "${ROOT}/scripts/llama.sh" setup)"
[[ "${ec}" -ne 0 ]] || fail "setup without mise should fail"
grep -E -q 'llama\.cpp.*not installed' "${no_mise_out}" || fail "no-mise missing llama status"
grep -E -q 'mise.*not found' "${no_mise_out}" || fail "no-mise missing mise status"
grep -F -q 'curl https://mise.run | sh' "${no_mise_out}" || fail "no-mise missing mise installer"
grep -F -q 'curl -LsSf https://llama.app/install.sh | sh' "${no_mise_out}" || fail "no-mise missing llama installer"
grep -E -q 'verdict:[[:space:]]+not installed, install one of these and run setup again$' \
  <<<"$(last_nonempty_line "${no_mise_out}")" || fail "no-mise verdict"

dry_setup="${TMP_ROOT}/setup-dry.out"
HOME="${empty_home}" PATH="${mise_stub}:/usr/bin:/bin" \
  bash "${ROOT}/scripts/llama.sh" setup -n >"${dry_setup}"
grep -F -q 'would: mise use -g llama.cpp@latest' "${dry_setup}" || fail "setup dry-run missing @latest"
if grep -E -q 'would: mise use -g llama\.cpp$' "${dry_setup}"; then
  fail "setup dry-run still plans unpinned form"
fi
grep -E -q 'verdict:[[:space:]]+dry-run only \(nothing installed\)$' \
  <<<"$(last_nonempty_line "${dry_setup}")" || fail "setup dry-run verdict"

# --- llama.sh check: minimum build floor (LLAMA_MIN_BUILD) ---
# A stub llama-server on PATH that prints a build id, so the comparison runs
# without a real install. Fixtures use a generic version string only.
build_stub="${TMP_ROOT}/build-stub"
mkdir -p "${build_stub}"
cat >"${build_stub}/llama-server" <<'EOF'
#!/bin/sh
printf 'version: 0.6.0-dev (build 11558, commit c83f3058b)\n'
EOF
chmod +x "${build_stub}/llama-server"

build_ok="${TMP_ROOT}/check-build-ok.out"
ec="$(run_capture_stdout "${build_ok}" env HOME="${empty_home}" PATH="${build_stub}:/usr/bin:/bin" \
  bash "${ROOT}/scripts/llama.sh" check)"
[[ "${ec}" -eq 0 || "${ec}" -eq 1 ]] || fail "build-fixture check exited ${ec}"
grep -F -q 'llama' "${build_ok}" || fail "missing llama row in build fixture"
grep -E -q '^  \[ok\] llama[[:space:]]+PATH \(build 11558\)$' "${build_ok}" ||
  fail "build row should report the parsed build: $(grep llama "${build_ok}")"

below_min="${TMP_ROOT}/check-build-below.out"
ec="$(run_capture_stdout "${below_min}" env HOME="${empty_home}" PATH="${build_stub}:/usr/bin:/bin" \
  LLAMA_MIN_BUILD=11944 bash "${ROOT}/scripts/llama.sh" check)"
[[ "${ec}" -eq 1 ]] || fail "build below minimum exited ${ec}, expected 1"
grep -E -q '^  \[no\] llama[[:space:]]+PATH \(build 11558\) < minimum 11944 -> upgrade to build 11944 or newer$' "${below_min}" ||
  fail "below-minimum row mismatch: $(grep llama "${below_min}")"
grep -E -q 'verdict:[[:space:]]+not ready$' <<<"$(last_nonempty_line "${below_min}")" ||
  fail "below-minimum verdict must be not ready"

# The overall exit code also reflects unrelated rows (disk, curl), which differ
# between hosts, so the floor assertions read the row rather than the exit code.
at_min="${TMP_ROOT}/check-build-equal.out"
run_capture_stdout "${at_min}" env HOME="${empty_home}" PATH="${build_stub}:/usr/bin:/bin" \
  LLAMA_MIN_BUILD=11558 bash "${ROOT}/scripts/llama.sh" check >/dev/null
if grep -E -q '^  \[no\] llama[[:space:]]' "${at_min}"; then
  fail "build equal to minimum must not be rejected: $(grep llama "${at_min}")"
fi
grep -E -q '^  \[ok\] llama[[:space:]]+PATH \(build 11558\)$' "${at_min}" ||
  fail "equal-to-minimum row mismatch"

no_floor="${TMP_ROOT}/check-build-nofloor.out"
run_capture_stdout "${no_floor}" env HOME="${empty_home}" PATH="${build_stub}:/usr/bin:/bin" \
  LLAMA_MIN_BUILD=0 bash "${ROOT}/scripts/llama.sh" check >/dev/null
if grep -E -q '^  \[no\] llama[[:space:]]' "${no_floor}"; then
  fail "minimum 0 must disable the floor: $(grep llama "${no_floor}")"
fi

# Same floor on the service row: the build a user unit execs can be older than
# the one on PATH. Stub systemctl + a mise-shaped install dir under HOME.
svc_build="${empty_home}/.local/share/mise/installs/llama-cpp/11558"
mkdir -p "${svc_build}"
# No shebang: a shebang file is a wrapper script to detect_deployed_llama and
# would be scanned for a llama-server path instead of counted as the binary.
printf 'binary-stub\n' >"${svc_build}/llama-server"
chmod +x "${svc_build}/llama-server"
svc_stub="${TMP_ROOT}/svc-stub"
mkdir -p "${svc_stub}"
cat >"${svc_stub}/systemctl" <<EOF
#!/bin/sh
if [ "\$1" = "--user" ] && [ "\$2" = "list-unit-files" ]; then
  printf '%s\\n' "svc.service enabled enabled" "svc2.service enabled enabled"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ]; then
  printf '%s\\n' "[Service]" "ExecStart=${svc_build}/llama-server --port 8080"
  exit 0
fi
exit 1
EOF
chmod +x "${svc_stub}/systemctl"

svc_below="${TMP_ROOT}/check-service-below.out"
ec="$(run_capture_stdout "${svc_below}" env HOME="${empty_home}" PATH="${svc_stub}:/usr/bin:/bin" \
  LLAMA_MIN_BUILD=11944 bash "${ROOT}/scripts/llama.sh" check)"
[[ "${ec}" -eq 1 ]] || fail "service below minimum exited ${ec}, expected 1"
grep -E -q '^  \[no\] service[[:space:]]+svc\.service -> llama-cpp build 11558 < minimum 11944 -> upgrade to build 11944 or newer$' "${svc_below}" ||
  fail "service below-minimum row mismatch: $(grep service "${svc_below}")"
grep -E -q '^  \[no\] service[[:space:]]+svc2\.service -> llama-cpp build 11558 < minimum 11944 -> upgrade to build 11944 or newer$' "${svc_below}" ||
  fail "second service row missing: $(grep service "${svc_below}")"
pass "llama.sh check build floor"

quiet_dry_setup="${TMP_ROOT}/setup-quiet-dry.out"
HOME="${empty_home}" PATH="${mise_stub}:/usr/bin:/bin" \
  bash "${ROOT}/scripts/llama.sh" setup -q -n >"${quiet_dry_setup}"
[[ ! -s "${quiet_dry_setup}" ]] || fail "setup -q -n must suppress stdout (quiet wins)"

model_dry="${TMP_ROOT}/model-dry.out"
PATH="${hf_stub}:${PATH}" bash "${ROOT}/scripts/llama.sh" model org/sample-GGUF -n >"${model_dry}"
grep -F -q 'would: hf download --quiet' "${model_dry}" || fail "model dry-run plan"
grep -E -q 'verdict:[[:space:]]+dry-run only \(nothing downloaded\)$' \
  <<<"$(last_nonempty_line "${model_dry}")" || fail "model dry-run verdict"

ec="$(run_capture "${TMP_ROOT}/model-noarg.out" bash "${ROOT}/scripts/llama.sh" model)"
[[ "${ec}" -eq 2 ]] || fail "model without repo exited ${ec}, expected 2"
pass "llama.sh setup and model fixtures"

# --- llama-governor.sh ---
bash "${ROOT}/scripts/llama-governor.sh" --help >/dev/null
ec="$(run_capture "${TMP_ROOT}/gov-help.out" bash "${ROOT}/scripts/llama-governor.sh" help)"
[[ "${ec}" -eq 2 ]] || fail "governor bare help exited ${ec}, expected 2"

gov_fx="${TMP_ROOT}/gov-cpufreq"
for gov_cpu in cpu0 cpu1; do
  mkdir -p "${gov_fx}/${gov_cpu}/cpufreq"
  printf 'generic_gov' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_governor"
  printf 'performance powersave\n' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_available_governors"
  printf 'generic_driver\n' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_driver"
  printf '2400000\n' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_cur_freq"
  printf '800000\n' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_min_freq"
  printf '3600000\n' >"${gov_fx}/${gov_cpu}/cpufreq/scaling_max_freq"
done

gov_status="${TMP_ROOT}/gov-status.out"
LLAMA_CPUFREQ_ROOT="${gov_fx}" bash "${ROOT}/scripts/llama-governor.sh" status >"${gov_status}"
grep -F -q 'generic_driver' "${gov_status}" || fail "governor status driver"
grep -F -q 'generic_gov' "${gov_status}" || fail "governor status current"

gov_report="${TMP_ROOT}/gov-report.out"
LLAMA_CPUFREQ_ROOT="${gov_fx}" bash "${ROOT}/scripts/llama-governor.sh" report >"${gov_report}"
grep -F -q '2.40 GHz' "${gov_report}" || fail "governor report freq"

gov_dry="${TMP_ROOT}/gov-dry.out"
LLAMA_CPUFREQ_ROOT="${gov_fx}" bash "${ROOT}/scripts/llama-governor.sh" apply -n >"${gov_dry}"
grep -F -q 'would: set cpu0 governor -> performance' "${gov_dry}" || fail "governor apply -n cpu0"
grep -F -q 'would: set cpu1 governor -> performance' "${gov_dry}" || fail "governor apply -n cpu1"
grep -F -q 'generic_gov' "${gov_fx}/cpu0/cpufreq/scaling_governor" || fail "governor apply -n mutated state"

gov_quiet_dry="${TMP_ROOT}/gov-quiet-dry.out"
LLAMA_CPUFREQ_ROOT="${gov_fx}" bash "${ROOT}/scripts/llama-governor.sh" apply -q -n >"${gov_quiet_dry}"
[[ ! -s "${gov_quiet_dry}" ]] || fail "governor apply -q -n must suppress stdout (quiet wins)"

gov_state="${TMP_ROOT}/gov-prev-state"
printf 'powersave\n' >"${gov_state}"
gov_revert="${TMP_ROOT}/gov-revert.out"
LLAMA_CPUFREQ_ROOT="${gov_fx}" LLAMA_GOVERNOR_STATE="${gov_state}" \
  bash "${ROOT}/scripts/llama-governor.sh" revert -n >"${gov_revert}"
grep -F -q 'would: restore governor -> powersave' "${gov_revert}" || fail "governor revert -n"

ec="$(run_capture "${TMP_ROOT}/gov-bad.out" env LLAMA_CPUFREQ_ROOT="${gov_fx}" bash "${ROOT}/scripts/llama-governor.sh" apply turbo)"
[[ "${ec}" -eq 1 ]] || fail "governor apply unknown exited ${ec}, expected 1"
pass "llama-governor.sh CLI smoke"

# --- Python benchmark CLIs ---
for py_script in "${ROOT}"/scripts/*.py; do
  python3 "${py_script}" --help >/dev/null
done

ec="$(run_capture "${TMP_ROOT}/prefill-noarg.out" python3 "${ROOT}/scripts/bench-prefill.py")"
[[ "${ec}" -eq 2 ]] || fail "bench-prefill.py without required flags exited ${ec}, expected 2"

ec="$(run_capture "${TMP_ROOT}/verdicts-noarg.out" python3 "${ROOT}/scripts/bench-approval-verdicts.py")"
[[ "${ec}" -eq 2 ]] || fail "bench-approval-verdicts.py without required flags exited ${ec}, expected 2"
pass "python benchmark CLI smoke"

printf 'all smoke tests passed\n'
