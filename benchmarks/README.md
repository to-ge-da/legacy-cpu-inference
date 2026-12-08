# Benchmarks

Fixed-protocol measurement records for this repo. Each run is one folder with a
`README.md` (protocol, exact command, results summary) and the raw JSON outputs.
See [`AGENTS.md`](../AGENTS.md) for the contract.

| Date | What was tested | Host | Model | Result | Folder |
|------|-----------------|------|-------|--------|--------|
| 2026-10-13 | CPU governor A/B (ondemand vs performance) prefill latency | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf | No measurable difference; keep ondemand | [2026-10-13-governor-ab](2026-10-13-governor-ab/) |
| 2026-10-30 | Smart-approval verdict stability (temperature 0 vs 0.3, grammar on/off) | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf | Temperature 0.3 destabilises 3 cases and doubles escalations; grammar irrelevant; set temperature 0 | [2026-10-30-approval-verdicts](2026-10-30-approval-verdicts/) |
| 2026-11-03 | Smart-approval escalation by command length (benign heredoc sweep) | [i5-4570 DDR3](../llama/setups/i5-4570-ddr3.md) | LFM3-1.7B-QAD-Q4_0.gguf | Verdict flips approve->escalate between 1422 and 1742 chars on identical intent; a smart_policy rule flips both sizes back | [2026-11-03-command-length-escalation](2026-11-03-command-length-escalation/) |
