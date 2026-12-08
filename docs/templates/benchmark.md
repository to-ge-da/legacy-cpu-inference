# `<Short descriptive title>`

Copy this template to `benchmarks/YYYY-MM-DD-<slug>/README.md` and replace every backtick-wrapped angle-bracket placeholder. Add one index row to [`benchmarks/README.md`](../../benchmarks/README.md).

| Field | Value |
|---|---|
| Date | `YYYY-MM-DD` |
| Track | `llm` or `decision` |
| Host | [`<host-slug>`](../../llama/setups/README.md) |
| Engine | `llama.cpp` `llama-server` `<build>` |
| Model | `<model-file.gguf>` (`<quant>`) |
| Script | [`scripts/<runner>.py`](../../scripts/README.md) |
| Raw artifacts | `results-<label>.json` |

## Question

`<One short paragraph stating the hypothesis or operational question being measured.>`

## Fixed protocol

- **Host state:** `<CPU model, RAM config, CPU governor/driver, and any load or thermal caveat>`
- **Server flags:** `<exact llama-server flags; endpoint referenced via ${LLAMA_HOST}:${LLAMA_PORT}>`
- **Workload:** `<prompt buckets or case battery, sample size, warmup count, repetitions>`
- **Sampling / decision mode:** `<temperature, grammar/stop or /v1/systemone threshold, max_tokens>`
- **Prompt cache:** `<on or off, and why>`
- **Metrics:** `<primary metric (median + min-max/IQR, or escalate/deny rates + stability) and aggregation method>`

## Command

```bash
python3 scripts/<runner>.py   --url "${LLAMA_BASE}"   --model <alias>   --label <run-label>   --output results-<run-label>.json
```

## Results

| Run | Metric A | Metric B | Spread / Stability |
|---|---|---|---|
| `<baseline>` | `<value>` | `<value>` | `<value>` |
| `<candidate>` | `<value>` | `<value>` | `<value>` |

## Analysis

`<Facts supported by the measured numbers above. Note any protocol deviation or anomaly explicitly.>`

## Decision

`<Concrete config, flag, or architecture choice backed by the results.>`

## Not measured

`<Explicit list of what this run did not measure and does not claim.>`
