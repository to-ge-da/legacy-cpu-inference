# Benchmarks

Fixed-protocol measurement records for LLM generation and decision inference. Every run lives in its own dated folder with a `README.md` and raw outputs.

## Index

| Date | Track | What was tested | Host | Model | Result | Folder |
|---|---|---|---|---|---|---|
| 2026-10-13 | `llm` | CPU governor A/B (ondemand vs performance) prefill latency | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf | No measurable difference; keep ondemand | [2026-10-13-governor-ab](2026-10-13-governor-ab/) |
| 2026-10-30 | `decision` | Smart-approval verdict stability (temperature 0 vs 0.3, grammar on/off) | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf | Temperature 0.3 destabilises 3 cases and doubles escalations; grammar irrelevant; set temperature 0 | [2026-10-30-approval-verdicts](2026-10-30-approval-verdicts/) |
| 2026-11-03 | `decision` | Smart-approval escalation by command length (benign heredoc sweep) | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf | Verdict flips approve->escalate between 1422 and 1742 chars on identical intent; a smart_policy rule flips both sizes back | [2026-11-03-command-length-escalation](2026-11-03-command-length-escalation/) |
| 2026-12-08 | `decision` | Production gate vs decision endpoint on one 56-case set, detector routing included | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf vs d1-2B-Q8_0.gguf | Gate refuses 11/13 flagged safe cases; the detector approves 10/26 dangerous cases before any model runs; within the flagged pool the decision arm cuts refusals 11/13->4/13 at ~19x median latency | [2026-12-08-approval-gate-comparison](2026-12-08-approval-gate-comparison/) |
| 2026-12-10 | `llm` | Parallel slots (`-np 1` vs `-np 2`) for two shared auxiliary consumers | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf | 4-deep volley wall 1.029 s -> 0.897 s median; single-request unchanged; `-c` is split across slots so `-c` doubled to keep 8192 per slot | [2026-12-10-parallel-slots](2026-12-10-parallel-slots/) |
| 2026-12-15 | `llm` | CPU prefill/decode throughput, and quant vs build on the same host | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf vs LFM3-1.7B-Q4_K_M.gguf vs LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf | Prefill 71.6 / 89.8 / 102.9 tok/s, decode 19.8 / 18.8 / 30.0 tok/s; the 25% prefill gap between quants survives both builds (delta <0.5%), while `QAD-Q4_0` decodes 6% faster | [2026-12-15-cpu-throughput](2026-12-15-cpu-throughput/) |
| 2026-12-24 | `llm` | DFlash2 speculative decoding (`n-max` curve on production flags, sampling, sanity) | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf + LFM3-1.7B-DFlash2-Q4_0.gguf | Build 13646, `-c 16384 -np 2`, thinking disabled: `n-max 15` medium decode 5.08 tok/s; `n-max 3` short/medium 20.48/14.17 vs baseline 19.0/18.83 | [2026-12-24-dflash2-spec-decode](2026-12-24-dflash2-spec-decode/) |

## Benchmark format

Start new runs from [`docs/templates/benchmark.md`](../docs/templates/benchmark.md).

### Folder layout

- Path: `benchmarks/YYYY-MM-DD-<slug>/` (lowercase kebab-case, one experiment per folder).
- Required files: `README.md` plus the raw measurement outputs (`results-<label>.json` preferred; sanitized `.txt` transcripts allowed only for ad-hoc probes accompanied by the exact reproduction snippet).
- Every folder must be listed as one row in the index table above.

### Required `README.md` sections

1. **Metadata table** — date, track (`llm` or `decision`), host setup link, `llama.cpp` build, model + quant, script used, raw artifact filenames.
2. **Question** — the hypothesis or operational decision being tested.
3. **Fixed protocol** — hardware state (governor, thermal/load caveats), server flags, workload & sample size, sampling/threshold knobs, prompt-cache rule, and aggregation method.
4. **Command** — exact reproducible invocation using `${LLAMA_BASE}` / `${LLAMA_HOST}:${LLAMA_PORT}` placeholders.
5. **Results** — summary table with medians + spread (min–max / IQR) or verdict rates + stability, never bare averages.
6. **Analysis & Decision** — what the numbers show and what config or design choice follows.
7. **Not measured** — explicit boundary of what is not claimed.

### Raw JSON contract

Scripted runners emit clean JSON with at least:

- **Common top-level keys:** `model` (string) and `label` (string).
- **LLM latency runs** (`scripts/bench-prefill.py`): `medians_ms` (`{bucket: float}`) and `rows` (`[{bucket, label, wall_ms, prompt_tokens}]`, with warmup rows labelled `warmup`).
- **Decision runs** (`scripts/bench-approval-verdicts.py` or decision-endpoint runners): `protocol` (cases, reps, sampling/grammar or threshold parameters, verdict parser), `summary` (decision rates such as `allow_escalate_rate` and `deny_approve_rate`, `stable_cases`, `cases_total`, `latency_ms`), and `cases` (per-case id, expected class, counts or `distribution` `{option: probability}`, majority verdict, stability, wall times).
