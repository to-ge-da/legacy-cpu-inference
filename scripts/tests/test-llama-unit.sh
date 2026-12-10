#!/usr/bin/env bash
# Unit tests for pure helpers in scripts/llama.sh (sourced; no network/build).
# Fixtures are generic only (no real usernames, host paths, CPU models, or distros).
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# Path is dynamic (${ROOT}); file lives at scripts/llama.sh.
# shellcheck source=scripts/llama.sh
source "${ROOT}/scripts/llama.sh"

fail() {
  printf 'FAIL: %s\n' "$*" >&2
  exit 1
}

pass() {
  printf 'ok: %s\n' "$*"
}

# cpu_has_flag
cpu_has_flag "fpu vme de pse avx avx2" avx || fail "avx should be present"
cpu_has_flag "fpu vme de pse avx avx2" avx512f && fail "avx512f should be absent"
pass "cpu_has_flag"

# CPU model parse / display (generic fixtures only; no real host CPU strings)
cpuinfo_fx=$'processor\t: 0\nvendor_id\t: GenuineGeneric\nmodel name\t: Generic CPU Model\nflags\t\t: fpu avx avx2\n'
[[ "$(parse_cpu_model_from_cpuinfo "${cpuinfo_fx}")" == "Generic CPU Model" ]] || fail "cpuinfo model"
[[ "$(parse_cpu_model_from_cpuinfo $'processor\t: 0\nflags\t: fpu\n')" == "" ]] || fail "cpuinfo empty model"
[[ "$(parse_cpu_model_from_lscpu $'Architecture: x86_64\nModel name: Generic Lscpu CPU\n')" == "Generic Lscpu CPU" ]] || fail "lscpu model"
[[ "$(format_cpu_display 'Generic CPU Model' 'x86_64')" == "Generic CPU Model (x86_64)" ]] || fail "format with model"
[[ "$(format_cpu_display '' 'x86_64')" == "x86_64" ]] || fail "format arch-only"
pass "cpu model display"

# parse_version_major_minor / version_ge
read -r maj min <<<"$(parse_version_major_minor 'cmake version 3.28.3')"
[[ "${maj}" == "3" && "${min}" == "28" ]] || fail "parse cmake version"
version_ge 3 28 3 14 || fail "3.28 >= 3.14"
version_ge 3 10 3 14 && fail "3.10 < 3.14"
pass "version helpers"

# parse_llama_build_id: real --version shapes (generic hashes only)
[[ "$(parse_llama_build_id 'b11574')" == "11574" ]] || fail "parse tag b11574"
[[ "$(parse_llama_build_id 'version: 0.6.0-dev (build 11559, commit f2cc7282c)')" == "11559" ]] || fail "parse build NNNN"
[[ "$(parse_llama_build_id 'version: 11574 (b3c4d5e6f)')" == "11574" ]] || fail "must not grab hash b3"
[[ "$(parse_llama_build_id 'version: 0.6.0-dev (commit abcdef12)')" == "" ]] || fail "unknown without build"
pass "llama build id"

# build_below_minimum: floor unset/0/non-numeric or build unknown -> never below
build_below_minimum 11558 11944 || fail "11558 < 11944"
build_below_minimum 11944 11944 && fail "equal builds must not be below"
build_below_minimum 12359 11944 && fail "newer build flagged"
build_below_minimum 11558 '' && fail "unset minimum must not flag"
build_below_minimum 11558 0 && fail "minimum 0 disables the floor"
build_below_minimum 11558 abc && fail "non-numeric minimum must not flag"
build_below_minimum '' 11944 && fail "unknown build must not flag"
build_below_minimum '' '' && fail "both empty must not flag"
pass "build minimum comparison"

# detect_llama_version: reads --version of the resolved binary; unknown stays empty
version_bin="$(mktemp -d)"
cat >"${version_bin}/llama-server" <<'EOF'
#!/bin/sh
printf 'version: 0.6.0-dev (build 11558, commit c83f3058b)\n'
EOF
chmod +x "${version_bin}/llama-server"
LLAMA_BUILT="yes"
LLAMA_BIN="${version_bin}/llama-server"
detect_llama_version
[[ "${LLAMA_BUILD_ID}" == "11558" ]] || fail "detect build: ${LLAMA_BUILD_ID}"

cat >"${version_bin}/llama-server" <<'EOF'
#!/bin/sh
printf 'version: 0.6.0-dev (commit abcdef12)\n'
EOF
chmod +x "${version_bin}/llama-server"
detect_llama_version
[[ -z "${LLAMA_BUILD_ID}" ]] || fail "unparseable version must stay empty: ${LLAMA_BUILD_ID}"

LLAMA_BUILT="no"
LLAMA_BIN=""
detect_llama_version
[[ -z "${LLAMA_BUILD_ID}" ]] || fail "unbuilt host must have no build id"
rm -rf "${version_bin}"
pass "detect llama version"

