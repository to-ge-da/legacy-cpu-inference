#!/usr/bin/env bash
# Check host readiness, install llama.cpp via mise, and download GGUF files via hf.
# Never installs system packages; never uses sudo. Does not use Ollama.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly SCRIPT_DIR
# Path is dynamic (${SCRIPT_DIR}); file lives at scripts/lib/ui.sh.
# shellcheck source=scripts/lib/ui.sh
source "${SCRIPT_DIR}/lib/ui.sh"

# Test / override hooks (paths only; no personal data):
#   LLAMA_PROC_CPUINFO    override /proc/cpuinfo path
#   LLAMA_PROC_MEMINFO    override /proc/meminfo path
#   LLAMA_DF_SOURCE       override df source device (tests)
#   LLAMA_LSBLK_ROTA      override lsblk ROTA (tests)
#   LLAMA_LSBLK_TRAN      override lsblk TRAN (tests)
#   LLAMA_SYS_ROTATIONAL  override /sys/.../rotational value (tests)
#   LLAMA_GPU_LSPCI       override lspci -nn text (tests; empty skips lspci)
#   LLAMA_GPU_SYS_DIR     override /sys/class/drm directory (tests)
#   LLAMA_NVIDIA_SMI_OUT  override nvidia-smi csv output (tests)
#   LLAMA_MIN_BUILD       minimum accepted llama.cpp build for check (numeric)

# Decimal GB = 10^9 bytes. Disk readiness threshold for check.
readonly DISK_BLOCK_BYTES=$((5 * 1000000000))
# Minimum llama.cpp build that check accepts (numeric, e.g. 11944). A setting,
# not a model fact: empty or 0 disables the comparison entirely.
readonly LLAMA_MIN_BUILD="${LLAMA_MIN_BUILD:-}"
# Official one-liners (verified): mise.run installer; llama.app from llama.cpp README.
readonly MISE_INSTALL_CMD="curl https://mise.run | sh"
readonly LLAMA_CURL_INSTALL_CMD="curl -LsSf https://llama.app/install.sh | sh"

DRY_RUN=0
# QUIET is read by scripts/lib/ui.sh helpers.
QUIET=0
export QUIET
COMMAND="check"
MODEL_REPO=""
MODEL_PATTERN="*.gguf"
MODEL_DIR=""
MODEL_DIR_SET=0
SERVICE_MODEL=""
SERVICE_NAME="llama-server"
SERVICE_ALIAS=""
SERVICE_CTX="8192"
SERVICE_PARALLEL="1"
SERVICE_THREADS=""
SERVICE_HOST="127.0.0.1"
SERVICE_PORT="8080"
SERVICE_EXTRA_ARGS=()
VERDICT="not ready"
CHECK_FAILED=0

CPU_MODEL=""
CPU_ARCH=""
CPU_FLAGS=""
NPROC_COUNT=0
NTHREAD_COUNT=0
RAM_TOTAL_BYTES=0
RAM_AVAIL_BYTES=0
DISK_TOTAL_BYTES=0
DISK_FREE_BYTES=0
DISK_TYPE=""
DISK_ROTA=""
DISK_TRAN=""
GLIBC_VERSION=""
CURL_BIN=""
LLAMA_BUILT="no"
LLAMA_BIN=""             # resolved llama.cpp binary that --version is read from
LLAMA_BUILD_ID=""        # numeric build from --version ("" when unknown)
LLAMA_SOURCE=""          # mise | curl | PATH
LLAMA_DEPLOYED_UNITS=()  # systemd user units that exec llama-server (empty when none)
LLAMA_DEPLOYED_BINS=()   # binaries the units exec (wrapper-resolved)
LLAMA_DEPLOYED_BUILDS=() # numeric llama.cpp builds from install paths ("" when unknown)
# Detected GPUs: each entry is "mark|value" for ui_row (value already formatted).
GPU_ROWS=()

usage() {
  cat <<'EOF'
Usage: llama.sh [<command>] [options]

Commands:
  check                       Read-only host readiness report (default)
  setup                       Install llama.cpp with mise (if not already present)
  model <hf-repo> [pattern]   Download GGUF files with the hf CLI
  service                     Install a systemd --user unit that serves a
                              GGUF model with llama-server

Options:
  --dir DIR       Model download directory (default: ~/models/<repo-name>)
  -n, --dry-run   Print planned actions; write nothing
  -q, --quiet     Suppress non-error stdout
  -h, --help      Show this help

Service options:
  --model PATH    GGUF model file to serve (required)
  --name NAME     Unit basename without .service (default: llama-server)
  --alias NAME    API model name (default: model file basename)
  --ctx N         Total context size (default: 8192)
  --parallel N    Parallel slots; context is divided across slots (default: 1)
  --threads N     Decode threads (default: llama.cpp decides)
  --host ADDR     Bind address (default: 127.0.0.1)
  --port N        Listen port (default: 8080)
  Args after --   Passed through to llama-server.

Examples:
  llama.sh check
  llama.sh setup
  llama.sh model org/model-GGUF
  llama.sh model org/model-GGUF '*Q8_0*'
  llama.sh model org/model-GGUF --dir ~/models/custom
  llama.sh service --model ~/models/org/model.gguf
  llama.sh service --model ~/models/m.gguf --ctx 16384 --parallel 2 \
    --host 0.0.0.0 -- --no-reasoning-preserve --swa-full
EOF
}

