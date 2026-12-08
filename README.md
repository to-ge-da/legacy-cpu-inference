# legacy-cpu-inference

llama.cpp recipes, configs, and scripts, and a record of models that run on older hardware.

## Scripts

All scripts live in [`scripts/`](scripts/).

| Script | Description |
|--------|-------------|
| [`llama.sh`](scripts/llama.sh) | Check host, install llama.cpp, download GGUF models. |
| [`llama-governor.sh`](scripts/llama-governor.sh) | Switch the CPU governor and report clocks. |
| [`bench-prefill.py`](scripts/bench-prefill.py) | Measure prefill latency against a llama.cpp server. |
| [`bench-approval-verdicts.py`](scripts/bench-approval-verdicts.py) | Measure smart-approval verdict stability against a llama.cpp server. |

Install notes: [`llama/README.md`](llama/README.md).

Benchmark records (fixed protocols and measured rows) live under [`benchmarks/`](benchmarks/).

Tested setups, one file per host with an index table, live under [`llama/setups/`](llama/setups/).