# home_display_path
HOME=/home/user
# shellcheck disable=SC2088
[[ "$(home_display_path '/home/user/.local/bin/llama-server')" == '~/.local/bin/llama-server' ]] || fail "home tilde"
[[ "$(home_display_path '/opt/llama/bin/llama-server')" == '/opt/llama/bin/llama-server' ]] || fail "non-home path"
# shellcheck disable=SC2088
[[ "$(home_display_path '/home/user')" == '~' ]] || fail "home alone"
pass "home_display_path"

# path_is_mise_install
path_is_mise_install '/home/user/.local/share/mise/installs/llama-cpp/11559/llama-server' || fail "mise path"
path_is_mise_install '/home/user/.local/bin/llama-server' && fail "non-mise path"
pass "path_is_mise_install"

# hf helpers
[[ "$(hf_repo_basename 'org/model-GGUF')" == "model-GGUF" ]] || fail "repo basename"
[[ "$(ensure_gguf_include '*.gguf')" == '*.gguf' ]] || fail "include default"
[[ "$(ensure_gguf_include '*Q8_0*')" == '*Q8_0*.gguf' ]] || fail "include force gguf"
[[ "$(ensure_gguf_include 'weights.gguf')" == 'weights.gguf' ]] || fail "include already gguf"
pass "hf helpers"

# format_byte_size
[[ "$(format_byte_size 500)" == "500 B" ]] || fail "bytes"
[[ "$(format_byte_size 1500)" == "2 KB" ]] || fail "kb"
[[ "$(format_byte_size 1500000)" == "2 MB" ]] || fail "mb"
[[ "$(format_byte_size 1500000000)" == "2 GB" ]] || fail "gb"
pass "format_byte_size"

# bytes_to_decimal_gb (1 GB = 10^9 bytes, nearest)
[[ "$(bytes_to_decimal_gb 0)" == "0" ]] || fail "0 bytes"
[[ "$(bytes_to_decimal_gb 1000000000)" == "1" ]] || fail "1e9"
[[ "$(bytes_to_decimal_gb 1499999999)" == "1" ]] || fail "round down"
[[ "$(bytes_to_decimal_gb 1500000000)" == "2" ]] || fail "round up"
[[ "$(bytes_to_decimal_gb 24000000000)" == "24" ]] || fail "24 GB"
pass "bytes_to_decimal_gb"

# classify_disk_type
[[ "$(classify_disk_type 0 nvme)" == "NVMe" ]] || fail "nvme"
[[ "$(classify_disk_type 0 sata)" == "SATA SSD" ]] || fail "sata ssd"
[[ "$(classify_disk_type 0 ata)" == "SATA SSD" ]] || fail "ata ssd"
[[ "$(classify_disk_type 1 sata)" == "HDD" ]] || fail "hdd"
[[ "$(classify_disk_type 0 virtio)" == "SSD" ]] || fail "virtio ssd"
[[ "$(classify_disk_type '' '')" == "unknown" ]] || fail "unknown"
pass "classify_disk_type"

# tool_mark: missing is never ok
[[ "$(tool_mark missing)" == "no" ]] || fail "missing mark"
[[ "$(tool_mark '')" == "no" ]] || fail "empty mark"
[[ "$(tool_mark 'gcc version 12.2.0')" == "ok" ]] || fail "present mark"
pass "tool_mark"