die() { ui_die "$@"; }
usage_err() { ui_usage_err "$@"; }
say() { ui_say "$@"; }
warn() { ui_warn "$@"; }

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
      --dir)
        [[ $# -ge 2 ]] || usage_err "--dir requires a path."
        MODEL_DIR="$2"
        MODEL_DIR_SET=1
        shift 2
        ;;
      --model)
        [[ $# -ge 2 ]] || usage_err "--model requires a path."
        SERVICE_MODEL="$2"
        shift 2
        ;;
      --name)
        [[ $# -ge 2 ]] || usage_err "--name requires a value."
        SERVICE_NAME="$2"
        shift 2
        ;;
      --alias)
        [[ $# -ge 2 ]] || usage_err "--alias requires a value."
        SERVICE_ALIAS="$2"
        shift 2
        ;;
      --ctx)
        [[ $# -ge 2 ]] || usage_err "--ctx requires a value."
        SERVICE_CTX="$2"
        shift 2
        ;;
      --parallel)
        [[ $# -ge 2 ]] || usage_err "--parallel requires a value."
        SERVICE_PARALLEL="$2"
        shift 2
        ;;
      --threads)
        [[ $# -ge 2 ]] || usage_err "--threads requires a value."
        SERVICE_THREADS="$2"
        shift 2
        ;;
      --host)
        [[ $# -ge 2 ]] || usage_err "--host requires a value."
        SERVICE_HOST="$2"
        shift 2
        ;;
      --port)
        [[ $# -ge 2 ]] || usage_err "--port requires a value."
        SERVICE_PORT="$2"
        shift 2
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

  if [[ ${#positional[@]} -eq 0 ]]; then
    COMMAND="check"
    return 0
  fi

  COMMAND="${positional[0]}"
  case "${COMMAND}" in
    check | setup)
      [[ ${#positional[@]} -eq 1 ]] || usage_err "${COMMAND} takes no positional arguments."
      ;;
    service)
      SERVICE_EXTRA_ARGS=("${positional[@]:1}")
      ;;
    model)
      [[ ${#positional[@]} -ge 2 ]] || usage_err "model requires <hf-repo>."
      [[ ${#positional[@]} -le 3 ]] || usage_err "model takes <hf-repo> and optional [pattern] only."
      MODEL_REPO="${positional[1]}"
      if [[ ${#positional[@]} -eq 3 ]]; then
        MODEL_PATTERN="${positional[2]}"
      fi
      ;;
    help)
      usage_err "unknown command 'help'."
      ;;
    *)
      usage_err "unknown command '${COMMAND}'."
      ;;
  esac
}

# --- pure helpers (unit-tested via source) ---

cpu_has_flag() {
  local flags="$1"
  local want="$2"
  local f
  for f in ${flags}; do
    if [[ "${f}" == "${want}" ]]; then
      return 0
    fi
  done
  return 1
}

parse_version_major_minor() {
  local text="$1"
  local ver
  ver="$(printf '%s' "${text}" | grep -Eo '[0-9]+\.[0-9]+([.][0-9]+)?' | head -n1 || true)"
  if [[ -z "${ver}" ]]; then
    printf '0 0\n'
    return 0
  fi
  printf '%s %s\n' "${ver%%.*}" "$(printf '%s' "${ver#*.}" | cut -d. -f1)"
}

version_ge() {
  local major="$1" minor="$2" want_major="$3" want_minor="$4"
  if [[ "${major}" -gt "${want_major}" ]]; then
    return 0
  fi
  if [[ "${major}" -eq "${want_major}" && "${minor}" -ge "${want_minor}" ]]; then
    return 0
  fi
  return 1
}

# Extract numeric build id from tags like b11574 or --version text (never hash fragments).
parse_llama_build_id() {
  local text="$1"
  local id
  # Prefer "build NNNN"; then "version: NNNN (" (not semver 0.6.0); then bNNNN tags.
  id="$(printf '%s' "${text}" | grep -Eo 'build[[:space:]]+[0-9]+' | head -n1 | grep -Eo '[0-9]+' || true)"
  if [[ -z "${id}" ]]; then
    id="$(printf '%s' "${text}" | grep -Eo 'version:[[:space:]]*[0-9]+[[:space:]]*\(' | head -n1 | grep -Eo '[0-9]+' || true)"
  fi
  if [[ -z "${id}" ]]; then
    id="$(printf '%s' "${text}" | grep -Eo '(^|[^[:alnum:]])b[0-9]+' | head -n1 | grep -Eo '[0-9]+' || true)"
  fi
  printf '%s\n' "${id:-}"
}

# True when build id is below the configured minimum. Empty minimum, "0", or an
# unknown build id means "no floor": nothing to compare, so not below it.
build_below_minimum() {
  local build="${1:-}"
  local minimum="${2:-}"
  [[ "${minimum}" =~ ^[0-9]+$ ]] || return 1
  [[ "${minimum}" -gt 0 ]] || return 1
  [[ "${build}" =~ ^[0-9]+$ ]] || return 1
  [[ "${build}" -lt "${minimum}" ]]
}

# Replace $HOME prefix with ~ for display (generic; no other shortening).
home_display_path() {
  local path="$1"
  local home="${HOME:-}"
  if [[ -n "${home}" && "${path}" == "${home}" ]]; then
    # Literal tilde for display; not expanded.
    # shellcheck disable=SC2088
    printf '~\n'
    return 0
  fi
  if [[ -n "${home}" && "${path}" == "${home}/"* ]]; then
    # shellcheck disable=SC2088
    printf '~/%s\n' "${path#"${home}/"}"
    return 0
  fi
  printf '%s\n' "${path}"
}

# True when path sits under a mise installs directory.
path_is_mise_install() {
  local path="$1"
  local real
  real="$(realpath -m "${path}" 2>/dev/null || printf '%s' "${path}")"
  case "${real}" in
    */mise/installs/*)
      return 0
      ;;
  esac
  return 1
}

# True when the file starts with a shebang (a script, not a compiled binary).
is_script_file() {
  local file="$1" magic
  magic="$(head -c 2 "${file}" 2>/dev/null || true)"
  [[ "${magic}" == "#!" ]]
}

# Candidate binary paths from one ExecStart= line: the first token, then any
# later token ending in /llama-server (covers `sh -c "exec .../llama-server"`).
# %h expands to HOME; systemd exec modifiers (+, -, !) are stripped. Quoted
# argv is not parsed, so `/usr/bin/env wrapper` indirection is not followed.
execstart_bin_candidates() {
  local line="$1"
  local -a argv=()
  line="${line#ExecStart=}"
  line="${line//%h/${HOME:-}}"
  read -r -a argv <<<"${line}" || true
  [[ "${#argv[@]}" -gt 0 ]] || return 0
  local bin="${argv[0]}" tok
  while [[ "${bin}" == [+!-]?* ]]; do
    bin="${bin#[+!-]}"
  done
  printf '%s\n' "${bin}"
  for tok in "${argv[@]:1}"; do
    case "${tok}" in
      */llama-server) printf '%s\n' "${tok}" ;;
    esac
  done
  return 0
}

# First path ending in /llama-server in wrapper script text. $HOME, ${HOME}
# and a leading ~ expand to the current HOME; other variable references are
# left alone and fail the caller's existence check.
llama_bin_from_wrapper_text() {
  local text="$1" home="${HOME:-}" hit
  # The match must end at a name boundary: a following [A-Za-z0-9._-] means
  # the token is a different name (llama-server-new, llama-server-wrapper.sh)
  # and must not truncate to llama-server.
  hit="$(printf '%s\n' "${text}" | grep -Eom1 "[^[:space:]\"'&;()|=]*llama-server([^[:alnum:]_.-]|$)" || true)"
  [[ -n "${hit}" ]] || return 0
  # The boundary character is part of the match when present; drop it.
  case "${hit}" in
    *[^[:alnum:]_.-]) hit="${hit%?}" ;;
  esac
  hit="${hit#*=}"
  hit="${hit#\"}"
  hit="${hit#\'}"
  hit="${hit//\$HOME/${home}}"
  hit="${hit//\$\{HOME\}/${home}}"
  if [[ -n "${home}" && "${hit}" == "~"* ]]; then
    hit="${home}${hit#~}"
  fi
  printf '%s\n' "${hit}"
}

# Numeric llama.cpp build id when bin sits in .../mise/installs/llama-cpp/<id>/.
# Symlinked names (latest, global) resolve through realpath; anything that is
# not a mise llama-cpp install path or has no numeric build id -> empty.
llama_build_from_bin() {
  local bin="$1" real base
  real="$(realpath "${bin}" 2>/dev/null || printf '%s' "${bin}")"
  case "${real}" in
    */mise/installs/llama-cpp/*/llama-server)
      base="$(basename "$(dirname "${real}")")"
      case "${base}" in
        '' | *[!0-9]*) ;;
        *) printf '%s\n' "${base}" ;;
      esac
      ;;
  esac
  return 0
}

# Detect every systemd --user unit that execs a llama-server binary, directly
# or through one wrapper-script level. Appends one entry per matching unit to
# the parallel arrays LLAMA_DEPLOYED_UNITS / LLAMA_DEPLOYED_BINS /
# LLAMA_DEPLOYED_BUILDS, in list-unit-files order; all stay empty when no
# user unit execs one. Read-only: list-unit-files + cat.
detect_deployed_llama() {
  LLAMA_DEPLOYED_UNITS=()
  LLAMA_DEPLOYED_BINS=()
  LLAMA_DEPLOYED_BUILDS=()
  command -v systemctl >/dev/null 2>&1 || return 0
  local unit cat_text exec_line cand wtext wbin
  while IFS= read -r unit; do
    [[ -n "${unit}" ]] || continue
    unit="${unit%%[[:space:]]*}"
    cat_text="$(systemctl --user cat "${unit}" 2>/dev/null || true)"
    [[ -n "${cat_text}" ]] || continue
    # Later ExecStart= lines (drop-ins) override earlier ones; use the last.
    exec_line="$(printf '%s\n' "${cat_text}" | grep -E '^ExecStart=' | tail -n1 || true)"
    [[ -n "${exec_line}" ]] || continue
    while IFS= read -r cand; do
      [[ -n "${cand}" && -e "${cand}" ]] || continue
      if is_script_file "${cand}"; then
        wtext="$(<"${cand}")"
        wbin="$(llama_bin_from_wrapper_text "${wtext}")"
        [[ -n "${wbin}" && -e "${wbin}" ]] || continue
        cand="${wbin}"
      fi
      # One name contract for direct execs and wrapper targets alike: the
      # unit must exec a binary literally named llama-server.
      [[ "$(basename "${cand}")" == "llama-server" ]] || continue
      LLAMA_DEPLOYED_UNITS+=("${unit}")
      LLAMA_DEPLOYED_BINS+=("${cand}")
      LLAMA_DEPLOYED_BUILDS+=("$(llama_build_from_bin "${cand}" || true)")
      break
    done < <(execstart_bin_candidates "${exec_line}")
  done < <(systemctl --user list-unit-files --type=service --no-legend 2>/dev/null || true)
  return 0
}

yes_no_from_flag() {
  if cpu_has_flag "${CPU_FLAGS}" "$1"; then
    printf 'yes'
  else
    printf 'no'
  fi
}

# Hugging Face repo basename (part after the last slash).
hf_repo_basename() {
  local repo="$1"
  printf '%s\n' "${repo##*/}"
}

# Ensure an include pattern only matches .gguf files.
ensure_gguf_include() {
  local pattern="$1"
  case "${pattern}" in
    *.gguf | *.GGUF)
      printf '%s\n' "${pattern}"
      ;;
    *)
      printf '%s.gguf\n' "${pattern}"
      ;;
  esac
}

# Human-readable size using decimal units (B / KB / MB / GB).
format_byte_size() {
  local bytes="${1:-0}"
  if [[ "${bytes}" -lt 1000 ]]; then
    printf '%s B\n' "${bytes}"
  elif [[ "${bytes}" -lt 1000000 ]]; then
    printf '%s KB\n' "$(((bytes + 500) / 1000))"
  elif [[ "${bytes}" -lt 1000000000 ]]; then
    printf '%s MB\n' "$(((bytes + 500000) / 1000000))"
  else
    printf '%s GB\n' "$(((bytes + 500000000) / 1000000000))"
  fi
}

# Convert bytes to decimal GB (1 GB = 10^9 bytes), rounded to nearest integer.
bytes_to_decimal_gb() {
  local bytes="${1:-0}"
  if [[ "${bytes}" -le 0 ]]; then
    printf '0\n'
    return 0
  fi
  printf '%s\n' "$(((bytes + 500000000) / 1000000000))"
}

# Classify disk from lsblk ROTA + TRAN (fallback uses rotational only).
# Prints: NVMe | SATA SSD | HDD | SSD | unknown
classify_disk_type() {
  local rota="${1:-}"
  local tran="${2:-}"
  tran="$(printf '%s' "${tran}" | tr '[:upper:]' '[:lower:]')"
  case "${tran}" in
    nvme)
      printf 'NVMe\n'
      return 0
      ;;
  esac
  case "${rota}" in
    1)
      printf 'HDD\n'
      return 0
      ;;
    0)
      case "${tran}" in
        sata | ata | scsi | sas)
          printf 'SATA SSD\n'
          ;;
        *)
          printf 'SSD\n'
          ;;
      esac
      return 0
      ;;
  esac
  printf 'unknown\n'
}

# Mark for a tool row: present -> ok; missing -> no (never ok when missing).
tool_mark() {
  local value="$1"
  if [[ -z "${value}" || "${value}" == "missing" ]]; then
    printf 'no\n'
  else
    printf 'ok\n'
  fi
}

# Normalize a PCI vendor id to 4 lowercase hex digits (strip 0x).
normalize_pci_id() {
  local raw="${1:-}"
  raw="$(printf '%s' "${raw}" | tr '[:upper:]' '[:lower:]' | tr -d '[:space:]')"
  raw="${raw#0x}"
  printf '%s\n' "${raw}"
}

# Vendor label from PCI id: 10de NVIDIA, 1002 AMD, 8086 Intel, else unknown.
gpu_vendor_label() {
  local vid
  vid="$(normalize_pci_id "$1")"
  case "${vid}" in
    10de) printf 'NVIDIA\n' ;;
    1002) printf 'AMD\n' ;;
    8086) printf 'Intel\n' ;;
    *) printf 'unknown\n' ;;
  esac
}

# Suggested llama.cpp backend: NVIDIA cuda, AMD rocm, Intel/unknown vulkan.
gpu_backend_for_vendor() {
  local vid
  vid="$(normalize_pci_id "$1")"
  case "${vid}" in
    10de) printf 'cuda\n' ;;
    1002) printf 'rocm\n' ;;
    *) printf 'vulkan\n' ;;
  esac
}

# Integrated: Intel iGPU, or AMD boot VGA whose name looks like an APU.
# boot_vga is 0/1/empty; name is a free-form controller description.
gpu_is_integrated() {
  local vid boot_vga name
  vid="$(normalize_pci_id "$1")"
  boot_vga="${2:-}"
  name="${3:-}"
  case "${vid}" in
    8086)
      return 0
      ;;
    1002)
      if [[ "${boot_vga}" == "1" ]]; then
        case "${name}" in
          *[Aa][Pp][Uu]* | *[Gg]raphics*)
            return 0
            ;;
        esac
      fi
      ;;
  esac
  return 1
}

