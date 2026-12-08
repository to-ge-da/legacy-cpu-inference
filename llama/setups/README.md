# Tested setups

One file per host in `llama/setups/`. Prefill and decode stay `n/a` until a record exists in [`benchmarks/`](../../benchmarks/); each filled value links to its source benchmark file.

| Host | CPU | Flags | RAM | Models tested | Last updated | Setup |
|------|-----|-------|-----|---------------|--------------|-------|
| 2013 Haswell | Intel i5-4570 (4C/4T) | AVX2+FMA | dual-channel DDR3 | LFM3-1.7B-QAD-Q4_0.gguf; LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf | 2026-10-30 | [`i5-4570-ddr3.md`](i5-4570-ddr3.md) |
