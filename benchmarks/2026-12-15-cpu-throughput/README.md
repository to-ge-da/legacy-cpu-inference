# CPU prefill and decode throughput on the Haswell host

| Field | Value |
|---|---|
| Date | `2026-12-15` |
| Track | `llm` |
| Host | [`i5-4570 DDR3`](../../llama/setups/i5-4570-ddr3.md) |
| Engine | `llama.cpp` `llama-bench` `13132` (`1.1.1-dev`, commit `756aea708`) |
| Model | `LFM3-1.7B-QAD-Q4_0.gguf` (`Q4_0`), `LFM3-1.7B-Q4_K_M.gguf` (`Q4_K_M`), `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` (`Q4_0`) |
| Script | `llama-bench` directly (no repo runner; raw JSON kept as-is) |
| Raw artifacts | `results-lfm3-qad-q4_0-build13132.json`, `results-lfm3-q4_k_m-build13132.json`, `results-lfm25-1.2b-qad-q4_0-build13132.json`, `results-matrix-*.json` |

## Question

The host setup has kept prefill and decode at `n/a` since the first import: every
prior run on this host measured latency or verdicts, never tokens per second. Two
questions follow.

1. What is the raw prefill and decode throughput of the in-service LFM3 1.7B, so the
   setup table can stop saying `n/a`?
2. Quant choice on this host is not settled: the service runs `QAD-Q4_0`, while an
   earlier cross-host probe used `Q4_K_M` and saw markedly different prefill. Is the
   gap real, and is it the quant or the `llama.cpp` build?

## Fixed protocol

- **Host state:** Intel i5-4570 (4C/4T, Haswell, AVX2+FMA), 23.9 GiB dual-channel DDR3, no swap, governor `ondemand`, no turbo control. Idle at the start of the run (load average 0.17, `/proc/pressure/cpu` `some avg10=0.00`, package temperature 33 C). The production `llama-server` stayed up throughout and held its model `mlock`'d at ~2.9 GiB resident, but consumed **0 CPU ticks** during the benchmark (sampled over 4 s), so it is not a confounder for CPU time; it does occupy RAM. A QEMU VM and the X server run on the host but were idle.
- **Server flags:** none - `llama-bench` loads the model itself. The in-service flags recorded in the setup table come from the unit (`-c 16384 -np 2 -t 4 --load-mode mmap+mlock --swa-full`) and are not exercised by this run.
- **Workload:** `llama-bench` prompt processing at 512 and 2048 tokens and token generation at 128 tokens, `-t 4`, `-r 5` repetitions, `-lm mmap+mlock`. One warmup run per case (`llama-bench` default).
- **Sampling / decision mode:** not applicable - no sampling, no grammar. `llama-bench` uses its own synthetic prompt.
- **Prompt cache:** irrelevant per case; `llama-bench` re-runs the same fixed prompt against a fresh sequence each repetition, so repeated runs are comparable to each other and **not** to a warm-cache server.
- **Metrics:** `tokens/s` mean +/- standard deviation as emitted by `llama-bench`, plus median and min-max over the 5 samples. The build-versus-quant matrix used `-p 512 -n 128` only (no 2048 case).

## Command

```bash
llama-bench \
  -m "${MODEL_DIR}/LFM3-1.7B-QAD-Q4_0.gguf" \
  -t 4 -r 5 -p 512,2048 -n 128 \
  -lm mmap+mlock \
  -o json > results-lfm3-qad-q4_0-build13132.json
```

Run once per model file. The 2x2 matrix repeats the same command with `-p 512 -n 128`
against `llama.cpp` builds `13132` and `13171` and both quants.

## Results

Throughput is tokens/s; spread is min-max over the 5 samples.

| Model (quant) | Build | prefill 512 | prefill 2048 | decode 128 |
|---|---|---|---|---|
| `LFM3-1.7B-QAD-Q4_0` (**in service**) | `13132` | **71.6** (71.26-71.84) | **69.8** (68.51-70.30) | **19.8** (19.64-19.98) |
| `LFM3-1.7B-Q4_K_M` | `13132` | **89.8** (89.62-90.04) | **87.0** (86.58-87.28) | **18.8** (18.50-18.96) |
| `LFM2.5-1.2B-Instruct-QAD-Q4_0` | `13132` | **102.9** (102.50-103.29) | **100.3** (100.17-100.36) | **30.0** (29.73-30.26) |

