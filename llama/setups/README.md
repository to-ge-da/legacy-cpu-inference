# Tested setups

One file per host under `llama/setups/`. Start new host profiles from [`docs/templates/host-setup.md`](../../docs/templates/host-setup.md).

## Rules

- **Filename slug:** `<cpu>-<ram-size>gb.md` in lowercase kebab-case (e.g. `xeon-e5-2680v4-64gb.md`), or RAM type temporarily when total RAM is unrecorded (`i5-4570-ddr3.md`); append `-2` on collision.
- **Measured values only:** prefill and decode stay `n/a` until a record exists in [`benchmarks/`](../../benchmarks/README.md); each filled value links to its source benchmark folder.
- **Separate tracks:** keep decision-inference verdict and calibration metrics in their own section, outside the LLM prefill/decode speed table.

## Index

| Host | CPU | Flags | RAM | Models tested | Last updated | Setup |
|---|---|---|---|---|---|---|
| 2013 Haswell | Intel i5-4570 (4C/4T) | AVX2+FMA | dual-channel DDR3 | LFM3-1.7B-QAD-Q4_0.gguf; LFM3-1.7B-Q4_K_M.gguf; LFM3-1.7B-DFlash2-Q4_0.gguf; LFM2.5-1.2B-Instruct-QAD-Q4_0.gguf | 2026-12-24 | [`i5-4570-ddr3.md`](i5-4570-ddr3.md) |
