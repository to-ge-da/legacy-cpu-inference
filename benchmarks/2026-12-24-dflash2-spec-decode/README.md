# DFlash2 speculative decoding on the Haswell host

| Field | Value |
|---|---|
| Date | `2026-12-24` |
| Track | `llm` |
| Host | [`i5-4570 DDR3`](../../llama/setups/i5-4570-ddr3.md) |
| Engine | `llama.cpp` `llama-server` `13132` (`1.1.1-dev`, via `mise`) |
| Model | `LFM3-1.7B-QAD-Q4_0.gguf` (`Q4_0`) target; drafters `LFM3-1.7B-DFlash2-Q4_K_M.gguf` (~197 MiB) and `LFM3-1.7B-DFlash2-Q4_0.gguf` (~222 MiB) from `LiquidAI/LFM3-1.7B-DFlash2-GGUF` |
| Script | ad-hoc `/v1/chat/completions` probes (sanitized transcript, reproduction snippet inline) |
| Raw artifacts | `results-dflash2-spec-decode.txt` |

## Question

Does DFlash2 speculative decoding raise decode throughput of the in-service
`LFM3-1.7B-QAD-Q4_0` target on this 4C/4T Haswell host, and which drafter
quant plus `--spec-draft-n-max` should be used? The `llama.cpp` default
`n-max 15` is the first candidate; shorter drafts are tested only after that
default is measured.

## Fixed protocol

- **Host state:** Intel i5-4570 (Haswell, 4C/4T, AVX2+FMA, dual-channel DDR3). The in-service `llama-server` was paused for each temporary bench process so the two did not share the four threads. Governor was not recorded in the retained transcript.
- **Server flags:** temporary bench servers, not the in-service unit. Baseline: `-c 8192 -np 1 -t 4 --no-reasoning-preserve --load-mode mmap+mlock --swa-full -fa on --jinja`. Speculative runs added `-md <models-dir>/<drafter>.gguf --spec-type draft-dflash2 --spec-draft-n-max <N>`. `-np 1` kept the full 8192 context on one slot; the in-service unit uses `-c 16384 -np 2` and was not the process under measurement. Endpoint referenced via `${LLAMA_BASE}`.
- **Workload:** two fixed user prompts, 3 repetitions each, median reported. Short: title-style generation, `max_tokens 32`. Medium: one-paragraph explanation, `max_tokens 150`. No separate warmup request.
- **Sampling / decision mode:** speed battery `temperature 0`, `seed 42`. Follow-up on the winning drafter: `temperature 0.1` and `temperature 0.3`, same seed. The speed battery did **not** pass `chat_template_kwargs`. Later inspection found that without `{"enable_thinking": false}` this QAD target stays in reasoning until `max_tokens`, so `predicted_n` hit 32 and 150 and the tok/s figures are decode rates of that capped reasoning stream, not of visible `content`.
- **Prompt cache:** server default (on). Prompt tok/s below is the first execution of each prompt; later repetitions reused the cached prefix (`prompt_n` collapsed).
- **Metrics:** median eval tok/s and median total time (`prompt_ms + predicted_ms`) over 3 reps; draft acceptance from the server log; peak RSS as `VmHWM`. Full per-rep JSON was not retained in this repository; min-max is recorded only where the session transcript kept the three eval samples.

## Command

```bash
# baseline temporary server
llama-server \
  -m <models-dir>/LFM3-1.7B-QAD-Q4_0.gguf \
  -c 8192 -np 1 -t 4 \
  --host 127.0.0.1 --port 8091 \
  --no-reasoning-preserve \
  --load-mode mmap+mlock --swa-full \
  -fa on --jinja

# speculative candidate: add drafter flags, keep the rest identical
#   -md <models-dir>/LFM3-1.7B-DFlash2-Q4_0.gguf \
#   --spec-type draft-dflash2 --spec-draft-n-max 3

# short prompt, temperature 0, seed 42, 3 reps
curl -s "${LLAMA_BASE}/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Gere um titulo curto (ate 8 palavras) para um artigo sobre benchmarks de LLMs locais em CPU."}],"max_tokens":32,"temperature":0,"seed":42}'

# medium prompt, same sampling
curl -s "${LLAMA_BASE}/v1/chat/completions" \
  -H 'Content-Type: application/json' \
  -d '{"messages":[{"role":"user","content":"Explique em um paragrafo como speculative decoding acelera a geracao de tokens em LLMs locais, citando drafter, target e taxa de aceitacao."}],"max_tokens":150,"temperature":0,"seed":42}'
```

Sanity cases later repeated the comparison at `temperature 0.3`, `seed 42`, with `"chat_template_kwargs": {"enable_thinking": false}`.

## Results

Eval throughput is median tokens/s over 3 reps. Total time is median seconds.
Prompt tok/s is the first execution. Acceptance is draft-token acceptance.

### `temperature=0`

