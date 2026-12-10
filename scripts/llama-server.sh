#!/usr/bin/env bash
# llama-server systemd --user unit script for the i5-4570 DDR3 setup
# (see llama/setups/i5-4570-ddr3.md).
#
# Installed on the host as the ExecStart of llama-server.service; serves
# an OpenAI-compatible endpoint for auxiliary decision slots. Do not run
# by hand while the service is active (port conflict).
#
# Flag rationale: benchmarks/2026-12-10-parallel-slots/
set -euo pipefail

usage() {
  cat <<'EOF'
Usage: llama-server.sh [<options>]

ExecStart target of the llama-server systemd --user unit for the
i5-4570 DDR3 setup. Runs llama-server with the flags recorded in
llama/setups/i5-4570-ddr3.md; the flag rationale lives in
benchmarks/2026-12-10-parallel-slots/.

Options:
  -h, --help    Show this help and exit.

Commands:
  (none)        Exec llama-server with the recorded flags. This is the
                systemd entry point; start the service instead of running
                it by hand.

Examples:
  llama-server.sh --help              Show this help.
  systemctl --user start llama-server Start the service that execs this script.
EOF
}

main() {
  case "${1:-}" in
    "") ;;
    -h | --help)
      usage
      return 0
      ;;
    *)
      printf 'unknown argument: %s\n' "$1" >&2
      usage >&2
      return 2
      ;;
  esac

  readonly llama_bin="$HOME/.local/share/mise/installs/llama-cpp/12359/llama-server"
  readonly model="$HOME/models/LFM3-1.7B/LFM3-1.7B-QAD-Q4_0.gguf"

  exec "$llama_bin" \
    -m "$model" \
    -a lfm-local \
    -c 16384 \
    -np 2 \
    -t 4 \
    --no-reasoning-preserve \
    -lv 4 \
    --load-mode mmap+mlock \
    --swa-full \
    --host 0.0.0.0 \
    --port 8080
}

main "$@"