# GPU helpers (generic fixtures only; no personal hardware strings)
[[ "$(normalize_pci_id '0x10DE')" == "10de" ]] || fail "normalize pci"
[[ "$(gpu_vendor_label 10de)" == "NVIDIA" ]] || fail "vendor nvidia"
[[ "$(gpu_vendor_label 1002)" == "AMD" ]] || fail "vendor amd"
[[ "$(gpu_vendor_label 8086)" == "Intel" ]] || fail "vendor intel"
[[ "$(gpu_vendor_label abcd)" == "unknown" ]] || fail "vendor unknown"
[[ "$(gpu_backend_for_vendor 10de)" == "cuda" ]] || fail "backend cuda"
[[ "$(gpu_backend_for_vendor 1002)" == "rocm" ]] || fail "backend rocm"
[[ "$(gpu_backend_for_vendor 8086)" == "vulkan" ]] || fail "backend intel vulkan"
[[ "$(gpu_backend_for_vendor abcd)" == "vulkan" ]] || fail "backend unknown vulkan"
gpu_is_integrated 8086 1 "Generic Intel Graphics" || fail "intel integrated"
gpu_is_integrated 10de 0 "Generic NVIDIA GPU" && fail "nvidia not integrated"
gpu_is_integrated 1002 1 "Generic AMD Graphics" || fail "amd apu integrated"
gpu_is_integrated 1002 1 "Generic AMD Radeon Device" && fail "amd discrete boot_vga not apu"
[[ "$(format_gpu_value 'Generic NVIDIA GPU' 0 cuda 12)" == "Generic NVIDIA GPU (12 GB, cuda)" ]] || fail "format vram"
[[ "$(format_gpu_value 'Generic Intel Graphics' 1 vulkan '')" == "Generic Intel Graphics (integrated, vulkan)" ]] || fail "format integrated"
[[ "$(format_gpu_value 'Generic AMD GPU' 0 rocm '')" == "Generic AMD GPU (rocm)" ]] || fail "format dedicated"
[[ "$(vram_mib_to_gb 12288)" == "12" ]] || fail "vram mib"
[[ "$(vram_mib_to_gb '')" == "" ]] || fail "vram empty"
IFS=$'\t' read -r smi_n smi_g <<<"$(parse_nvidia_smi_line 'Generic NVIDIA GPU, 12288 MiB')"
[[ "${smi_n}" == "Generic NVIDIA GPU" && "${smi_g}" == "12" ]] || fail "parse smi: ${smi_n}/${smi_g}"
lspci_fx=$'00:02.0 VGA compatible controller [0300]: Generic Intel Graphics [8086:0412] (rev 06)\n01:00.0 VGA compatible controller [0300]: Generic NVIDIA GPU [10de:2504] (rev a1)\n'
lspci_parsed="$(parse_lspci_gpus "${lspci_fx}")"
printf '%s\n' "${lspci_parsed}" | grep -E -q '^8086[[:space:]]+Generic Intel Graphics$' || fail "lspci intel: ${lspci_parsed}"
printf '%s\n' "${lspci_parsed}" | grep -E -q '^10de[[:space:]]+Generic NVIDIA GPU$' || fail "lspci nvidia: ${lspci_parsed}"
# detect_gpus: none via empty lspci override
unset LLAMA_GPU_SYS_DIR || true
LLAMA_GPU_LSPCI='' LLAMA_NVIDIA_SMI_OUT='' detect_gpus
[[ "${#GPU_ROWS[@]}" -eq 1 ]] || fail "none row count"
[[ "${GPU_ROWS[0]}" == "info|none (CPU only)" ]] || fail "none row: ${GPU_ROWS[0]}"
# detect_gpus: dedicated + integrated from lspci; nvidia-smi enriches VRAM
LLAMA_GPU_LSPCI="${lspci_fx}"
LLAMA_NVIDIA_SMI_OUT='Generic NVIDIA GPU, 12288 MiB'
detect_gpus
[[ "${#GPU_ROWS[@]}" -eq 2 ]] || fail "two gpu rows: ${#GPU_ROWS[@]}"
[[ "${GPU_ROWS[0]}" == "info|Generic Intel Graphics (integrated, vulkan)" ]] || fail "intel row: ${GPU_ROWS[0]}"
[[ "${GPU_ROWS[1]}" == "ok|Generic NVIDIA GPU (12 GB, cuda)" ]] || fail "nvidia row: ${GPU_ROWS[1]}"
# sysfs fixture
drm_fx="$(mktemp -d)"
mkdir -p "${drm_fx}/card0/device"
printf '0x1002\n' >"${drm_fx}/card0/device/vendor"
printf '0x67df\n' >"${drm_fx}/card0/device/device"
printf '1\n' >"${drm_fx}/card0/device/boot_vga"
unset LLAMA_GPU_LSPCI || true
LLAMA_GPU_SYS_DIR="${drm_fx}" LLAMA_NVIDIA_SMI_OUT='' detect_gpus
[[ "${#GPU_ROWS[@]}" -eq 1 ]] || fail "drm row count"
[[ "${GPU_ROWS[0]}" == "ok|AMD GPU (rocm)" ]] || fail "drm amd: ${GPU_ROWS[0]}"
rm -rf "${drm_fx}"
unset LLAMA_GPU_LSPCI LLAMA_GPU_SYS_DIR LLAMA_NVIDIA_SMI_OUT || true
pass "gpu helpers"

# ui_strip_ansi / ui_visible_width (layout helpers)
[[ "$(ui_strip_ansi $'\033[32mok\033[0m')" == "ok" ]] || fail "strip ansi"
[[ "$(ui_visible_width $'\033[32mok\033[0m')" == "2" ]] || fail "visible ok"
[[ "$(ui_visible_width '!!')" == "2" ]] || fail "visible !!"
[[ "$(ui_visible_width 'llama.cpp host check')" == "20" ]] || fail "title width"
pass "ui width helpers"

