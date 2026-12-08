# Governor A/B: ondemand → performance (CPU prefill latency)

Date: 2026-10-13.
Issue: #1. Script: [`scripts/llama-governor.sh`](../../scripts/llama-governor.sh).
Client used for the recorded runs: `generate_and_run.py` (since moved to
[`scripts/bench-prefill.py`](../../scripts/bench-prefill.py)).

Model-agnostic protocol: the model (+ quant) is a parameter of each run.
Record the model used in the Results table; do not bake a single model into
the protocol itself.

## Fixed protocol

- **Host class:** Haswell i5-4570 (4C/4T, AVX2+FMA), dual-channel DDR3, governor
  per run (`ondemand` baseline, `performance` candidate), `intel_cpufreq` driver.
  Setup summary: [`llama/setups/i5-4570-ddr3.md`](../../llama/setups/i5-4570-ddr3.md).
- **Engine:** llama.cpp `llama-server` 0.6.0-dev (build 11558), OpenAI-compatible
  endpoint at `${LLAMA_HOST}:${LLAMA_PORT}` (values live outside the repo).
- **Model (parameter):** GGUF Instruct quant under test, with fixed server flags
  `-c 8192 -np 1 -t 4 --load-mode mmap+mlock`. Server process untouched between
  the two runs. Example used for the first fill-in:
  `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` (served under the alias `lfm-local`).
- **Workload:** 22 sequential `POST /v1/chat/completions` calls per run — two
  prompt-size buckets, 11 calls per bucket: the first call of each bucket is a
  warmup and is excluded from the numbers, leaving **10 measured calls per
  bucket**. `max_tokens: 4`, `temperature: 0` (deterministic):
  - short prompts ~55 tokens (measured: 55);
  - long prompts ~658 tokens (measured: 659).
- **Prompt-cache rule:** prompts must be distinct within a run AND across runs
  (or send `cache_prompt: false`). A cached prefill is not a prefill
  measurement — see the discarded first baseline attempt below.
- **Measurement:** wall time per call from client side; per bucket, report the
  median of the 10 measured calls plus min–max and IQR as spread evidence.
  IQR uses Python `statistics.quantiles` (exclusive method). Per-call raw times
  are committed as [`results-ondemand.json`](results-ondemand.json) and
  [`results-performance.json`](results-performance.json).
- **Procedure:**
  1. `llama-governor.sh report` (clock floors) + governor `status` → baseline row.
  2. Run the workload → `ondemand` row.
  3. `llama-governor.sh apply performance` (requires root).
  4. `llama-governor.sh report` → candidate row.
  5. Same workload → `performance` row.
  6. `llama-governor.sh revert` when done.

  Record the actual order in the Results section; the steps above are the
  nominal order, not a requirement.
- **No number without this protocol.** Decode is DDR3-bandwidth-bound and is not
  expected to move; only prefill (compute-bound) can improve.

## Command that produced these results

The recorded JSONs were produced with the old in-folder client
`benchmarks/2026-10-13-governor-ab/generate_and_run.py` (removed in favor of
[`scripts/bench-prefill.py`](../../scripts/bench-prefill.py)). That client did
**not** send a `cache_prompt` field (server prompt cache stayed on); freshness
came from unused `START_N` ranges. Progress and JSON both went to stdout; the
JSON object was captured from that stream and a few keys were adjusted by hand
before commit. From the repo root, with `${LLAMA_BASE}` set to
`http://${LLAMA_HOST}:${LLAMA_PORT}` (values live outside the repo). Candidate
first (`performance`, `START_N=300`), then baseline (`ondemand`, `START_N=400`):

```bash
LLAMA_BASE="${LLAMA_BASE}" MODEL=lfm-local START_N=300 GOV=performance \
  python3 benchmarks/2026-10-13-governor-ab/generate_and_run.py \
  > /tmp/results-performance.stdout
# JSON object extracted from that stdout capture into results-performance.json

LLAMA_BASE="${LLAMA_BASE}" MODEL=lfm-local START_N=400 GOV=ondemand \
  python3 benchmarks/2026-10-13-governor-ab/generate_and_run.py \
  > /tmp/results-ondemand.stdout
# JSON object extracted from that stdout capture into results-ondemand.json
```

