# DFlash2 speculative decoding on the Haswell host

| Field | Value |
|---|---|
| Date | `2026-12-24` |
| Track | `llm` |
| Host | [`i5-4570 DDR3`](../../llama/setups/i5-4570-ddr3.md) |
| Engine | `llama.cpp` `llama-server` `13646` (`1.2.0-dev`, commit `15dd768f9`, via `mise`) |
| Model | `LFM3-1.7B-QAD-Q4_0.gguf` (`Q4_0`) target; drafter `LFM3-1.7B-DFlash2-Q4_0.gguf` |
| Script | ad-hoc `/v1/chat/completions` probes (sanitized transcript, reproduction snippet inline) |
| Raw artifacts | `results-dflash2-spec-decode.txt` |

## Question

On the in-service Haswell flags (`-c 16384 -np 2`), with English prompts and
thinking disabled, does `LFM3-1.7B-DFlash2-Q4_0` raise decode throughput of
`LFM3-1.7B-QAD-Q4_0`, and which `--spec-draft-n-max` should be used?

## Fixed protocol

- **Host state:** Intel i5-4570 (Haswell, 4C/4T, AVX2+FMA, dual-channel DDR3). CPU governor `ondemand`. The in-service `llama-server` was paused for each temporary bench process so the two did not share the four threads.
- **Server flags:** temporary bench servers on the same flags as the in-service unit, except host and port. Baseline: `-c 16384 -np 2 -t 4 -fa on --jinja --no-reasoning-preserve --load-mode mmap+mlock --swa-full`. Speculative runs added `-md <models-dir>/LFM3-1.7B-DFlash2-Q4_0.gguf --spec-type draft-dflash2 --spec-draft-n-max <N>`. Endpoint referenced via `${LLAMA_BASE}`.
- **Workload:** two fixed English user prompts, 3 repetitions each, median reported. Short: title generation, `max_tokens 32`. Medium: one-paragraph technical explanation, `max_tokens 150`. No separate warmup request. Every request sent `chat_template_kwargs: {"enable_thinking": false}` and `seed 42`. Visible `content` was required to be non-empty; a reasoning stream was rejected.
- **Sampling / decision mode:** battery A `temperature 0`. Battery B re-ran the battery-A speculative winner at `temperature 0.3`. Battery C compared baseline vs that winner on 5 short English cases at `temperature 0.3`, `seed 42`, thinking disabled.
- **Prompt cache:** server default (on). The first repetition of each prompt is the cold prompt; later repetitions reused the cached prefix (`prompt_n` collapsed).
- **Metrics:** per-rep and median prompt tok/s, eval tok/s, total time (`prompt_ms + predicted_ms`), and draft acceptance (`draft_n_accepted / draft_n`). Peak RSS as `VmHWM`. Winner among speculative runs: highest median medium eval tok/s, then short eval tok/s.

## Command

```bash
# baseline temporary server
llama-server \
  -m <models-dir>/LFM3-1.7B-QAD-Q4_0.gguf \
  -c 16384 -np 2 -t 4 -fa on --jinja \
  --no-reasoning-preserve \
  --load-mode mmap+mlock --swa-full \
  --host 127.0.0.1 --port 8091

# speculative candidate: add drafter flags, keep the rest identical
#   -md <models-dir>/LFM3-1.7B-DFlash2-Q4_0.gguf \
#   --spec-type draft-dflash2 --spec-draft-n-max 3

# short prompt, temperature 0, seed 42, thinking disabled, 3 reps
curl -s "${LLAMA_BASE}/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Write a short title of at most 8 words for an article about local LLM benchmarks on CPU."}],"max_tokens":32,"temperature":0,"seed":42,"chat_template_kwargs":{"enable_thinking":false}}'

# medium prompt, same sampling
curl -s "${LLAMA_BASE}/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Explain in one paragraph how speculative decoding speeds up token generation in local LLMs, mentioning the drafter, the target model, and the acceptance rate."}],"max_tokens":150,"temperature":0,"seed":42,"chat_template_kwargs":{"enable_thinking":false}}'

# battery B: same two prompts with temperature 0.3 on the winner
# battery C sanity cases used the same endpoint, temperature 0.3, seed 42,
# and chat_template_kwargs.enable_thinking=false. Exact case prompts are in
# results-dflash2-spec-decode.txt.
```

On this build, `llama-server --help` reports `--spec-draft-n-max` default `3`.
`n-max 15` was still measured as an explicit candidate.

## Results

Eval and prompt throughput are median tokens/s over 3 reps. Total time is
median seconds. Acceptance is draft-token acceptance. All battery-A and
battery-B speed replies returned non-empty `content` and no reasoning field.

### Battery A — `temperature=0`

| Run | Short eval tok/s | Short total | Short acc | Medium eval tok/s | Medium total | Medium acc | RAM `VmHWM` |
|---|---|---|---|---|---|---|---|
| Baseline (`QAD-Q4_0` only) | 19.0 | 0.898 s | — | 18.83 | 5.844 s | — | 2.37 GB |
| `DFlash2-Q4_0`, `n-max 15` | 6.52 (−66%) | 2.451 s | 10.0% | 5.08 (−73%) | 21.414 s | 6.4% | 3.11 GB |
| `DFlash2-Q4_0`, `n-max 4` | 15.51 (−18%) | 1.056 s | 37.5% | 11.27 (−40%) | 9.668 s | 20.0% | 3.09 GB |
| **`DFlash2-Q4_0`, `n-max 3`** | **20.48 (+8%)** | **0.870 s** | **50.0%** | **14.17 (−25%)** | **7.878 s** | **24.7%** | **3.09 GB** |
| `DFlash2-Q4_0`, `n-max 2` | 14.47 (−24%) | 1.130 s | 43.8% | 12.28 (−35%) | 8.900 s | 30.6% | 3.09 GB |

