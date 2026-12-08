# AGENTS.md

Contract for agents and contributors working in this repository. Human entry point: [`README.md`](README.md).

## What this repo is

Public hardware-focused notes, reproducible benchmarks, and tooling for running modern models on older CPUs across two tracks:

- **LLM generation** — `llama.cpp` runtime setup, CPU/SIMD/RAM trade-offs, prefill and decode measurements.
- **Decision inference** — bounded classification and gating via constrained generation or dedicated decision endpoints (such as `/v1/systemone`).

Generic Linux administration scripts and personal homelab inventory do not belong here.

## Layout

```text
README.md           # Public entry point and script index
LICENSE             # MIT
AGENTS.md           # This contract
mise.toml           # Dev and CI toolchain + tasks (`mise run check`)
docs/               # Guides (`llm/`, `decision-models/`) and document `templates/`
llama/              # llama.cpp runtime notes and `setups/` host profiles
benchmarks/         # Fixed-protocol measurement runs (`YYYY-MM-DD-<slug>/`)
scripts/            # Executable `.sh` and `.py` tools + `tests/` (contract in `scripts/README.md`)
```

## Rules

- **English only** in all files, commit messages, issues, and PRs.
- **No personal data or private infrastructure (rule 13)** — never commit secrets, private/Tailscale IPs, hostnames, SSIDs, usernames, local home paths, tokens, or raw personal command history. Reference runtime endpoints via `${LLAMA_HOST}`, `${LLAMA_PORT}`, `${LLAMA_BASE}`, or RFC 5737 documentation IPs (`192.0.2.0/24`). Applies to code, docs, commits, issues, and PRs.
- **No number without its protocol** — every speed, latency, or verdict metric in docs or setup tables must trace to a dated folder in `benchmarks/` recording the host class, engine build, model + quant, fixed protocol, exact command, and raw outputs. Leave unmeasured cells as `n/a`.
- **Executable code lives in `scripts/`** — kebab-case `.sh` and `.py` only, with shebang, strict mode, `--help` (exit 0, no bare `help` subcommand), and an entry in root `README.md`. Follow [`scripts/README.md`](scripts/README.md) for CLI mechanics (UX, read-only default, idempotency, `-n`/`--dry-run`, `-q`/`--quiet`, atomic writes, drop-ins, exit codes, and formatting).
- **Document formats** — use the repo's defined structures instead of ad-hoc layouts:
  - **Benchmarks:** one folder per run under `benchmarks/YYYY-MM-DD-<slug>/`, following [`docs/templates/benchmark.md`](docs/templates/benchmark.md) and the raw-artifact contract in [`benchmarks/README.md`](benchmarks/README.md); index one row in `benchmarks/README.md`.
  - **Host setups:** one file per host under `llama/setups/<slug>.md`, following [`docs/templates/host-setup.md`](docs/templates/host-setup.md); index one row in `llama/setups/README.md`. The slug is the lowercase CPU model plus RAM size, or RAM type when size is unrecorded (e.g. `xeon-e5-2680v4-64gb.md`, `i5-4570-ddr3.md`); append `-2` on collision.
  - **Guides:** under `docs/llm/` or `docs/decision-models/`, one file per concern (how-to, reference, or explanation); index pages only link. See [`docs/README.md`](docs/README.md).

## Git and GitHub

- Branch from `main`: `feat/`, `fix/`, `docs/`, `bench/`, `ci/`, `chore/` (include the issue number when resolving one, e.g. `fix/3-rule13-matchers`). Do not commit or push directly to `main`.
- **Conventional Commits** (`feat:`, `fix:`, `docs:`, `bench:`, `ci:`, `test:`, `chore:`), imperative subject ≤ 50 chars, no trailing period; body explains why, wrapped at 72 chars. One logical change per commit.
- Use `gh` for issues and PRs. Link resolving issues with `Closes #N`, squash-merge, and delete the branch after merge.
- State the verification actually run in the PR body — never report a plan as a result. Do not merge your own PR unless asked.
- Close issues only via the resolving PR or with an explicit reason.

## Verification

Run the full local gate before pushing:

```bash
mise run check
```

This runs `lint` (`shellcheck`, `shfmt`, `py_compile`, `ruff`), `test` (shell unit/smoke + Python unit tests), `recipes` (`scripts/tests/test_repo_contract.py`, `rumdl`, offline `lychee`), and `security` (`gitleaks`, `actionlint`, `zizmor`, `pinact`). Run `mise run links` when adding or changing external URLs.