# ui_row: no trailing whitespace; value unpadded
QUIET=0
row_ok="$(ui_row ok ram '25 GB total / 23 GB available')"
row_no="$(ui_row no clang missing)"
row_info="$(ui_row info avx512f 'no (optional)')"
[[ "${row_ok}" =~ [[:space:]]$ ]] && fail "row_ok has trailing whitespace: [${row_ok}]"
[[ "${row_no}" =~ [[:space:]]$ ]] && fail "row_no has trailing whitespace"
[[ "${row_ok:0:3}" == "  [" ]] || fail "row prefix"
[[ "${row_ok:7:10}" == "ram       " ]] || fail "ram label field: [${row_ok:7:10}]"
[[ "${row_no:7:10}" == "clang     " ]] || fail "clang label field: [${row_no:7:10}]"
[[ "${row_ok:18}" == "25 GB total / 23 GB available" ]] || fail "ram value: [${row_ok:18}]"
[[ "${row_info:7:10}" == "avx512f   " ]] || fail "avx512f label"
[[ "${row_info}" == *'no (optional)'* ]] || fail "avx512f info value"
pass "ui_row columns"

# Banner: all three box lines share the same visible width; title centered.
box="$(
  QUIET=0
  ui_banner 'llama.cpp host check'
)"
mapfile -t box_lines <<<"${box}"
[[ "${#box_lines[@]}" -eq 3 ]] || fail "banner line count ${#box_lines[@]}"
w0="$(ui_visible_width "${box_lines[0]}")"
w1="$(ui_visible_width "${box_lines[1]}")"
w2="$(ui_visible_width "${box_lines[2]}")"
[[ "${w0}" == "${w1}" && "${w1}" == "${w2}" ]] || fail "banner widths ${w0}/${w1}/${w2}"
[[ "${box_lines[0]}" == +*+ ]] || fail "top border"
[[ "${box_lines[2]}" == +*+ ]] || fail "bottom border"
[[ "${box_lines[1]}" == \|*\| ]] || fail "title borders"
inner=$((w0 - 2))
title_body="${box_lines[1]#|}"
title_body="${title_body%|}"
[[ "$(ui_visible_width "${title_body}")" == "${inner}" ]] || fail "title inner width"
stripped="${title_body#"${title_body%%[![:space:]]*}"}"
stripped="${stripped%"${stripped##*[![:space:]]}"}"
[[ "${stripped}" == "llama.cpp host check" ]] || fail "title text"
pass "ui_banner box"

# Verdict is a single last line, aligned to ui_row columns
QUIET=0
VERDICT="not ready"
verdict_out="$(print_verdict)"
[[ "${verdict_out}" == *"verdict:"*"not ready" ]] || fail "verdict not ready: [${verdict_out}]"
VERDICT="ready"
verdict_out="$(print_verdict)"
[[ "${verdict_out}" == *"verdict:"*"ready" ]] || fail "verdict ready: [${verdict_out}]"
# next:/verdict: share the label column with ui_row labels
row="$(ui_row ok llama.cpp 'already installed (PATH)')"
note="$(ui_note_row 'next:' './scripts/llama.sh check')"
# Value columns start at the same index (prefix + label width + 1)
[[ "${row:18:10}" == "already in" ]] || fail "row value col: [${row:18:10}]"
[[ "${note:18:10}" == "./scripts/" ]] || fail "note value col: [${note:18:10}]"
pass "verdict line"

# Detection fixtures: mise-found / PATH-found / not-found (generic temp trees)
fx="$(mktemp -d)"
mise_root="${fx}/.local/share/mise/installs/llama-cpp/99999"
path_root="${fx}/opt/bin"
stub_bin="${fx}/stub/bin"
mkdir -p "${mise_root}" "${path_root}" "${stub_bin}" "${fx}/prefix/bin"
printf '%s\n' '#!/bin/sh' 'printf "%s\n" "version: 0.0.0-dev (build 99999, commit deadbeef0)"' >"${mise_root}/llama-server"
printf '%s\n' '#!/bin/sh' 'printf "%s\n" "version: 0.0.0-dev (build 88888, commit cafebabe1)"' >"${path_root}/llama-server"
# Stub mise which -> mise install path (override any host mise on PATH)
cat >"${stub_bin}/mise" <<EOF
#!/bin/sh
if [ "\$1" = "which" ] && [ "\$2" = "llama-server" ]; then
  printf '%s\n' "${mise_root}/llama-server"
  exit 0
fi
exit 1
EOF
chmod +x "${mise_root}/llama-server" "${path_root}/llama-server" "${stub_bin}/mise"
hash -r 2>/dev/null || true

# mise-found
PATH="${stub_bin}:/usr/bin:/bin"
detect_llama_built
[[ "${LLAMA_BUILT}" == "yes" ]] || fail "mise-found built"
[[ "${LLAMA_SOURCE}" == "mise" ]] || fail "mise-found source: ${LLAMA_SOURCE}"

# PATH-found (no mise on PATH)
PATH="${path_root}:/usr/bin:/bin"
detect_llama_built
[[ "${LLAMA_BUILT}" == "yes" ]] || fail "path-found built"
[[ "${LLAMA_SOURCE}" == "PATH" ]] || fail "path-found source: ${LLAMA_SOURCE}"

# not-found (empty HOME so curl-installer home fallbacks do not apply)
PATH="/usr/bin:/bin"
HOME="${fx}/empty-home"
mkdir -p "${HOME}"
detect_llama_built
[[ "${LLAMA_BUILT}" == "no" ]] || fail "not-found should be no"
[[ -z "${LLAMA_SOURCE}" ]] || fail "not-found source empty"

# curl unified binary fixture (no llama-server on PATH)
curl_root="${fx}/curlbin"
mkdir -p "${curl_root}"
printf '%s\n' '#!/bin/sh' 'exit 0' >"${curl_root}/llama"
chmod +x "${curl_root}/llama"
PATH="${curl_root}:/usr/bin:/bin"
detect_llama_built
[[ "${LLAMA_BUILT}" == "yes" ]] || fail "curl-found built"
[[ "${LLAMA_SOURCE}" == "curl" ]] || fail "curl-found source: ${LLAMA_SOURCE}"
pass "detect fixtures (mise/path/curl/not-found)"

# list_gguf_files fixture
gguf_dir="${fx}/ggufs"
mkdir -p "${gguf_dir}"
printf 'abc' >"${gguf_dir}/sample.gguf"
list_out="$(list_gguf_files "${gguf_dir}")"
printf '%s\n' "${list_out}" | grep -E -q 'sample\.gguf \(3 B\)' || fail "list gguf: ${list_out}"
pass "list_gguf_files"

# setup: mise is present, but `mise use` fails. Clear error, installer line, no install claim.
fail_bin="${fx}/mise-fail/bin"
mkdir -p "${fail_bin}" "${fx}/empty-home2"
cat >"${fail_bin}/mise" <<'EOF'
#!/bin/sh
echo "no versions found matching date filter" >&2
exit 1
EOF
chmod +x "${fail_bin}/mise"
setup_status=0
setup_out="$(
  PATH="${fail_bin}:/usr/bin:/bin"
  HOME="${fx}/empty-home2"
  DRY_RUN=0
  QUIET=0
  hash -r 2>/dev/null || true
  cmd_setup 2>"${fx}/setup.err"
)" || setup_status=$?
[[ "${setup_status}" -eq 1 ]] || fail "setup status ${setup_status}"
printf '%s\n' "${setup_out}" | grep -F -q "mise use -g llama.cpp@latest failed" || fail "setup out: ${setup_out}"
printf '%s\n' "${setup_out}" | grep -F -q "https://llama.app/install.sh" || fail "setup missing installer: ${setup_out}"
printf '%s\n' "${setup_out}" | grep -F -q "installed (" && fail "setup claimed install: ${setup_out}"
pass "mise resolve failure"