# Format one GPU value: "Name (12 GB, cuda)", "Name (integrated, vulkan)", or "Name (cuda)".
format_gpu_value() {
  local name="$1"
  local integrated="$2" # 1 or 0
  local backend="$3"
  local vram_gb="${4:-}"
  local detail
  if [[ "${integrated}" == "1" ]]; then
    detail="integrated, ${backend}"
  elif [[ -n "${vram_gb}" ]]; then
    detail="${vram_gb} GB, ${backend}"
  else
    detail="${backend}"
  fi
  printf '%s (%s)\n' "${name}" "${detail}"
}

# MiB integer -> whole GB for display (12288 MiB -> 12). Empty input -> empty.
vram_mib_to_gb() {
  local mib="${1:-}"
  if [[ -z "${mib}" || ! "${mib}" =~ ^[0-9]+$ ]]; then
    printf '\n'
    return 0
  fi
  printf '%s\n' "$((mib / 1024))"
}

# Parse one nvidia-smi csv line "name, 12288 MiB" or "name, 12288".
# Prints: name<TAB>vram_gb (vram_gb empty when unknown).
parse_nvidia_smi_line() {
  local line="$1"
  local name mem raw_mib gb
  line="$(printf '%s' "${line}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  [[ -n "${line}" ]] || {
    printf '\n'
    return 0
  }
  name="$(printf '%s' "${line}" | awk -F',' '{print $1}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  mem="$(printf '%s' "${line}" | awk -F',' '{$1=""; sub(/^,/,""); print}' | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
  raw_mib="$(printf '%s' "${mem}" | grep -Eo '[0-9]+' | head -n1 || true)"
  gb="$(vram_mib_to_gb "${raw_mib}")"
  printf '%s\t%s\n' "${name}" "${gb}"
}

# Parse lspci -nn text. Prints one line per VGA/3D/Display controller:
# vendor_id<TAB>name
parse_lspci_gpus() {
  local text="$1"
  local line class_ok name vid
  while IFS= read -r line; do
    [[ -n "${line}" ]] || continue
    class_ok=0
    case "${line}" in
      *"VGA compatible controller"* | *"3D controller"* | *"Display controller"*)
        class_ok=1
        ;;
    esac
    [[ "${class_ok}" -eq 1 ]] || continue
    vid="$(printf '%s' "${line}" | grep -Eo '\[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\]' | tail -n1 | tr -d '[]' | cut -d: -f1 || true)"
    [[ -n "${vid}" ]] || continue
    # Description after the class code "[0xxx]: " and before the final "[vvvv:dddd]".
    name="$(printf '%s' "${line}" | sed -E 's/.*\[[0-9a-fA-F]{4}\]:[[:space:]]+//;s/[[:space:]]+\[[0-9a-fA-F]{4}:[0-9a-fA-F]{4}\].*$//')"
    name="$(printf '%s' "${name}" | sed 's/^[[:space:]]*//;s/[[:space:]]*$//')"
    if [[ -z "${name}" ]]; then
      name="$(gpu_vendor_label "${vid}") GPU"
    fi
    printf '%s\t%s\n' "$(normalize_pci_id "${vid}")" "${name}"
  done <<<"${text}"
}

