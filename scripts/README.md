# Scripts

All executable code in this repository lives under `scripts/` (one script per file, kebab-case names).

## Inventory

| Script | Role |
|---|---|
| [`llama.sh`](llama.sh) | Check host readiness, install `llama.cpp`, download GGUF models |
| [`llama-server.sh`](llama-server.sh) | ExecStart target of the `llama-server` systemd --user unit (i5-4570 DDR3 setup; flags rationale in its benchmark folder) |
| [`llama-governor.sh`](llama-governor.sh) | Inspect and switch Linux CPU frequency governors and report clocks |
| [`bench-prefill.py`](bench-prefill.py) | Measure CPU prefill latency against an OpenAI-compatible `llama-server` |
| [`bench-approval-verdicts.py`](bench-approval-verdicts.py) | Measure smart-approval verdict stability against a `llama-server` |
| [`bench-approval-gate.py`](bench-approval-gate.py) | Compare the production approval gate against a decision-model endpoint, including the detector route for commands no model sees |

Shared helpers live in `scripts/lib/` (e.g. `scripts/lib/ui.sh`). Automated tests live in `scripts/tests/`:

| Test file | Coverage |
|---|---|
| `scripts/tests/test-llama-unit.sh` | Unit tests for `scripts/llama.sh` helpers and fixtures |
| `scripts/tests/test-governor-unit.sh` | Unit tests for `scripts/llama-governor.sh` helpers |
| `scripts/tests/test-smoke.sh` | CLI smoke tests (`--help`, exit codes, fixtures, Python CLIs) |
| `scripts/tests/test_bench_unit.py` | Unit tests for Python benchmark runners and aggregation |
| `scripts/tests/test_repo_contract.py` | Repo layout, shebangs, `--help`, indexes, JSON/TOML, rule 13 |

## CLI contract

These rules apply to every top-level script in `scripts/`.

### General

1. **Naming and parameters** — name scripts by what they do, not by a single run or date. Pass run parameters via CLI flags; never hardcode run-specific values or host addresses.
2. **Shebang and strict mode** — shell scripts start with `#!/usr/bin/env bash` and `set -euo pipefail` (libraries in `scripts/lib/` keep the shebang). Python scripts start with `#!/usr/bin/env python3`.
3. **Help** — support `-h` / `--help` (exit `0`) and reject a bare `help` subcommand (exit `2`).
   - **Shell (`.sh`):** print `Usage`, `Commands`, `Options`, then `Examples`. The usage line is `script.sh [<command>] [options]`. Include one example line per command (at most two extra examples for commands taking arguments).
   - **Python (`.py`):** use `argparse` so `-h` / `--help` lists every flag, description, and default.
4. **Exit codes** — `0` success, `1` runtime failure, `2` usage error.
5. **Streams** — results on stdout; progress, warnings, and errors on stderr.
6. **README parity** — add every new top-level script to the table in the root [`README.md`](../README.md) with a one-line description.

### Shell script mechanics (`.sh`)

- **Command-first** — usage is `script.sh [<command>] [options]`; a command precedes its options, while global options `-h`, `-n`, and `-q` may appear before or after the command.
- **Read-only by default** — running with no arguments executes the read-only command (`status`, except `llama.sh` which uses `check`). Any system modification requires an explicit command.
- **Idempotent** — re-running a modifying command must be safe and yield the same end state.
- **Dry-run (`-n` / `--dry-run`)** — any script that writes must support dry-run without changing state. Print planned actions on stdout, one `would:` line per action; when replacing a file, also print the destination path and full new contents.
- **Quiet (`-q` / `--quiet`)** — suppress non-error stdout (including banners and dry-run plans) while keeping warnings and errors on stderr. Quiet wins over dry-run output while preserving the dry-run exit code.
- **Root only when writing** — check privileges only for real writes; read-only and dry-run paths run as a normal user.
- **Drop-ins and atomic writes** — prefer drop-in directories over editing distro-owned files. Never overwrite files in place:
  - If destination contents already match, write nothing, create no backup, and print `unchanged`.
  - Otherwise write a temp file in the destination directory and `mv` it onto the destination.
  - If an existing destination is not a managed drop-in (a file in a drop-in directory created and owned solely by this script), copy it to `<destination>.bak` in the same directory before the `mv`, overwriting any prior `.bak`. Replace managed drop-ins atomically with no backup.
  - Clean up temporary files via `trap`.
- **Terminal UX** — banners, boxed layouts, colour, and aligned tables are encouraged (via `scripts/lib/ui.sh`), but draw them only when stdout is a TTY and `NO_COLOR` is unset.
- **Structure and lint** — organize into functions plus `main "$@"`; use `local` and `readonly`; quote expansions; never use `eval`. Must pass `shellcheck -x` (no unjustified disables) and `shfmt -i 2 -ci`.

### Python script mechanics (`.py`)

- Prefer the standard library for standalone benchmark clients so they run anywhere with `python3`.
- Must pass `python3 -m py_compile`, `ruff check`, and `ruff format --check`.
- Emit clean JSON to stdout or `--output <path>`; send progress logs to stderr.
