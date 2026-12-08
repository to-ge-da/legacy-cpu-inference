# Agent contract

Rules for anyone (human or agent) adding to this repo. This file is the authority here.

1. **All executable code in `scripts/`** — every `.sh` and `.py` lives under
   `scripts/` (one script per file). Shell scripts use kebab-case `.sh` names
   (e.g. `llama-governor.sh`). Name scripts by what they do, not by the test or
   run that first used them (e.g. `bench-prefill.py`, not a date-stamped
   generator). Parameters are argparse / CLI flags; nothing run-specific is
   hardcoded.
2. **Shebang and strict mode** — shell: `#!/usr/bin/env bash` and
   `set -euo pipefail`. Python: `#!/usr/bin/env python3`.
3. **Help** — `-h` / `--help` only (no `help` command).
   - **Shell (`.sh`):** Print Usage, Commands, Options, then Examples. The
     usage line is `script.sh [<command>] [options]`. One example line per
     command. A command that takes arguments may add at most two more example
     lines. No line cap.
   - **Python (`.py`):** Use `argparse` so `-h` / `--help` lists every flag
     with a short description and defaults; no custom `help` subcommand.
4. **Good UX/UI** — ASCII banners, boxed layouts, color, and aligned tables are
   encouraged; scripts should feel polished (see `scripts/llama.sh check`).
   Draw them only when stdout is a TTY and `NO_COLOR` is unset.
5. **Read-only by default** — running with no arguments runs the read-only
   command. A change needs an explicit command. Name that command `status`,
   except `scripts/llama.sh`, which already names it `check`.
6. **Idempotent** — re-running a change is safe and yields the same end state.
7. **Dry-run** — anything that writes accepts `-n` / `--dry-run`. What it prints,
   and how `-q` affects that print, is only in CLI conventions below.
8. **Root only when writing** — check root only for a real write. The read-only
   command and dry-run run as a normal user.
9. **Prefer drop-ins** — never edit distro-owned files when a drop-in directory exists.
10. **File replace** — follow the write procedure in CLI conventions. Do not
    overwrite in place.
11. **Clear exit codes** — `0` ok, `1` runtime failure, `2` usage error.
12. **Must pass `shellcheck`** — no new warnings without an explicit, justified disable.
13. **No personal data** — no secrets, IPs, hostnames, SSIDs, usernames, tokens, or other personal data — in code, docs, commit messages, issues, and PRs. Runtime configs reference hosts via env placeholders (`${LLAMA_HOST}`, `${LLAMA_PORT}`); per-host values live outside the repo.
14. **Update the README** — add each new script to the README list with a one-line description.

## Scope

This repo holds the local-AI deployment itself: server runtime configs, tuning scripts,
benchmarks. Generic Linux admin scripts do not belong here. Running notes live in
`llama/README.md`. Decisions live in issues.

## Benchmarks

One folder per run under `benchmarks/<date>-<slug>/`, containing `README.md` plus
the raw result files (e.g. JSON). The README must state: date, host class (CPU
model, RAM type, governor), llama.cpp build, model + quant, the fixed protocol
used, and the **exact command** that produced the results (including flags).
`benchmarks/README.md` indexes one row per run. No number without its protocol.

## Commit conventions

- Imperative subject, ≤ 50 chars, no trailing period: `Add GPU detection to check`.
- Optional scope prefix: `scripts:`, `docs:`, `ci:`, `benchmarks:`.
- Body explains why, not what; wrap at 72 chars.
- One logical change per commit; unrelated fixes get their own commit.

## Issues and pull requests

- **Issues**: one topic per issue, labeled (`bug`, `enhancement`, `docs`, `benchmarks`).
  Constraints, measurements, and open questions live in the issue body, not in chat.
- **Setup files**: one `llama/setups/<slug>.md` per host. The slug is the
  lowercase CPU model plus RAM size, or RAM type when size is unrecorded (e.g.
  `xeon-e5-2680v4-64gb.md`, `i5-4570-ddr3.md`); on collision, append a short
  suffix (`-2`). `llama/setups/README.md` indexes one row per host.
- **Branches**: `fix/<issue>-<slug>` or `feat/<issue>-<slug>` (e.g. `feat/1-cpu-governor`).
- **PRs**: link the issue with `Closes #N`; state the verification actually run (smoke,
  unit tests, lint) — never present a plan as if it were a result.
- **Close issues** only via the resolving commit/PR or with an explicit reason.
- Issues, PRs, and comments follow rule 13: no personal data.

## CLI conventions

These mechanics apply to every script in `scripts/`, including `scripts/llama.sh`.
Rules 3, 4, 5, and 11 are not repeated here.

- **Command-first**: the usage line is `script.sh [<command>] [options]`, the
  same form as rule 3. A command, when given, comes before its options. Global
  options `-h`, `-n`, and `-q` may appear before or after the command.
- **Quiet**: `-q` / `--quiet` suppresses non-error stdout, including banners and
  dry-run lines. Warnings and errors stay on stderr. Quiet wins: with both `-q`
  and `-n`, print no plan and still exit with the code the dry-run would have
  used.
- **Streams**: results on stdout; warnings and errors on stderr.
- **Dry-run**: `-n` / `--dry-run` writes nothing. Print planned actions on
  stdout, one `would:` line per action, as `scripts/llama.sh` setup and model
  do. When the action replaces a file, also print the destination path and the
  full new contents.
- **Writes**: file replaces only. Installs and downloads are not file replaces.
  If the destination already has the same contents, write nothing, back nothing
  up, and print `unchanged`. Otherwise write a temp file in the destination
  directory and `mv` it onto the destination. If that destination exists and is
  not a managed drop-in, copy it to `<destination>.bak` in the same directory
  before the `mv`, overwriting that `.bak` if it exists. A managed drop-in is a
  file in a drop-in directory that this script created and is the only writer
  of. Replace a managed drop-in atomically and do not back it up.
- **Structure**: functions plus `main "$@"`; `local` / `readonly`; quoted expansions; no `eval`; trap cleanup for temps.
- **Formatting**: `shfmt -i 2 -ci`.