# Read vendor/device/boot_vga from a drm card device dir. Prints vendor\tdevice\tboot_vga.
read_drm_card_ids() {
  local dev_dir="$1"
  local vendor device boot_vga
  vendor=""
  device=""
  boot_vga=""
  if [[ -r "${dev_dir}/vendor" ]]; then
    vendor="$(tr -d '[:space:]' <"${dev_dir}/vendor")"
  fi
  if [[ -r "${dev_dir}/device" ]]; then
    device="$(tr -d '[:space:]' <"${dev_dir}/device")"
  fi
  if [[ -r "${dev_dir}/boot_vga" ]]; then
    boot_vga="$(tr -d '[:space:]' <"${dev_dir}/boot_vga")"
  fi
  printf '%s\t%s\t%s\n' "$(normalize_pci_id "${vendor}")" "$(normalize_pci_id "${device}")" "${boot_vga}"
}

# Enumerate drm sysfs GPUs under dir. Prints vendor_id<TAB>name<TAB>boot_vga per card.
enumerate_drm_gpus() {
  local dir="$1"
  local card_path card_base ids_line vid device boot_vga label name
  [[ -d "${dir}" ]] || return 0
  for card_path in "${dir}"/card[0-9]*; do
    [[ -e "${card_path}" ]] || continue
    card_base="$(basename "${card_path}")"
    # Only top-level cardN (skip card0-1 style connectors).
    [[ "${card_base}" =~ ^card[0-9]+$ ]] || continue
    [[ -d "${card_path}/device" ]] || continue
    ids_line="$(read_drm_card_ids "${card_path}/device")"
    IFS=$'\t' read -r vid device boot_vga <<<"${ids_line}"
    [[ -n "${vid}" ]] || continue
    label="$(gpu_vendor_label "${vid}")"
    if [[ "${label}" == "unknown" ]]; then
      name="GPU"
    else
      name="${label} GPU"
    fi
    printf '%s\t%s\t%s\n' "${vid}" "${name}" "${boot_vga}"
  done
}

# Walk lsblk PKNAME until a disk (or empty). Prints kernel name without /dev/.
block_disk_name() {
  local src="$1"
  local cur pk typ
  if [[ -n "${LLAMA_DF_SOURCE:-}" ]]; then
    src="${LLAMA_DF_SOURCE}"
  fi
  [[ -n "${src}" ]] || {
    printf '\n'
    return 0
  }
  cur="${src#/dev/}"
  while [[ -n "${cur}" ]]; do
    typ="$(lsblk -ndo TYPE "/dev/${cur}" 2>/dev/null || true)"
    if [[ "${typ}" == "disk" ]]; then
      printf '%s\n' "${cur}"
      return 0
    fi
    pk="$(lsblk -ndo PKNAME "/dev/${cur}" 2>/dev/null || true)"
    [[ -n "${pk}" && "${pk}" != "${cur}" ]] || break
    cur="${pk}"
  done
  printf '%s\n' "${cur}"
}

read_lsblk_rota_tran() {
  local disk="$1"
  DISK_ROTA=""
  DISK_TRAN=""
  if [[ -n "${LLAMA_LSBLK_ROTA:-}" ]]; then
    DISK_ROTA="${LLAMA_LSBLK_ROTA}"
  fi
  if [[ -n "${LLAMA_LSBLK_TRAN:-}" ]]; then
    DISK_TRAN="${LLAMA_LSBLK_TRAN}"
  fi
  if [[ -n "${DISK_ROTA}" || -n "${DISK_TRAN}" ]]; then
    return 0
  fi
  if [[ -n "${disk}" ]]; then
    DISK_ROTA="$(lsblk -ndo ROTA "/dev/${disk}" 2>/dev/null | tr -d '[:space:]' || true)"
    DISK_TRAN="$(lsblk -ndo TRAN "/dev/${disk}" 2>/dev/null | tr -d '[:space:]' || true)"
  fi
}

read_sys_rotational() {
  local disk="$1"
  if [[ -n "${LLAMA_SYS_ROTATIONAL:-}" ]]; then
    printf '%s\n' "${LLAMA_SYS_ROTATIONAL}"
    return 0
  fi
  if [[ -n "${disk}" && -r "/sys/block/${disk}/queue/rotational" ]]; then
    tr -d '[:space:]' <"/sys/block/${disk}/queue/rotational"
    return 0
  fi
  printf '\n'
}

# --- host probes ---

read_cpuinfo() {
  local path="${LLAMA_PROC_CPUINFO:-/proc/cpuinfo}"
  if [[ -r "${path}" ]]; then
    cat "${path}"
  fi
}

read_meminfo() {
  local path="${LLAMA_PROC_MEMINFO:-/proc/meminfo}"
  if [[ -r "${path}" ]]; then
    cat "${path}"
  fi
}

# Parse CPU model from cpuinfo text (model name / Hardware). Empty if absent.
parse_cpu_model_from_cpuinfo() {
  local info="$1"
  local model
  model="$(printf '%s\n' "${info}" | awk -F': ' '/^model name/ {print $2; exit}')"
  if [[ -z "${model}" ]]; then
    model="$(printf '%s\n' "${info}" | awk -F': ' '/^Hardware/ {print $2; exit}')"
  fi
  printf '%s\n' "${model}"
}

# Parse Model name from lscpu text. Empty if absent.
parse_cpu_model_from_lscpu() {
  local text="$1"
  printf '%s\n' "${text}" | awk -F': *' '/^Model name:/ {print $2; exit}'
}

# Display: "Model (arch)" when model is set; otherwise just arch.
format_cpu_display() {
  local model="$1"
  local arch="$2"
  if [[ -n "${model}" ]]; then
    printf '%s (%s)\n' "${model}" "${arch}"
  else
    printf '%s\n' "${arch}"
  fi
}

