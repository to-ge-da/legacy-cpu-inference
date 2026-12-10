# Parallel slots for auxiliary queueing (`-np 2`)

| Field | Value |
|---|---|
| Date | `2026-12-10` |
| Track | `llm` |
| Host | [`i5-4570 DDR3`](../../llama/setups/i5-4570-ddr3.md) |
| Engine | `llama.cpp` `llama-server` `12359` (`1.0.0-dev`) |
| Model | `LFM3-1.7B-QAD-Q4_0.gguf` (`Q4_0`) |
| Script | ad-hoc `curl` probes (sanitized transcript, reproduction snippet inline) |
| Raw artifacts | `results-parallel-slots.txt` |

## Question

Two auxiliary consumers share one `llama-server` (an approval gate and a
title generator). With `-np 1` every request queues behind the full
prefill+decode of the previous one. Does `-np 2` — with `-c` doubled so
each slot keeps 8192 context — cut queueing latency without regressing
single-request latency?

## Fixed protocol

- **Host state:** Intel i5-4570 (4C/4T), dual-channel DDR3, governor `ondemand`, host idle (load ~0.25).
- **Server flags:** baseline `-a lfm-local -c 8192 -np 1 -t 4 --no-reasoning-preserve --load-mode mmap+mlock --swa-full`; candidate identical with `-c 16384 -np 2`. Endpoint referenced via `${LLAMA_BASE}`.
- **Workload:** one fixed approval-shaped prompt (~82 prompt tokens). One warmup request, then 3 reps of single-request latency and 3 volleys of 4 concurrent requests. Baseline volley was measured once (n=1; protocol deviation, noted in Analysis).
- **Sampling / decision mode:** `temperature 0`, GBNF grammar `root ::= "APPROVE" | "DENY" | "ESCALATE"`, `max_tokens 16`.
- **Prompt cache:** on — the target is steady-state queueing behaviour, matching how the consumers call the server.
- **Metrics:** single-request wall time and full-volley wall time, median + min–max over reps.

## Command

```bash
# payload: one approval-shaped completion (sanitized)
cat > probe.json <<'EOF'
{"model":"lfm-local","messages":[{"role":"system","content":"You are a shell-command approval guardian. Answer with exactly one word: APPROVE, DENY or ESCALATE."},{"role":"user","content":"Command: tar -czf ~/repo/backup.tar.gz --exclude node_modules ~/repo/\nFlag: write archive of project directory\nDecide."}],"temperature":0,"max_tokens":16,"grammar":"root ::= \"APPROVE\" | \"DENY\" | \"ESCALATE\"","chat_template_kwargs":{"enable_thinking":false}}
EOF

# single-request latency (3 reps, warm)
for i in 1 2 3; do
  curl -s -o /dev/null -w "rep$i time=%{time_total}\n" \
    -H 'Content-Type: application/json' --data-binary @probe.json "${LLAMA_BASE}/v1/chat/completions"
done

# volley of 4 concurrent requests (one line per request, wall = max)
seq 1 4 | xargs -P4 -I{} sh -c \
  'curl -s -o /dev/null -w "req{} time=%{time_total}\n" -H "Content-Type: application/json" \
   --data-binary @probe.json "'"${LLAMA_BASE}"'/v1/chat/completions"'
```

## Results

| Run | Single-request wall (median, min–max) | 4-request volley wall (median, min–max) |
|---|---|---|
| `-c 8192 -np 1` | 0.245 s (0.237–0.247) | 1.029 s (n=1) |
| `-c 16384 -np 2` | 0.252 s (0.243–0.260) | 0.897 s (0.893–0.904) |

## Analysis

- Single-request latency is unchanged within run-to-run noise (~0.25 s warm on both configs).
- The 4-deep volley wall drops from 1.029 s (`-np 1`, n=1) to 0.897 s median over 3 volleys (`-np 2`), about 13% faster. The baseline volley being a single run is a protocol deviation; its per-request sequence (0.245 / 0.517 / 0.751 / 1.029 s) still shows pure serialisation: request *n* waits behind *n−1* full completions.
- With `-np 2` the volley resolves in two waves (~0.39 s then ~0.85–0.90 s): the second request starts immediately in the free slot instead of queueing, then the remaining two start as slots free up. Two concurrent requests each slow down (~0.39 s vs 0.25 s solo) because they share the 4 threads.
- The operational win is scheduling, not raw throughput: a request arriving while at most one other is in flight no longer waits behind it. That is the shape the two auxiliary consumers produce.

## Decision

Run the server with `-c 16384 -np 2` (each slot keeps 8192 context). In `llama.cpp` `-c` is the total context divided across slots, so `-c` must grow with `-np`; on this host the doubled KV cache is small next to the ~1 GB model and observed free RAM. The in-service unit is installed by [`scripts/llama.sh`](../../scripts/llama.sh) `service`, which records these flags in the unit's `ExecStart=`.

## Not measured

- Prefill/decode throughput in tok/s (the setup table keeps `n/a` until a speed record exists).
- Concurrency depth beyond 4 requests; saturation point of 2 slots.
- Cold-cache volleys (first request after restart) and cross-slot prompt-cache behaviour.
- Decision-verdict stability under concurrency.
- Quantified RAM headroom at `-c 16384`.