### Equivalent command with the current script

Same workload shape with [`scripts/bench-prefill.py`](../../scripts/bench-prefill.py).
`--no-cache-prompt` is explicit (safer than relying on fresh indices alone);
`--label` replaces the old `GOV` env; progress goes to stderr so stdout /
`--output` is clean JSON. Write reruns under `/tmp/` so committed results
are not overwritten. New runs emit a top-level `label` field; these committed
JSON files still use `governor` from the old client.

```bash
python3 scripts/bench-prefill.py \
  --url "${LLAMA_BASE}" \
  --model lfm-local \
  --calls 10 \
  --warmup 1 \
  --start-index 300 \
  --output /tmp/results-performance-rerun.json \
  --no-cache-prompt \
  --label performance \
  --short-filler 1 \
  --long-points 27 \
  --max-tokens 4

python3 scripts/bench-prefill.py \
  --url "${LLAMA_BASE}" \
  --model lfm-local \
  --calls 10 \
  --warmup 1 \
  --start-index 400 \
  --output /tmp/results-ondemand-rerun.json \
  --no-cache-prompt \
  --label ondemand \
  --short-filler 1 \
  --long-points 27 \
  --max-tokens 4
```

## Results

| Run | Governor | Model | Short median | Long median |
|-----|----------|-------|--------------|-------------|
| baseline | ondemand | `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` | 638 ms | 6.401 s |
| candidate | performance | `LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf` | 641 ms | 6.402 s |

Spread, n=10 measured calls per bucket, client-side wall time in ms
(raw per-call times in the JSON files above):

| Run | Bucket | Median | Min–max | IQR |
|-----|--------|--------|---------|-----|
| baseline | short | 638.0 | 633.8 – 658.9 | 635.2 – 647.9 |
| baseline | long | 6400.9 | 6383.1 – 6433.5 | 6389.5 – 6410.3 |
| candidate | short | 641.1 | 633.9 – 663.1 | 638.2 – 656.0 |
| candidate | long | 6401.6 | 6378.7 – 6415.9 | 6386.3 – 6409.6 |

Result (2026-10-13): the two runs' ranges overlap completely in both buckets —
long medians differ by 0.7 ms, short medians by 3.2 ms (~0.5 %) — i.e. the
governor made no measurable difference; the gap is within run-to-run noise.
Prefill is compute-bound and sustained, so `ondemand` already reaches the
maximum clock during the run; the idle clock floor is expected to differ
(the baseline `report` was not captured).
Decision: keep `ondemand`; `performance` adds idle power for no latency gain.

Run order and prompt cache: the candidate (`performance`) row was recorded
first, the recorded baseline (`ondemand`) row second, after `revert` — the
reverse of the nominal procedure. A first baseline attempt reusing the
candidate's prompts (n=300..310) was discarded: the server returned cached
prompt states (175 ms for a 659-token prompt), which is not a prefill
measurement. The recorded baseline used fresh prompts never sent before
(n=400..410), satisfying the prompt-cache rule above.

Clock snapshots:

- Candidate (procedure step 4, `performance`): governor `performance` on
  cpu0–3, driver `intel_cpufreq`, per-CPU clocks 3.19 / 3.25 / 3.35 / 3.19 GHz,
  hardware range 0.80–3.60 GHz.
- Baseline (procedure step 1, `ondemand`): only `status` was captured at run
  time (governor `ondemand` on cpu0–3, driver `intel_cpufreq`); the per-CPU
  clock floor was not recorded. Recorded here as a protocol-compliance gap.

Revert: procedure step 6 executed after the candidate run; `status` afterwards
shows `ondemand` on cpu0–3 (driver `intel_cpufreq`), matching the pre-run
state.

Delta and decision recorded above; agent rules for new benchmarks live in
[`AGENTS.md`](../../AGENTS.md). The repo index is [`README.md`](../../README.md);
this folder is listed from [`benchmarks/README.md`](../README.md).