Build versus quant, `-p 512 -n 128`, `-t 4`, `-r 5`:

| Quant | Build `13132` prefill | Build `13171` prefill | Build `13132` decode | Build `13171` decode |
|---|---|---|---|---|
| `Q4_K_M` | 89.7 +/- 0.15 | 89.4 +/- 0.37 | 18.6 +/- 0.18 | 18.0 +/- 1.42 |
| `QAD-Q4_0` | 71.8 +/- 0.23 | 71.8 +/- 0.27 | 19.8 +/- 0.09 | 19.9 +/- 0.04 |

## Analysis

- **The quant, not the build, explains the prefill gap.** Across builds `13132` and `13171` the same quant lands within 0.5% (89.7 vs 89.4 prefill for `Q4_K_M`; 71.8 vs 71.8 for `QAD-Q4_0`). Between quants the gap is 25% at 512 tokens (89.7 vs 71.8) and 25% at 2048.
- **The trade goes the other way on decode.** `QAD-Q4_0` decodes 6% faster than `Q4_K_M` (19.8 vs 18.6 at 128 tokens). The 2x2 matrix reproduces this on both builds, so it is a quant property, not a build artifact. Direction is consistent with `Q4_0`'s cheaper per-weight dequantisation being paid on the memory-latency-bound decode path while the K-quant's lower bytes-per-weight help the compute-bound prefill - that mechanism is a plausible explanation, not something this run measured.
- **Both dimensions matter for the approval workload.** An approval prompt is short (~82 tokens) and the answer is one grammar-constrained word, so the run is decode-dominated: `QAD-Q4_0` wins. The 25% prefill advantage of `Q4_K_M` only pays off on long prompts, which this service does not serve.
- **The 1.2B prefill figure reproduces the older record.** The 2026-10-13 governor run measured ~103 tok/s prefill on 659 tokens with build `11558`; today's 102.9 at 512 tokens on build `13132` agrees. Decode was never recorded for that model and is now 30.0 tok/s.
- **Protocol deviation, and one discarded sample.** One intermediate run in the series reported prefill 38.8 tok/s on the in-service quant. It is excluded: a previous `llama-bench` invocation had outlived its shell timeout and was still running, with load average at 4.4. The final artifacts were captured after load returned to ~1 and reproduce the earlier stable readings (71.5 vs 71.8 prefill), so no contaminated value is recorded. Separately, `results-matrix-13171-q4_k_m.json` carries one decode sample at 15.75 (the other four: 18.8-19.1); the median of 18.84 is the value quoted above.
- **These numbers do not predict warm single-request latency.** The 2026-12-10 parallel-slots run measured 0.25 s for one approval request with prompt cache on, which is dominated by cache hits and a two-token answer. `llama-bench` always re-prefills and always generates 128 tokens; the two are different quantities.

## Decision

Record these as the first prefill/decode values for this host and stop treating the
speed columns as unmeasured. Keep `QAD-Q4_0` in service for the approval workload:
`Q4_K_M` would buy 25% prefill for a 6% decode loss, and prefill is not the bottleneck
for an 82-token prompt with a one-word answer. The build choice between `13132` and
`13171` is throughput-neutral on this host.

## Not measured

- Prompt-cache behaviour, warm single-request latency, and concurrent-slot throughput - the 2026-12-10 run covers those, not this one.
- Quant quality: no verdict accuracy comparison between `QAD-Q4_0` and `Q4_K_M`; the 25% and 6% figures are speed only.
- Prefill above 2048 tokens, decode of long answers, and any context length where the KV cache stops fitting in RAM.
- GPU, `--flash-attn`, KV-cache quantisation, thread counts other than 4, and `--cpu-mask` pinning.
- Power draw or thermal throttling under sustained load; the run is short (seconds per case) and the governor stayed `ondemand` throughout.
- Any other host: this is one i5-4570, and nothing here generalises to a different CPU or RAM generation.