| Run | Short eval tok/s | Short total | Short acc | Medium eval tok/s | Medium total | Medium acc | RAM `VmHWM` |
|---|---|---|---|---|---|---|---|
| Baseline (`QAD-Q4_0` only) | 19.0 | 1.73 s | — | 18.9 | 8.0 s | — | 2.13 GB |
| `DFlash2-Q4_K_M`, `n-max 15` | 23.7 (+25%) | 1.39 s | 65.9% | 11.5 (−39%) | 13.1 s | 23.7% | 2.70 GB |
| `DFlash2-Q4_K_M`, `n-max 6` | 21.95 (+15%) | 1.50 s | 70.6% | 16.19 (−14%) | 9.39 s | 44.4% | 2.68 GB |
| `DFlash2-Q4_0`, `n-max 6` | 21.81 (+15%) | 1.53 s | 70.6% | 17.07 (−10%) | 8.81 s | 48.2% | 2.72 GB |
| `DFlash2-Q4_0`, `n-max 4` | 24.63 (+30%) | 1.38 s | 76.7% | 19.65 (+4%) | 7.70 s | 54.6% | 2.71 GB |
| **`DFlash2-Q4_0`, `n-max 3`** | **30.32 (+60%)** | **1.11 s** | **100%** | **20.78 (+10%)** | **7.28 s** | **55.8%** | **2.71 GB** |
| `DFlash2-Q4_0`, `n-max 2` | 21.68 | 1.51 s | 95.2% | 17.64 | 8.73 s | 68.0% | 2.71 GB |

Baseline prompt tok/s (first execution): short 67.5, medium 69.1.

Where the three eval samples were retained:

| Run | Short eval samples | Medium eval samples |
|---|---|---|
| `DFlash2-Q4_K_M`, `n-max 6` | 21.88 / 21.95 / 22.0 | 16.19 / 16.19 / 16.0 |
| `DFlash2-Q4_0`, `n-max 6` | 21.43 / 21.81 / 21.87 | 17.01 / 17.07 / 17.11 |
| `DFlash2-Q4_0`, `n-max 3` | 30.2–30.8 (median 30.32) | 20.7–20.8 (median 20.78) |
| `DFlash2-Q4_0`, `n-max 2` | 21.49 / 21.68 / 21.76 | n/a |

### Winning drafter, non-greedy sampling (`DFlash2-Q4_0`, `n-max 3`)

| Sampling | Short eval tok/s | Short total | Medium eval tok/s | Medium total |
|---|---|---|---|---|
| `temperature=0.1` | 27.3 | 1.22 s | 19.5 | 7.77 s |
| `temperature=0.3` | 27.5 (+45% vs baseline `t=0`) | 1.21 s | 20.5 (+8%) | 7.38 s |

At `temperature=0.3`, draft acceptance was 81.5% on the short prompt and 53.2% on the medium prompt.

Sanity (5 cases, `temperature=0.3`, `seed=42`, `enable_thinking: false`; titles, short classification, structured JSON): speculative and baseline outputs were byte-identical (`diff` empty).

## Analysis

- `--spec-draft-n-max` is not monotonic on this host. The default `15` helps the short prompt (+25%) and collapses the medium prompt (−39%, acceptance 23.7%). `3` is the best tested value: +60% short and +10% medium at `temperature=0`, and +45% / +8% at `temperature=0.3`. `2` falls back on both prompts.
- At the same `n-max 6`, `DFlash2-Q4_0` beats `DFlash2-Q4_K_M` on the medium prompt (17.07 vs 16.19 tok/s) despite the slightly larger file. The AVX2 path favours `Q4_0` here. The drafter costs about 580 MB extra `VmHWM` (2.13 GB → 2.71 GB).
- Prompt processing on the first execution stays near the baseline (short first-exec prompt rates on speculative runs stayed in the low 60s tok/s). The gain is decode, not prefill.
- The speed battery measured a reasoning-capped stream. That does not change the ranking of the tok/s numbers, but it does mean those runs are not a content-quality check. The later 5-case sanity battery, with thinking disabled, is the output check: byte-identical to baseline.
- `LFM3-1.7B-QAD` enables thinking by default. Short calls with a low `max_tokens` and no `chat_template_kwargs: {"enable_thinking": false}` (or server `--reasoning-budget 0`) can return empty `content` with `finish=length`. That behaviour showed up on both baseline and speculative servers.

## Decision

On this host, use `LFM3-1.7B-DFlash2-Q4_0.gguf` with `--spec-type draft-dflash2 --spec-draft-n-max 3`, plus `-fa on --jinja`, on top of the existing target flags. Keep `Q4_0` rather than `Q4_K_M` for the drafter. Do not use the `llama.cpp` default `n-max 15` on this CPU. Pass `chat_template_kwargs: {"enable_thinking": false}` on short non-reasoning calls.

Recommended addition to the `llama-server` command:

```text
-md <models-dir>/LFM3-1.7B-DFlash2-Q4_0.gguf --spec-type draft-dflash2 --spec-draft-n-max 3 -fa on --jinja
```

The throughput numbers above were measured on temporary `-c 8192 -np 1` servers. They are not a re-measurement of the in-service `-c 16384 -np 2` unit.

## Not measured

- Prefill/decode in the `llama-bench` pp512 / tg128 sense; those setup columns stay `n/a` until that separate record exists.
- Speculative throughput on the in-service `-c 16384 -np 2` flags, concurrent slots, or cold-cache first request after restart.
- Spread for every cell: full per-rep JSON was not retained; min-max is listed only where the three eval samples survived in the transcript.
- Drafter quants other than `Q4_K_M` and `Q4_0` (`Q8_0`, `BF16`) and any `DSpark` drafter.
- Quality beyond the 5-case byte-identity check at `temperature=0.3`.
- Any host other than this i5-4570.