detect_cpu() {
  local info flags arch model lscpu_out
  info="$(read_cpuinfo)"
  model="$(parse_cpu_model_from_cpuinfo "${info}")"
  if [[ -z "${model}" ]] && command -v lscpu >/dev/null 2>&1; then
    lscpu_out="$(lscpu 2>/dev/null || true)"
    model="$(parse_cpu_model_from_lscpu "${lscpu_out}")"
  fi
  flags="$(printf '%s\n' "${info}" | awk -F': ' '/^flags/ {print $2; exit}')"
  if [[ -z "${flags}" ]]; then
    flags="$(printf '%s\n' "${info}" | awk -F': ' '/^Features/ {print $2; exit}')"
  fi
  arch="$(uname -m 2>/dev/null || printf 'unknown')"
  CPU_MODEL="${model}"
  CPU_ARCH="${arch}"
  CPU_FLAGS="${flags}"
  NPROC_COUNT="$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || printf '1')"
  NTHREAD_COUNT="$(getconf _NPROCESSORS_CONF 2>/dev/null || printf '%s' "${NPROC_COUNT}")"
}

detect_ram() {
  local info total_kib avail_kib
  info="$(read_meminfo)"
  # /proc/meminfo values are KiB (1024-byte units).
  total_kib="$(printf '%s\n' "${info}" | awk '/^MemTotal:/ {print $2; exit}')"
  avail_kib="$(printf '%s\n' "${info}" | awk '/^MemAvailable:/ {print $2; exit}')"
  RAM_TOTAL_BYTES=$((${total_kib:-0} * 1024))
  RAM_AVAIL_BYTES=$((${avail_kib:-0} * 1024))
}

detect_disk() {
  local path="$1"
  local parent src disk rota tran sysrota total_blocks free_blocks
  parent="${path}"
  while [[ ! -d "${parent}" && "${parent}" != "/" ]]; do
    parent="$(dirname "${parent}")"
  done
  [[ -d "${parent}" ]] || parent="/"

  # GNU df -B1: 1-byte blocks; columns: filesystem, 1B-blocks, used, available, ...
  total_blocks="$(df -PB1 "${parent}" 2>/dev/null | awk 'NR==2 {print $2}')"
  free_blocks="$(df -PB1 "${parent}" 2>/dev/null | awk 'NR==2 {print $4}')"
  DISK_TOTAL_BYTES="${total_blocks:-0}"
  DISK_FREE_BYTES="${free_blocks:-0}"

  src="$(df -P "${parent}" 2>/dev/null | awk 'NR==2 {print $1}')"
  DISK_TYPE="unknown"
  disk="$(block_disk_name "${src}")"
  read_lsblk_rota_tran "${disk}"
  rota="${DISK_ROTA}"
  tran="${DISK_TRAN}"
  # Prefer lsblk; fall back to /sys/block/*/queue/rotational when ROTA empty.
  if [[ -z "${rota}" ]]; then
    sysrota="$(read_sys_rotational "${disk}")"
    rota="${sysrota}"
  fi
  # Name-based NVMe hint when TRAN missing.
  if [[ -z "${tran}" && "${disk}" == nvme* ]]; then
    tran="nvme"
  fi
  DISK_TYPE="$(classify_disk_type "${rota}" "${tran}")"
}

detect_os() {
  GLIBC_VERSION="$(ldd --version 2>&1 | head -n1 | grep -Eo '[0-9]+\.[0-9]+' | head -n1 || true)"
  GLIBC_VERSION="${GLIBC_VERSION:-unknown}"
}

detect_tools() {
  CURL_BIN=""
  if command -v curl >/dev/null 2>&1; then
    CURL_BIN="$(command -v curl)"
  fi
}

# True when path looks like the unified curl-installer binary named `llama`.
is_curl_llama_bin() {
  local path="$1"
  local base
  base="$(basename "${path}")"
  [[ "${base}" == "llama" ]]
}

# Resolve llama.cpp: mise llama-server, PATH llama-server, then unified `llama`
# from the official curl installer (~/.local/bin/llama / ~/.llama-app/llama).
detect_llama_built() {
  local candidate=""
  LLAMA_BUILT="no"
  LLAMA_SOURCE=""

  if command -v mise >/dev/null 2>&1; then
    candidate="$(mise which llama-server 2>/dev/null || true)"
  fi
  if [[ -z "${candidate}" ]]; then
    candidate="$(command -v llama-server 2>/dev/null || true)"
  fi
  if [[ -z "${candidate}" ]]; then
    candidate="$(command -v llama 2>/dev/null || true)"
  fi
  # Official curl installer layout when ~/.local/bin is not yet on PATH.
  if [[ -z "${candidate}" && -n "${HOME:-}" && -x "${HOME}/.local/bin/llama" ]]; then
    candidate="${HOME}/.local/bin/llama"
  fi
  if [[ -z "${candidate}" && -n "${HOME:-}" && -x "${HOME}/.llama-app/llama" ]]; then
    candidate="${HOME}/.llama-app/llama"
  fi

  if [[ -n "${candidate}" && -x "${candidate}" ]]; then
    LLAMA_BUILT="yes"
    LLAMA_BIN="${candidate}"
    if path_is_mise_install "${candidate}"; then
      LLAMA_SOURCE="mise"
    elif is_curl_llama_bin "${candidate}"; then
      LLAMA_SOURCE="curl"
    else
      LLAMA_SOURCE="PATH"
    fi
  fi
}

# Numeric build id of the resolved llama.cpp binary, from its `--version` text.
# Empty when unbuilt, when the command fails, or when the text carries no build
# id (an old build that prints only a commit hash stays unknown, not wrong).
detect_llama_version() {
  LLAMA_BUILD_ID=""
  [[ "${LLAMA_BUILT}" == "yes" && -n "${LLAMA_BIN}" ]] || return 0
  local text
  text="$("${LLAMA_BIN}" --version 2>&1 || true)"
  [[ -n "${text}" ]] || return 0
  LLAMA_BUILD_ID="$(parse_llama_build_id "${text}")"
  return 0
}

# Verdict line aligned to ui_row label/value columns (matches check/setup rows).
print_verdict() {
  if [[ "${QUIET}" -eq 1 ]]; then
    return 0
  fi
  ui_note_row "verdict:" "${VERDICT}"
}