# execstart_bin_candidates: first token plus any /llama-server token; %h expands
HOME="${fx}/svc-home"
mkdir -p "${HOME}"
cands="$(execstart_bin_candidates 'ExecStart=%h/svc/llama-server --model x.gguf')"
[[ "$(printf '%s\n' "${cands}" | head -n1)" == "${HOME}/svc/llama-server" ]] || fail "execstart direct: ${cands}"
cands="$(execstart_bin_candidates 'ExecStart=-%h/svc/run.sh --port 8080')"
[[ "$(printf '%s\n' "${cands}" | head -n1)" == "${HOME}/svc/run.sh" ]] || fail "execstart modifier: ${cands}"
cands="$(execstart_bin_candidates 'ExecStart=/bin/sh -c "exec /opt/llama-server --port 1"')"
printf '%s\n' "${cands}" | grep -Fxq '/opt/llama-server' || fail "execstart sh -c: ${cands}"
cands="$(execstart_bin_candidates 'ExecStart=/usr/sbin/nginx --daemon')"
[[ "${cands}" == "/usr/sbin/nginx" ]] || fail "execstart first token kept: ${cands}"
# A suffixed name is a different binary, not a llama-server candidate.
cands="$(execstart_bin_candidates 'ExecStart=/usr/local/bin/llama-server-new --port 1')"
[[ "${cands}" == "/usr/local/bin/llama-server-new" ]] || fail "execstart suffixed not a candidate: ${cands}"
pass "execstart_bin_candidates"

# llama_build_from_bin: numeric build from a mise llama-cpp install path
svc_root="${HOME}/.local/share/mise/installs/llama-cpp/12359"
mkdir -p "${svc_root}"
printf '%s\n' '#!/bin/sh' 'printf "%s\n" "version: 0.0.0-dev (build 12359, commit deadbeef0)"' >"${svc_root}/llama-server"
chmod +x "${svc_root}/llama-server"
[[ "$(llama_build_from_bin "${svc_root}/llama-server")" == "12359" ]] || fail "build from path"
ln -sfn 12359 "${HOME}/.local/share/mise/installs/llama-cpp/latest"
[[ "$(llama_build_from_bin "${HOME}/.local/share/mise/installs/llama-cpp/latest/llama-server")" == "12359" ]] || fail "build via latest symlink"
[[ -z "$(llama_build_from_bin '/opt/llama/bin/llama-server')" ]] || fail "non-mise build should be empty"
pass "llama_build_from_bin"

