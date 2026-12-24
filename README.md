# legacy-cpu-inference

[![CI](https://github.com/to-ge-da/legacy-cpu-inference/actions/workflows/ci.yml/badge.svg)](https://github.com/to-ge-da/legacy-cpu-inference/actions/workflows/ci.yml)

Measured LLM generation and decision inference on older CPUs — reproducible `llama.cpp` setups, fixed-protocol benchmarks, and CLI tooling.

## Scope

This repository documents what actually works (and which bottlenecks matter) when running modern small models on older x86_64 and ARM CPUs without a GPU, across two tracks:

- **LLM generation** ([`docs/llm/`](docs/llm/README.md)) — `llama.cpp` runtime install, server flags, quantisation trade-offs, CPU governors, and prefill/decode latency.
- **Decision inference** ([`docs/decision-models/`](docs/decision-models/README.md)) — bounded classification, routing, and tool-approval gating via constrained `/v1/chat/completions` (`temperature: 0`, stop sequences, GBNF grammar) or dedicated decision endpoints (such as `/v1/systemone` probability distributions).

**Measured claims only.** Every speed, latency, or verdict number in this repository traces to a dated folder in [`benchmarks/`](benchmarks/README.md) with its fixed protocol, exact command, and raw outputs. Unmeasured cells stay `n/a`.

## Measured findings

Baseline host so far: **2013 Haswell** (Intel i5-4570, 4C/4T, AVX2+FMA, dual-channel DDR3) — see [`llama/setups/i5-4570-ddr3.md`](llama/setups/i5-4570-ddr3.md).

| Date | Track | Experiment | Key result | Record |
|---|---|---|---|---|
| 2026-10-13 | `llm` | CPU governor A/B (`ondemand` vs `performance`) on `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` | ~103 tok/s prefill (659 tok / 6.40 s); no measurable difference — keep `ondemand` | [`2026-10-13-governor-ab`](benchmarks/2026-10-13-governor-ab/) |
| 2026-10-30 | `decision` | Smart-approval temperature & grammar A/B on `LFM3-1.7B-QAD-Q4_0.gguf` (34 cases × 5 reps) | `temperature 0`: 34/34 stable, 7.1% benign escalations, 0/80 dangerous approvals; `0.3` destabilises 3 cases and nearly doubles escalations (12.9%); grammar had no effect | [`2026-10-30-approval-verdicts`](benchmarks/2026-10-30-approval-verdicts/) |
| 2026-11-03 | `decision` | Command-length escalation sweep on `LFM3-1.7B-QAD-Q4_0.gguf` (benign heredoc) | Verdict flips `approve` → `escalate` between 1422 and 1742 chars on identical intent; a deterministic `smart_policy` rule flips both sizes back | [`2026-11-03-command-length-escalation`](benchmarks/2026-11-03-command-length-escalation/) |
| 2026-12-08 | `decision` | Production approval gate vs decision endpoint, same 56 cases × 5 reps, detector routing included | Gate refuses 11/13 flagged safe cases; detectors approve 10/26 dangerous cases before any model runs; within the flagged pool the decision arm cuts refusals from 11/13 to 4/13 at ~19× the median latency | [`2026-12-08-approval-gate-comparison`](benchmarks/2026-12-08-approval-gate-comparison/) |
| 2026-12-10 | `llm` | Parallel slots (`-np 1` vs `-np 2`) for two shared auxiliary consumers on `LFM3-1.7B-QAD-Q4_0.gguf` | 4-deep volley wall 1.029 s → 0.897 s median; single-request latency unchanged; `-c` is split across slots, so `-c` doubled to keep 8192 per slot | [`2026-12-10-parallel-slots`](benchmarks/2026-12-10-parallel-slots/) |
| 2026-12-24 | `llm` | DFlash2 speculative decoding on `LFM3-1.7B-QAD-Q4_0.gguf` (`--spec-draft-n-max` curve, production flags) | On build 13646 with `-c 16384 -np 2` and thinking disabled, `n-max 15` drops medium decode to 5.08 tok/s; `n-max 3` is the best speculative value (short/medium 20.48/14.17 vs baseline 19.0/18.83) | [`2026-12-24-dflash2-spec-decode`](benchmarks/2026-12-24-dflash2-spec-decode/) |

## Quick start

### 1. Check host and install `llama.cpp`

```bash
./scripts/llama.sh check
./scripts/llama.sh setup
./scripts/llama.sh model org/model-GGUF '*Q4_0*'
```

See [`llama/README.md`](llama/README.md) for alternative install methods (official curl installer, release binaries, or CMake source build), binary roles, and `LLAMA_MIN_BUILD` checks.

### 2. Run a benchmark against `llama-server`

Set `LLAMA_BASE` to your running `llama-server` URL (for example `http://${LLAMA_HOST}:${LLAMA_PORT}`):

```bash
# Prefill latency (short + long prompt buckets)
python3 scripts/bench-prefill.py \
  --url "${LLAMA_BASE}" \
  --model <alias> \
  --label baseline \
  --output results-baseline.json

# Smart-approval verdict stability (34 cases x 5 reps)
python3 scripts/bench-approval-verdicts.py \
  --url "${LLAMA_BASE}" \
  --model <alias> \
  --temperature 0 \
  --label temp-0 \
  --output results-temp-0.json
```

### 3. Run repository checks locally

Tooling is pinned in [`mise.toml`](mise.toml):

```bash
mise install
mise run check
```

## Repository layout

| Path | Contents |
|---|---|
| [`docs/`](docs/README.md) | Guides for [LLM generation](docs/llm/README.md) and [decision models](docs/decision-models/README.md), plus [benchmark](docs/templates/benchmark.md) and [host-setup](docs/templates/host-setup.md) templates |
| [`llama/`](llama/README.md) | `llama.cpp` CPU install notes, binaries, SIMD flags, and [tested host setups](llama/setups/README.md) |
| [`benchmarks/`](benchmarks/README.md) | Dated fixed-protocol runs (`YYYY-MM-DD-<slug>/`), raw JSON outputs, and the benchmark schema contract |
| [`scripts/`](scripts/README.md) | Executable `.sh` and `.py` tools, shared UI helpers, unit/smoke tests, and the CLI contract |
| [`AGENTS.md`](AGENTS.md) | Contributor and agent rules, Git/PR workflow, and verification gate |

## Scripts

All executable scripts live in [`scripts/`](scripts/README.md) and support `-h` / `--help`.

| Script | Default / Mode | Description |
|---|---|---|
| [`llama.sh`](scripts/llama.sh) | `check` (read-only) | Check host readiness, install `llama.cpp` via `mise`, download GGUF models, install a model-serving systemd --user unit (`service`) |
| [`llama-governor.sh`](scripts/llama-governor.sh) | `status` (read-only) | Inspect, switch, and revert Linux CPU frequency governors and report clocks |
| [`bench-prefill.py`](scripts/bench-prefill.py) | CLI client | Measure prefill latency across prompt-size buckets against `llama-server` |
| [`bench-approval-verdicts.py`](scripts/bench-approval-verdicts.py) | CLI client | Measure smart-approval verdict stability and latency against `llama-server` |
| [`bench-approval-gate.py`](scripts/bench-approval-gate.py) | CLI client | Compare the production approval gate against a decision-model endpoint, including the detector route for commands no model sees |

## Contributing

- **Add a benchmark run:** copy [`docs/templates/benchmark.md`](docs/templates/benchmark.md) to `benchmarks/YYYY-MM-DD-<slug>/README.md`, commit raw JSON outputs, and add one row to [`benchmarks/README.md`](benchmarks/README.md).
- **Add a tested host:** copy [`docs/templates/host-setup.md`](docs/templates/host-setup.md) to `llama/setups/<cpu>-<ram-size>gb.md` and add one row to [`llama/setups/README.md`](llama/setups/README.md).
- **Rules & checks:** follow [`AGENTS.md`](AGENTS.md) (English-only, zero personal data or private IPs, Conventional Commits) and run `mise run check` before opening a PR.

## License

[MIT](LICENSE)