# Collect GPU rows without affecting CHECK_FAILED / VERDICT.
# Prefers lspci -nn when available; else /sys/class/drm/card*/device.
# Optionally enriches NVIDIA entries with nvidia-smi name/VRAM when that tool exists.
detect_gpus() {
  local lspci_text=""
  local vid name boot_vga backend integrated mark value
  local smi_out="" smi_line smi_name smi_gb matched
  local -a vids=() names=() boots=() vrams=()
  local i n nvidia_idx
  local use_sysfs=0

  GPU_ROWS=()

  if [[ -n "${LLAMA_GPU_LSPCI+x}" ]]; then
    # Override set: use only this text (no sysfs), even when empty.
    while IFS=$'\t' read -r vid name; do
      [[ -n "${vid}" ]] || continue
      vids+=("${vid}")
      names+=("${name}")
      boots+=("")
      vrams+=("")
    done < <(parse_lspci_gpus "${LLAMA_GPU_LSPCI}")
  elif [[ -n "${LLAMA_GPU_SYS_DIR+x}" ]]; then
    # Override set: use only this drm dir (skip host lspci).
    while IFS=$'\t' read -r vid name boot_vga; do
      [[ -n "${vid}" ]] || continue
      vids+=("${vid}")
      names+=("${name}")
      boots+=("${boot_vga}")
      vrams+=("")
    done < <(enumerate_drm_gpus "${LLAMA_GPU_SYS_DIR}")
  elif command -v lspci >/dev/null 2>&1; then
    lspci_text="$(lspci -nn 2>/dev/null || true)"
    while IFS=$'\t' read -r vid name; do
      [[ -n "${vid}" ]] || continue
      vids+=("${vid}")
      names+=("${name}")
      boots+=("")
      vrams+=("")
    done < <(parse_lspci_gpus "${lspci_text}")
    if [[ "${#vids[@]}" -eq 0 ]]; then
      use_sysfs=1
    fi
  else
    use_sysfs=1
  fi

  if [[ "${use_sysfs}" -eq 1 ]]; then
    while IFS=$'\t' read -r vid name boot_vga; do
      [[ -n "${vid}" ]] || continue
      vids+=("${vid}")
      names+=("${name}")
      boots+=("${boot_vga}")
      vrams+=("")
    done < <(enumerate_drm_gpus "${LLAMA_GPU_SYS_DIR:-/sys/class/drm}")
  fi

  # Optional nvidia-smi enrichment (name + VRAM only when the tool already exists).
  if [[ -n "${LLAMA_NVIDIA_SMI_OUT+x}" ]]; then
    smi_out="${LLAMA_NVIDIA_SMI_OUT}"
  elif command -v nvidia-smi >/dev/null 2>&1; then
    smi_out="$(nvidia-smi --query-gpu=name,memory.total --format=csv,noheader 2>/dev/null || true)"
  fi
  if [[ -n "${smi_out}" ]]; then
    nvidia_idx=0
    while IFS= read -r smi_line; do
      [[ -n "${smi_line}" ]] || continue
      IFS=$'\t' read -r smi_name smi_gb <<<"$(parse_nvidia_smi_line "${smi_line}")"
      [[ -n "${smi_name}" ]] || continue
      matched=0
      n="${#vids[@]}"
      for ((i = nvidia_idx; i < n; i++)); do
        if [[ "${vids[i]}" == "10de" ]]; then
          names[i]="${smi_name}"
          vrams[i]="${smi_gb}"
          nvidia_idx=$((i + 1))
          matched=1
          break
        fi
      done
      if [[ "${matched}" -eq 0 ]]; then
        vids+=("10de")
        names+=("${smi_name}")
        boots+=("")
        vrams+=("${smi_gb}")
        nvidia_idx="${#vids[@]}"
      fi
    done <<<"${smi_out}"
  fi

  n="${#vids[@]}"
  if [[ "${n}" -eq 0 ]]; then
    GPU_ROWS+=("info|none (CPU only)")
    return 0
  fi

  for ((i = 0; i < n; i++)); do
    vid="${vids[i]}"
    name="${names[i]}"
    boot_vga="${boots[i]}"
    backend="$(gpu_backend_for_vendor "${vid}")"
    integrated=0
    if gpu_is_integrated "${vid}" "${boot_vga}" "${name}"; then
      integrated=1
    fi
    if [[ "${integrated}" -eq 1 ]]; then
      mark="info"
    else
      mark="ok"
    fi
    value="$(format_gpu_value "${name}" "${integrated}" "${backend}" "${vrams[i]}")"
    GPU_ROWS+=("${mark}|${value}")
  done
}

print_gpu_rows() {
  local entry mark value
  if [[ "${#GPU_ROWS[@]}" -eq 0 ]]; then
    ui_row info "gpu" "none (CPU only)"
    return 0
  fi
  for entry in "${GPU_ROWS[@]}"; do
    mark="${entry%%|*}"
    value="${entry#*|}"
    ui_row "${mark}" "gpu" "${value}"
  done
}

gather_host() {
  detect_cpu
  detect_gpus
  detect_ram
  detect_disk "${HOME:-/}"
  detect_os
  detect_tools
  detect_llama_built
  detect_llama_version
  detect_deployed_llama
}

# required: 1 => missing is [no]; 0 => missing is [!!]; "info" => missing is [i] (optional).
flag_row() {
  local label="$1" flag="$2" required="${3:-0}"
  local yn mark
  yn="$(yes_no_from_flag "${flag}")"
  if [[ "${yn}" == "yes" ]]; then
    mark="ok"
  elif [[ "${required}" == "info" ]]; then
    mark="info"
    yn="no (optional)"
  elif [[ "${required}" -eq 1 ]]; then
    mark="no"
  else
    mark="!!"
  fi
  ui_row "${mark}" "${label}" "${yn}"
}

# --- commands ---