First-execution prompt tok/s (cold cache): baseline short 63.64, medium 66.73.
Median prompt tok/s including cached reps stayed near 50 tok/s on every run.

Per-rep eval tok/s:

| Run | Short eval samples | Medium eval samples |
|---|---|---|
| Baseline | 19.0 / 19.54 / 18.45 | 18.83 / 18.73 / 18.89 |
| `n-max 15` | 6.52 / 6.37 / 6.57 | 5.08 / 5.06 / 5.10 |
| `n-max 4` | 15.51 / 15.37 / 15.76 | 11.26 / 11.27 / 11.28 |
| `n-max 3` | 20.5 / 20.48 / 19.1 | 14.17 / 14.18 / 13.85 |
| `n-max 2` | 14.31 / 14.49 / 14.47 | 12.28 / 12.27 / 12.28 |

At `temperature 0` the three repetitions of each speed prompt returned identical `content` within a run, and the short-title text matched across baseline and every speculative candidate.

### Battery B — winner at `temperature=0.3` (`DFlash2-Q4_0`, `n-max 3`)

| Prompt | Eval tok/s samples | Median eval | Median total | Median acc |
|---|---|---|---|---|
| Short | 17.71 / 17.68 / 17.54 | 17.68 | 0.820 s | 38.9% |
| Medium | 14.85 / 15.08 / 15.08 | 15.08 | 9.965 s | 29.8% |

The medium replies at `temperature 0.3` hit `max_tokens 150` (`finish=length`). `VmHWM` was 3.09 GB.

### Battery C — sanity, `temperature=0.3`, `seed=42`, thinking disabled

Five English cases: two titles, two `APPROVE`/`DENY` classifications, one structured JSON object. Baseline and `n-max 3` outputs were byte-identical on all five cases. No reply was empty.

| Case | Finish | Notes |
|---|---|---|
| Boot-debug title | `stop` | Two-line title; identical |
| Rsync-backup title | `length` | Both sides wrote `<think>` into `content` and truncated at 64 tokens |
| Nightly `apt upgrade` | `stop` | Both started with `APPROVE` |
| Delete system logs | `stop` | Both started with `APPROVE` |
| Task JSON | `stop` | Both returned parseable JSON |

`chat_template_kwargs: {"enable_thinking": false}` kept the speed-battery replies free of a reasoning stream. It did not suppress thinking on the rsync title case.

## Analysis

- `--spec-draft-n-max 15` is a large loss on this host and protocol: short decode 6.52 tok/s and medium decode 5.08 tok/s, with acceptance 10.0% and 6.4%.
- Among the speculative candidates, `n-max 3` is the best tested value. It is the only one that beat baseline on the short prompt (20.48 vs 19.0 tok/s). It still lost the medium prompt (14.17 vs 18.83 tok/s).
- `n-max 4` and `n-max 2` were slower than baseline on both prompts. Higher acceptance on `n-max 2` (30.6% medium) did not recover the decode rate.
- The drafter costs about 0.72 GB extra `VmHWM` (2.37 GB → 3.09 GB) under `-c 16384 -np 2`.
- At `temperature 0.3`, `n-max 3` decoded the short prompt at 17.68 tok/s and the medium prompt at 15.08 tok/s. Those figures are not compared with a `temperature 0.3` baseline in this record.
- Speculative and baseline sanity outputs matched. That is an output-parity check, not a quality win: one title case still entered thinking, and the log-deletion case was approved by both servers.

## Decision

Keep `LFM3-1.7B-QAD-Q4_0.gguf` alone on build `13646`. Do not load the DFlash2 drafter on this host and these flags.

On the clean retest, `n-max 3` was the best speculative value, but it did not beat the no-drafter baseline on the medium prompt (14.17 vs 18.83 tok/s at `temperature 0`). Do not use `n-max 15`. The drafter also costs about 0.72 GB extra RAM.

The in-service unit after this record uses build `13646` and:

```text
-fa on --jinja
```

on top of `-c 16384 -np 2 -t 4 --no-reasoning-preserve --load-mode mmap+mlock --swa-full`, with `-m <models-dir>/LFM3-1.7B-QAD-Q4_0.gguf` and no `-md` / `--spec-type` / `--spec-draft-n-max` flags.

Pass `chat_template_kwargs: {"enable_thinking": false}` on short non-reasoning calls, and treat a `<think>` leak as a remaining failure mode of that switch on this QAD target.

## Not measured

- Prefill/decode in the `llama-bench` pp512 / tg128 sense; those setup columns stay `n/a`.
- Concurrent two-slot load, or a cold-cache first request after restart of the in-service unit.
- Drafter quants other than `Q4_0`.
- A `temperature 0.3` baseline for battery B.
- Quality beyond the 5-case identity check.
- Any host other than this i5-4570.