# llama_bin_from_wrapper_text: first llama-server path, $HOME/${HOME}/~ expanded
# Fixtures keep $HOME literal on purpose; the function does the expansion.
# shellcheck disable=SC2016
wtext='LLAMA_BIN="$HOME/.local/share/mise/installs/llama-cpp/9999/llama-server"'$'\n''exec "$LLAMA_BIN" --port 8080'
[[ "$(llama_bin_from_wrapper_text "${wtext}")" == "${HOME}/.local/share/mise/installs/llama-cpp/9999/llama-server" ]] || fail "wrapper home expand"
wtext='exec /opt/llama/bin/llama-server --port 1'
[[ "$(llama_bin_from_wrapper_text "${wtext}")" == "/opt/llama/bin/llama-server" ]] || fail "wrapper literal path"
[[ -z "$(llama_bin_from_wrapper_text 'exec nginx --daemon')" ]] || fail "wrapper without llama-server should be empty"
# Suffixed names must not truncate to llama-server (name boundary required).
[[ -z "$(llama_bin_from_wrapper_text 'exec /opt/llama-server-wrapper.sh --port 1')" ]] || fail "wrapper suffixed script"
[[ -z "$(llama_bin_from_wrapper_text 'exec /usr/local/bin/llama-server-new --port 1')" ]] || fail "wrapper suffixed binary"
pass "llama_bin_from_wrapper_text"

# detect_deployed_llama via stub systemctl: wrapper unit resolves to the build
sysctl_bin="${fx}/sysctl-stub"
mkdir -p "${sysctl_bin}"
cat >"${sysctl_bin}/systemctl" <<EOF
#!/bin/sh
if [ "\$1" = "--user" ] && [ "\$2" = "list-unit-files" ]; then
  printf '%s\n' "llama-server.service enabled enabled" "other.service disabled"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ] && [ "\$3" = "llama-server.service" ]; then
  printf '%s\n' "[Service]" "ExecStart=%h/svc/run.sh --port 8080"
  exit 0
fi
exit 1
EOF
chmod +x "${sysctl_bin}/systemctl"
mkdir -p "${HOME}/svc"
# Wrapper fixture keeps $HOME literal; detect_deployed_llama expands it.
# shellcheck disable=SC2016
printf '%s\n' '#!/usr/bin/env bash' 'set -euo pipefail' 'LLAMA_BIN="$HOME/.local/share/mise/installs/llama-cpp/12359/llama-server"' 'exec "$LLAMA_BIN" --port 8080' >"${HOME}/svc/run.sh"
chmod +x "${HOME}/svc/run.sh"
PATH="${sysctl_bin}:/usr/bin:/bin"
hash -r 2>/dev/null || true
detect_deployed_llama
[[ "${#LLAMA_DEPLOYED_UNITS[@]}" -eq 1 ]] || fail "one match expected: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${LLAMA_DEPLOYED_UNITS[0]}" == "llama-server.service" ]] || fail "deployed unit: ${LLAMA_DEPLOYED_UNITS[0]}"
[[ "${LLAMA_DEPLOYED_BINS[0]}" == "${svc_root}/llama-server" ]] || fail "deployed bin: ${LLAMA_DEPLOYED_BINS[0]}"
[[ "${LLAMA_DEPLOYED_BUILDS[0]}" == "12359" ]] || fail "deployed build: ${LLAMA_DEPLOYED_BUILDS[0]}"

# non-mise direct exec -> unit and bin reported, build unknown
nonmise_bin="${HOME}/svc/plain/llama-server"
mkdir -p "$(dirname "${nonmise_bin}")"
printf 'plain-binary-stub\n' >"${nonmise_bin}"
cat >"${sysctl_bin}/systemctl" <<EOF
#!/bin/sh
if [ "\$1" = "--user" ] && [ "\$2" = "list-unit-files" ]; then
  printf '%s\n' "plain.service enabled enabled"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ] && [ "\$3" = "plain.service" ]; then
  printf '%s\n' "[Service]" "ExecStart=%h/svc/plain/llama-server --port 8080"
  exit 0
fi
exit 1
EOF
detect_deployed_llama
[[ "${#LLAMA_DEPLOYED_UNITS[@]}" -eq 1 ]] || fail "one match expected: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${LLAMA_DEPLOYED_UNITS[0]}" == "plain.service" ]] || fail "plain unit: ${LLAMA_DEPLOYED_UNITS[0]}"
[[ "${LLAMA_DEPLOYED_BINS[0]}" == "${nonmise_bin}" ]] || fail "plain bin: ${LLAMA_DEPLOYED_BINS[0]}"
[[ -z "${LLAMA_DEPLOYED_BUILDS[0]}" ]] || fail "plain build should be empty"

