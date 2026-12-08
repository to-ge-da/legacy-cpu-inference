# Decision Models on Legacy CPUs

Guides and references for bounded classification, routing, and approval gating on older CPU hardware.

Two inference modes are in scope:

1. **Constrained generative models** — standard `/v1/chat/completions` with `temperature: 0`, stop sequences, and optional GBNF grammar to emit a single verdict token.
2. **Dedicated decision models** — native decision endpoints (such as `llama-server` `/v1/systemone`) that return a probability distribution `p(option)` over discrete choices rather than free-text generation, enabling explicit threshold calibration instead of argmax.

## Current material

- **Sampling temperature & GBNF grammar A/B (verdict stability):** [`2026-10-30-approval-verdicts`](../../benchmarks/2026-10-30-approval-verdicts/README.md)
- **Command-length escalation sweep:** [`2026-11-03-command-length-escalation`](../../benchmarks/2026-11-03-command-length-escalation/README.md)
- **Production gate vs decision model on one case set:** [`2026-12-08-approval-gate-comparison`](../../benchmarks/2026-12-08-approval-gate-comparison/README.md)
- **Threshold versus argmax:** [`threshold-versus-argmax.md`](threshold-versus-argmax.md)
- **Verdict benchmark harness:** [`scripts/bench-approval-verdicts.py`](../../scripts/bench-approval-verdicts.py)
- **Gate comparison harness:** [`scripts/bench-approval-gate.py`](../../scripts/bench-approval-gate.py)

## Planned guides

Each topic below gets its own focused file in this directory once backed by measured runs or verified endpoint specs:

| Topic | Form | Focus |
|---|---|---|
| Constrained LLM vs decision endpoints | Reference | Request/response contracts for `/v1/chat/completions` (grammar/stop) vs `/v1/systemone` |
| Prompt criteria & rule-before-model gating | Explanation | Isolating prompt sensitivity from sampling noise; putting deterministic rules ahead of model calls |
| Building a decision evaluation battery | How-to | Designing balanced allow/deny/ambiguous test suites and measuring stability cleanly |
