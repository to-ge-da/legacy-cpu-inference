# legacy-cpu-inference

Measured LLM generation and decision inference on older CPUs — reproducible `llama.cpp` setups, fixed-protocol benchmarks, and tooling.

## What is here

| Area | Contents |
|---|---|
| [`docs/`](docs/README.md) | Guides for [LLM generation](docs/llm/README.md) and [decision models](docs/decision-models/README.md), plus document [templates](docs/templates/benchmark.md) |
| [`llama/`](llama/README.md) | `llama.cpp` CPU install notes, binaries, flags, and [tested host setups](llama/setups/README.md) |
| [`benchmarks/`](benchmarks/README.md) | Fixed-protocol latency and verdict benchmark records with raw outputs |
| [`scripts/`](scripts/README.md) | Host check, governor tuning, and benchmark runner scripts |

## Scripts

All executable scripts live in [`scripts/`](scripts/README.md).

| Script | Description |
|---|---|
| [`llama.sh`](scripts/llama.sh) | Check host, install `llama.cpp`, download GGUF models |
| [`llama-governor.sh`](scripts/llama-governor.sh) | Switch the CPU governor and report clocks |
| [`bench-prefill.py`](scripts/bench-prefill.py) | Measure prefill latency against a `llama.cpp` server |
| [`bench-approval-verdicts.py`](scripts/bench-approval-verdicts.py) | Measure smart-approval verdict stability against a `llama.cpp` server |

## License

[MIT](LICENSE)