# two matching units -> both collected in list-unit-files order (one direct
# exec, one wrapper); shebangless binaries, as real llama-server installs are
new_build_root="${HOME}/.local/share/mise/installs/llama-cpp/13132"
mkdir -p "${new_build_root}"
printf 'binary-stub\n' >"${new_build_root}/llama-server"
chmod +x "${new_build_root}/llama-server"
cat >"${sysctl_bin}/systemctl" <<EOF
#!/bin/sh
if [ "\$1" = "--user" ] && [ "\$2" = "list-unit-files" ]; then
  printf '%s\n' "d1-server.service enabled enabled" "llama-server.service enabled enabled" "web.service enabled enabled"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ] && [ "\$3" = "d1-server.service" ]; then
  printf '%s\n' "[Service]" "ExecStart=${new_build_root}/llama-server --port 8081"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ] && [ "\$3" = "llama-server.service" ]; then
  printf '%s\n' "[Service]" "ExecStart=%h/svc/run.sh --port 8080"
  exit 0
fi
exit 1
EOF
detect_deployed_llama
[[ "${#LLAMA_DEPLOYED_UNITS[@]}" -eq 2 ]] || fail "two matches expected: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${LLAMA_DEPLOYED_UNITS[0]}" == "d1-server.service" ]] || fail "first unit order: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${LLAMA_DEPLOYED_UNITS[1]}" == "llama-server.service" ]] || fail "second unit order: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${LLAMA_DEPLOYED_BINS[0]}" == "${new_build_root}/llama-server" ]] || fail "direct bin: ${LLAMA_DEPLOYED_BINS[0]}"
[[ "${LLAMA_DEPLOYED_BINS[1]}" == "${svc_root}/llama-server" ]] || fail "wrapper bin: ${LLAMA_DEPLOYED_BINS[1]}"
[[ "${LLAMA_DEPLOYED_BUILDS[0]}" == "13132" && "${LLAMA_DEPLOYED_BUILDS[1]}" == "12359" ]] || fail "both builds resolved: ${LLAMA_DEPLOYED_BUILDS[*]}"

# no user unit execs llama-server -> all deployed fields stay empty
cat >"${sysctl_bin}/systemctl" <<EOF
#!/bin/sh
if [ "\$1" = "--user" ] && [ "\$2" = "list-unit-files" ]; then
  printf '%s\n' "web.service enabled enabled"
  exit 0
fi
if [ "\$1" = "--user" ] && [ "\$2" = "cat" ] && [ "\$3" = "web.service" ]; then
  printf '%s\n' "[Service]" "ExecStart=/usr/sbin/nginx --daemon"
  exit 0
fi
exit 1
EOF
detect_deployed_llama
[[ "${#LLAMA_DEPLOYED_UNITS[@]}" -eq 0 ]] || fail "no-unit should stay empty: ${LLAMA_DEPLOYED_UNITS[*]}"
[[ "${#LLAMA_DEPLOYED_BINS[@]}" -eq 0 ]] || fail "no-unit bins should stay empty"
[[ "${#LLAMA_DEPLOYED_BUILDS[@]}" -eq 0 ]] || fail "no-unit builds should stay empty"
pass "detect_deployed_llama"

# setup names the explicit @latest selection, dry-run and real (issue #24)
ok_bin="${fx}/mise-ok/bin"
mkdir -p "${ok_bin}" "${fx}/empty-home3"
printf '%s\n' '#!/bin/sh' 'exit 0' >"${ok_bin}/mise"
chmod +x "${ok_bin}/mise"
PATH="${ok_bin}:/usr/bin:/bin"
HOME="${fx}/empty-home3"
DRY_RUN=1
QUIET=0
hash -r 2>/dev/null || true
dry_out="$(cmd_setup 2>"${fx}/dry.err")" || fail "dry-run should exit 0"
grep -F -q 'would: mise use -g llama.cpp@latest' <<<"${dry_out}" || fail "dry plan: ${dry_out}"
DRY_RUN=0
# Stub must receive $1/$@ literally; printf records the argv verbatim.
# shellcheck disable=SC2016
printf '%s\n' '#!/bin/sh' 'if [ "$1" = "use" ]; then printf "%s\n" "$@" > "'"${fx}"'/mise-args.txt"; fi' 'exit 0' >"${ok_bin}/mise"
chmod +x "${ok_bin}/mise"
setup_ec=0
cmd_setup >/dev/null 2>&1 || setup_ec=$?
[[ "${setup_ec}" -eq 1 ]] || fail "stub-mise setup should exit 1 (no llama after), got ${setup_ec}"
[[ "$(cat "${fx}/mise-args.txt")" == "$(printf 'use\n-g\nllama.cpp@latest')" ]] || fail "mise args: $(cat "${fx}/mise-args.txt")"
pass "setup selects llama.cpp@latest"