cmd_check() {
  local mark disk_at

  CHECK_FAILED=0
  gather_host

  UI_TITLE="llama.cpp host check"
  ui_banner "${UI_TITLE}"

  ui_row ok "cpu" "$(format_cpu_display "${CPU_MODEL}" "${CPU_ARCH}")"
  flag_row "avx" avx 0
  flag_row "avx2" avx2 0
  flag_row "avx512f" avx512f info
  flag_row "f16c" f16c 0
  flag_row "fma" fma 0
  flag_row "sse4.2" sse4_2 0
  print_gpu_rows
  ui_row ok "cores" "${NPROC_COUNT} online / ${NTHREAD_COUNT} configured"

  ui_row ok "ram" "$(bytes_to_decimal_gb "${RAM_TOTAL_BYTES}") GB total / $(bytes_to_decimal_gb "${RAM_AVAIL_BYTES}") GB available"

  disk_at="$(home_display_path "${HOME:-/}")"
  if [[ "${DISK_FREE_BYTES}" -lt "${DISK_BLOCK_BYTES}" ]]; then
    mark="no"
    CHECK_FAILED=1
    ui_row "${mark}" "disk" "free $(bytes_to_decimal_gb "${DISK_FREE_BYTES}") GB (<5 GB) -> free disk space under ${disk_at}"
  else
    mark="ok"
    ui_row "${mark}" "disk" "$(bytes_to_decimal_gb "${DISK_TOTAL_BYTES}") GB total / $(bytes_to_decimal_gb "${DISK_FREE_BYTES}") GB free (${DISK_TYPE}) at ${disk_at}"
  fi

  ui_row ok "os" "linux"
  ui_row ok "glibc" "${GLIBC_VERSION}"

  if [[ -n "${CURL_BIN}" ]]; then
    ui_row ok "curl" "ok"
  else
    CHECK_FAILED=1
    ui_row no "curl" "not found -> install curl via your package manager"
  fi

  if [[ "${LLAMA_BUILT}" == "yes" ]]; then
    if build_below_minimum "${LLAMA_BUILD_ID}" "${LLAMA_MIN_BUILD}"; then
      CHECK_FAILED=1
      ui_row no "llama" "${LLAMA_SOURCE} (build ${LLAMA_BUILD_ID}) < minimum ${LLAMA_MIN_BUILD} -> upgrade to build ${LLAMA_MIN_BUILD} or newer"
    elif [[ -n "${LLAMA_BUILD_ID}" ]]; then
      ui_row ok "llama" "${LLAMA_SOURCE} (build ${LLAMA_BUILD_ID})"
    else
      ui_row ok "llama" "${LLAMA_SOURCE} (build unknown)"
    fi
  else
    CHECK_FAILED=1
    ui_row no "llama" "not found -> ./scripts/llama.sh setup"
  fi

  local svc_idx svc_unit svc_bin svc_build
  if [[ "${#LLAMA_DEPLOYED_UNITS[@]}" -eq 0 ]]; then
    ui_row info "service" "none (no user unit execs llama-server)"
  else
    for ((svc_idx = 0; svc_idx < ${#LLAMA_DEPLOYED_UNITS[@]}; svc_idx++)); do
      svc_unit="${LLAMA_DEPLOYED_UNITS[svc_idx]}"
      svc_bin="${LLAMA_DEPLOYED_BINS[svc_idx]}"
      svc_build="${LLAMA_DEPLOYED_BUILDS[svc_idx]}"
      if build_below_minimum "${svc_build}" "${LLAMA_MIN_BUILD}"; then
        CHECK_FAILED=1
        ui_row no "service" "${svc_unit} -> llama-cpp build ${svc_build} < minimum ${LLAMA_MIN_BUILD} -> upgrade to build ${LLAMA_MIN_BUILD} or newer"
      elif [[ -n "${svc_build}" ]]; then
        ui_row ok "service" "${svc_unit} -> llama-cpp build ${svc_build}"
      else
        ui_row info "service" "${svc_unit} -> $(home_display_path "${svc_bin}") (build unknown)"
      fi
    done
  fi

  if [[ "${CHECK_FAILED}" -eq 0 ]]; then
    VERDICT="ready"
  else
    VERDICT="not ready"
  fi
  say ""
  print_verdict

  if [[ "${VERDICT}" == "not ready" ]]; then
    return 1
  fi
  return 0
}

print_setup_install_options() {
  # Aligned options block; mise first, then official curl installer.
  printf '  %-*s %s\n' "${UI_LABEL_WIDTH}" "mise" "${MISE_INSTALL_CMD}"
  printf '  %-*s %s\n' "${UI_LABEL_WIDTH}" "" "mise use -g llama.cpp@latest"
  printf '  %-*s %s\n' "${UI_LABEL_WIDTH}" "curl" "${LLAMA_CURL_INSTALL_CMD}"
}

cmd_setup() {
  local has_mise=0

  UI_TITLE="llama.cpp setup"
  ui_banner "${UI_TITLE}"

  detect_llama_built
  if [[ "${LLAMA_BUILT}" == "yes" ]]; then
    ui_row ok "llama.cpp" "already installed (${LLAMA_SOURCE})"
    ui_note_row "next:" "./scripts/llama.sh check"
    say ""
    VERDICT="nothing to do"
    print_verdict
    return 0
  fi

  if command -v mise >/dev/null 2>&1; then
    has_mise=1
  fi

  if [[ "${has_mise}" -eq 0 ]]; then
    ui_row "!!" "llama.cpp" "not installed"
    ui_row "!!" "mise" "not found"
    print_setup_install_options
    say ""
    VERDICT="not installed, install one of these and run setup again"
    print_verdict
    return 1
  fi

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    ui_row "!!" "llama.cpp" "not installed"
    say "would: mise use -g llama.cpp@latest"
    say ""
    VERDICT="dry-run only (nothing installed)"
    print_verdict
    return 0
  fi

  say "installing llama.cpp with mise..."
  if ! mise use -g llama.cpp@latest; then
    ui_row no "llama.cpp" "mise use -g llama.cpp@latest failed"
    print_setup_install_options
    say ""
    VERDICT="mise use -g llama.cpp@latest failed"
    print_verdict
    return 1
  fi
  hash -r 2>/dev/null || true
  detect_llama_built
  if [[ "${LLAMA_BUILT}" != "yes" ]]; then
    ui_row no "llama.cpp" "mise finished but llama not found"
    say ""
    VERDICT="install failed"
    print_verdict
    return 1
  fi
  ui_row ok "llama.cpp" "installed (${LLAMA_SOURCE})"
  ui_note_row "next:" "./scripts/llama.sh check"
  say ""
  VERDICT="installed"
  print_verdict
}

list_gguf_files() {
  local dir="$1"
  local f size name
  local -a files=()
  shopt -s nullglob
  files=("${dir}"/*.gguf "${dir}"/*.GGUF)
  shopt -u nullglob
  if [[ ${#files[@]} -eq 0 ]]; then
    ui_row "!!" "gguf" "none found under $(home_display_path "${dir}")"
    return 0
  fi
  for f in "${files[@]}"; do
    [[ -f "${f}" ]] || continue
    size="$(format_byte_size "$(wc -c <"${f}" | tr -d '[:space:]')")"
    name="$(basename "${f}")"
    ui_row ok "gguf" "${name} (${size})"
  done
}

cmd_model() {
  local dest include_pat repo_base

  [[ -n "${MODEL_REPO}" ]] || usage_err "model requires <hf-repo>."
  case "${MODEL_REPO}" in
    */*) ;;
    *)
      usage_err "hf-repo must look like org/name."
      ;;
  esac

  if ! command -v hf >/dev/null 2>&1; then
    die "hf CLI not found. Install with: uv tool install hf"
  fi

  include_pat="$(ensure_gguf_include "${MODEL_PATTERN}")"
  repo_base="$(hf_repo_basename "${MODEL_REPO}")"
  if [[ "${MODEL_DIR_SET}" -eq 0 ]]; then
    dest="${HOME}/models/${repo_base}"
  else
    dest="${MODEL_DIR}"
  fi

  UI_TITLE="llama.cpp model"
  ui_banner "${UI_TITLE}"
  ui_kv "repo" "${MODEL_REPO}"
  ui_kv "include" "${include_pat}"
  ui_kv "dir" "$(home_display_path "${dest}")"
  if [[ "${DRY_RUN}" -eq 1 ]]; then
    ui_kv "mode" "dry-run"
    say "would: hf download --quiet ${MODEL_REPO} --include ${include_pat} --local-dir $(home_display_path "${dest}")"
    say ""
    VERDICT="dry-run only (nothing downloaded)"
    print_verdict
    return 0
  fi

  mkdir -p "${dest}"
  say "downloading..."
  hf download --quiet "${MODEL_REPO}" --include "${include_pat}" --local-dir "${dest}"
  list_gguf_files "${dest}"
  say ""
  VERDICT="download done"
  print_verdict
}

# --- service (systemd --user unit install) ---

# Quote one token for a systemd ExecStart= line. systemd word-splits the line
# and honors double quotes, so a token with whitespace, a double quote or a
# backslash is wrapped and escaped; anything else passes through verbatim.
execstart_quote() {
  local token="$1"
  case "${token}" in
    *[[:space:]\\\"]*)
      token="${token//\\/\\\\}"
      token="${token//\"/\\\"}"
      printf '"%s"' "${token}"
      ;;
    *)
      printf '%s' "${token}"
      ;;
  esac
}

# ExecStart tokens for the service unit, one per line. Pure: every value is a
# parameter; positional extras after -- append verbatim.
service_execstart_tokens() {
  local bin="$1" model="$2" alias="$3" ctx="$4" parallel="$5"
  local threads="$6" host="$7" port="$8"
  shift 8
  local -a tokens=("${bin}" -m "${model}" -a "${alias}" -c "${ctx}" -np "${parallel}")
  if [[ -n "${threads}" ]]; then
    tokens+=(-t "${threads}")
  fi
  tokens+=(--host "${host}" --port "${port}")
  if [[ $# -gt 0 ]]; then
    tokens+=("$@")
  fi
  printf '%s\n' "${tokens[@]}"
}

# Full unit file text for one llama-server service. Pure.
service_unit_text() {
  local name="$1" alias="$2" execstart="$3"
  cat <<EOF
[Unit]
Description=llama-server serving ${alias} (installed by llama.sh service)

[Service]
ExecStart=${execstart}
Restart=on-failure
RestartSec=5

[Install]
WantedBy=default.target
EOF
}

require_uint() {
  local opt="$1" value="$2"
  case "${value}" in
    '' | 0 | *[!0-9]*) usage_err "${opt} requires a positive integer." ;;
  esac
}

# Highest-numbered mise llama-cpp install that ships llama-server, for shells
# where `mise which` is unavailable (a non-interactive SSH session without
# mise on PATH). Prints the path; empty when none exists.
mise_llama_server_bin() {
  local dir id best="" best_id=-1
  [[ -n "${HOME:-}" ]] || return 0
  for dir in "${HOME}"/.local/share/mise/installs/llama-cpp/*/; do
    [[ -d "${dir}" && -x "${dir}llama-server" ]] || continue
    id="${dir%/}"
    id="${id##*/}"
    case "${id}" in
      '' | *[!0-9]*) continue ;;
    esac
    if ((id > best_id)); then
      best_id="${id}"
      best="${dir}llama-server"
    fi
  done
  [[ -n "${best}" ]] && printf '%s\n' "${best}"
  return 0
}

# Poll an HTTP endpoint until it answers 2xx; non-zero on timeout. curl is
# optional at call time (the caller decides whether that is fatal).
wait_http_ok() {
  local url="$1" budget="$2" waited=0
  command -v curl >/dev/null 2>&1 || return 1
  until curl -fsS --max-time 2 "${url}" >/dev/null 2>&1; do
    sleep 1
    waited=$((waited + 1))
    [[ "${waited}" -ge "${budget}" ]] && return 1
  done
  return 0
}

# Install or refresh the systemd --user unit that serves one GGUF model with
# llama-server. Idempotent: an identical unit is left alone; the daemon
# reloads and the service starts or restarts only when the unit content
# changed or the service is not running yet. A live health check follows any
# start or restart.
cmd_service() {
  [[ -n "${SERVICE_MODEL}" ]] || usage_err "service requires --model PATH."
  require_uint "--ctx" "${SERVICE_CTX}"
  require_uint "--parallel" "${SERVICE_PARALLEL}"
  if [[ -n "${SERVICE_THREADS}" ]]; then
    require_uint "--threads" "${SERVICE_THREADS}"
  fi
  require_uint "--port" "${SERVICE_PORT}"
  [[ "${SERVICE_PORT}" -le 65535 ]] || usage_err "--port requires a port between 1 and 65535."
  case "${SERVICE_NAME}" in
    '' | *[!A-Za-z0-9_.-]*)
      usage_err "--name must be a plain unit basename (letters, digits, dot, dash, underscore)."
      ;;
  esac
  if [[ ! -f "${SERVICE_MODEL}" ]]; then
    die "model file not found: ${SERVICE_MODEL}"
  fi

  local alias="${SERVICE_ALIAS}"
  if [[ -z "${alias}" ]]; then
    alias="$(basename "${SERVICE_MODEL}")"
    alias="${alias%.[gG][gG][uU][fF]}"
  fi

  # The unit execs a binary literally named llama-server (the name contract
  # check relies on), so only that binary resolves here -- not the unified
  # `llama` from the curl installer.
  local bin=""
  if command -v mise >/dev/null 2>&1; then
    bin="$(mise which llama-server 2>/dev/null || true)"
  fi
  if [[ -z "${bin}" ]]; then
    bin="$(mise_llama_server_bin)"
  fi
  if [[ -z "${bin}" ]]; then
    bin="$(command -v llama-server 2>/dev/null || true)"
  fi
  if [[ -z "${bin}" ]]; then
    ui_banner "llama.cpp service"
    ui_row "!!" "llama-server" "binary not found"
    say ""
    VERDICT="llama-server not installed; run setup first"
    print_verdict
    return 1
  fi

  ui_banner "llama.cpp service"
  ui_kv "unit" "${SERVICE_NAME}.service"
  ui_kv "binary" "$(home_display_path "${bin}")"
  ui_kv "model" "$(home_display_path "${SERVICE_MODEL}")"
  ui_kv "alias" "${alias}"
  ui_kv "ctx" "${SERVICE_CTX}"
  ui_kv "parallel" "${SERVICE_PARALLEL}"
  if [[ -n "${SERVICE_THREADS}" ]]; then
    ui_kv "threads" "${SERVICE_THREADS}"
  fi
  ui_kv "host" "${SERVICE_HOST}"
  ui_kv "port" "${SERVICE_PORT}"
  if [[ ${#SERVICE_EXTRA_ARGS[@]} -gt 0 ]]; then
    ui_kv "extra" "${SERVICE_EXTRA_ARGS[*]}"
  fi

  local execstart="" tok
  while IFS= read -r tok; do
    [[ -n "${tok}" ]] || continue
    execstart+="${execstart:+ }$(execstart_quote "${tok}")"
  done < <(service_execstart_tokens \
    "${bin}" "${SERVICE_MODEL}" "${alias}" "${SERVICE_CTX}" "${SERVICE_PARALLEL}" \
    "${SERVICE_THREADS}" "${SERVICE_HOST}" "${SERVICE_PORT}" "${SERVICE_EXTRA_ARGS[@]}")

  local unit_dir="${HOME}/.config/systemd/user"
  local unit_path="${unit_dir}/${SERVICE_NAME}.service"
  local new_text
  new_text="$(service_unit_text "${SERVICE_NAME}" "${alias}" "${execstart}")"

  if [[ "${DRY_RUN}" -eq 1 ]]; then
    ui_kv "mode" "dry-run"
    say "would write: $(home_display_path "${unit_path}")"
    while IFS= read -r line; do say "${line}"; done <<<"${new_text}"
    say "would: systemctl --user daemon-reload"
    say "would: systemctl --user enable --now ${SERVICE_NAME}.service"
    say ""
    VERDICT="dry-run only (nothing installed)"
    print_verdict
    return 0
  fi

  local changed=0
  if [[ -f "${unit_path}" && "$(<"${unit_path}")" == "${new_text}" ]]; then
    ui_row ok "${SERVICE_NAME}.service" "already up to date"
  else
    mkdir -p "${unit_dir}"
    local tmp
    tmp="$(mktemp "${unit_dir}/.llama-service.XXXXXX")"
    printf '%s\n' "${new_text}" >"${tmp}"
    mv -f "${tmp}" "${unit_path}"
    changed=1
    ui_row ok "${SERVICE_NAME}.service" "written ($(home_display_path "${unit_path}"))"
  fi

  systemctl --user daemon-reload
  local state
  state="$(systemctl --user is-active "${SERVICE_NAME}.service" 2>/dev/null || true)"
  if [[ "${changed}" -eq 1 ]]; then
    if [[ "${state}" == "active" ]]; then
      say "unit changed; restarting..."
      systemctl --user restart "${SERVICE_NAME}.service"
    else
      say "enabling and starting..."
      systemctl --user enable --now "${SERVICE_NAME}.service"
    fi
  elif [[ "${state}" != "active" ]]; then
    say "unit unchanged but not active; enabling and starting..."
    systemctl --user enable --now "${SERVICE_NAME}.service"
    changed=1
  fi

  if [[ "${changed}" -eq 1 ]]; then
    say "waiting for http://127.0.0.1:${SERVICE_PORT}/health ..."
    if ! wait_http_ok "http://127.0.0.1:${SERVICE_PORT}/health" 30; then
      ui_row "!!" "health" "no answer"
      say ""
      VERDICT="installed, but health check failed; see journalctl --user -u ${SERVICE_NAME}"
      print_verdict
      return 1
    fi
    ui_row ok "health" "ok"
  fi

  say ""
  VERDICT="service ready on port ${SERVICE_PORT}"
  print_verdict
}

main() {
  parse_args "$@"
  case "${COMMAND}" in
    check) cmd_check ;;
    setup) cmd_setup ;;
    model) cmd_model ;;
    service) cmd_service ;;
    *) die "internal error: unhandled command ${COMMAND}" ;;
  esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
  main "$@"
fi