# execstart_quote: plain tokens pass through; whitespace/quote/backslash wrap.
[[ "$(execstart_quote '/opt/llama-server')" == '/opt/llama-server' ]] || fail "quote plain token"
[[ "$(execstart_quote '-m')" == '-m' ]] || fail "quote flag"
[[ "$(execstart_quote 'my model.gguf')" == '"my model.gguf"' ]] || fail "quote whitespace"
[[ "$(execstart_quote 'a"b')" == '"a\"b"' ]] || fail "quote double quote"
[[ "$(execstart_quote 'a\\b')" == '"a\\\\b"' ]] || fail "quote backslash"
pass "execstart_quote"

# service_execstart_tokens: ordered argv, optional -t, extras appended.
tokens_out="$(service_execstart_tokens /bin/llama-server /m.gguf alias 8192 1 '' 127.0.0.1 8080)"
[[ "${tokens_out}" == "$(printf '/bin/llama-server\n-m\n/m.gguf\n-a\nalias\n-c\n8192\n-np\n1\n--host\n127.0.0.1\n--port\n8080')" ]] || fail "tokens without threads: ${tokens_out}"
tokens_out="$(service_execstart_tokens /bin/llama-server /m.gguf alias 16384 2 4 0.0.0.0 8080 --swa-full -lv 4)"
[[ "${tokens_out}" == "$(printf '/bin/llama-server\n-m\n/m.gguf\n-a\nalias\n-c\n16384\n-np\n2\n-t\n4\n--host\n0.0.0.0\n--port\n8080\n--swa-full\n-lv\n4')" ]] || fail "tokens with threads and extras"
pass "service_execstart_tokens"

# service_unit_text: sections present, execstart embedded verbatim.
unit_out="$(service_unit_text llama-server probe '/bin/llama-server -m /m.gguf')"
grep -F -q '[Unit]' <<<"${unit_out}" || fail "unit [Unit]"
grep -F -q 'Description=llama-server serving probe (installed by llama.sh service)' <<<"${unit_out}" || fail "unit description"
grep -F -q 'ExecStart=/bin/llama-server -m /m.gguf' <<<"${unit_out}" || fail "unit execstart"
grep -F -q 'Restart=on-failure' <<<"${unit_out}" || fail "unit restart"
grep -F -q 'WantedBy=default.target' <<<"${unit_out}" || fail "unit wantedby"
pass "service_unit_text"

# require_uint: rejects empty, zero, and non-numeric values via usage_err.
require_uint_err() {
  (require_uint "$1" "$2") >/dev/null 2>&1
}
if require_uint_err '--ctx' ''; then fail "require_uint accepts empty"; fi
if require_uint_err '--ctx' '0'; then fail "require_uint accepts zero"; fi
if require_uint_err '--ctx' '8x'; then fail "require_uint accepts non-numeric"; fi
require_uint '--ctx' '16384' || fail "require_uint should accept a valid integer"
pass "require_uint"

# service parse: extras after -- land in SERVICE_EXTRA_ARGS; options stick.
HOME="${fx}/empty-home4"
parse_args service --model /tmp/m.gguf --ctx 16384 --parallel 2 --threads 4 --host 0.0.0.0 --port 8080 --name myunit --alias al -- --swa-full -lv 4
[[ "${COMMAND}" == "service" ]] || fail "service command"
[[ "${SERVICE_MODEL}" == '/tmp/m.gguf' && "${SERVICE_CTX}" == '16384' && "${SERVICE_PARALLEL}" == '2' && "${SERVICE_THREADS}" == '4' ]] || fail "service numeric options"
[[ "${SERVICE_HOST}" == '0.0.0.0' && "${SERVICE_PORT}" == '8080' && "${SERVICE_NAME}" == 'myunit' && "${SERVICE_ALIAS}" == 'al' ]] || fail "service string options"
[[ "${SERVICE_EXTRA_ARGS[*]}" == '--swa-full -lv 4' ]] || fail "service extras: ${SERVICE_EXTRA_ARGS[*]}"
parse_args service
[[ "${SERVICE_EXTRA_ARGS[*]}" == '' ]] || fail "service without extras should be empty"
pass "service arg parsing"

# mise_llama_server_bin: highest numeric install wins; non-numeric dirs and
# installs without an executable llama-server are ignored.
mise_home="${fx}/mise-home"
mise_root="${mise_home}/.local/share/mise/installs/llama-cpp"
mkdir -p "${mise_root}/100" "${mise_root}/99" "${mise_root}/abc"
printf '#!/bin/sh\nexit 0\n' >"${mise_root}/100/llama-server"
chmod +x "${mise_root}/100/llama-server"
: >"${mise_root}/99/llama-server"
HOME="${mise_home}"
[[ "$(mise_llama_server_bin)" == "${mise_root}/100/llama-server" ]] || fail "mise bin pick: $(mise_llama_server_bin)"
HOME="${fx}/empty-home5"
[[ "$(mise_llama_server_bin)" == '' ]] || fail "mise bin pick should be empty on bare home"
pass "mise_llama_server_bin"

rm -rf "${fx}"
printf 'all unit tests passed\n'
