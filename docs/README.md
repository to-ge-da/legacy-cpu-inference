# Documentation

Guides, references, and document templates for running modern models on older CPUs.

## Tracks

| Track | Scope | Entry point |
|---|---|---|
| **LLM generation** | Generative inference with `llama.cpp` on legacy CPUs (flags, quantisation, prefill/decode, governors) | [`docs/llm/README.md`](llm/README.md) |
| **Decision models** | Bounded classification and gating (constrained generation vs native `/v1/systemone` endpoints, thresholds, batteries) | [`docs/decision-models/README.md`](decision-models/README.md) |

## Related sections

- **Runtime install & model downloads:** [`llama/README.md`](../llama/README.md)
- **Tested host profiles:** [`llama/setups/README.md`](../llama/setups/README.md)
- **Measurement records:** [`benchmarks/README.md`](../benchmarks/README.md)
- **CLI scripts & contract:** [`scripts/README.md`](../scripts/README.md)

## Templates

- **Benchmark record:** [`docs/templates/benchmark.md`](templates/benchmark.md)
- **Host setup profile:** [`docs/templates/host-setup.md`](templates/host-setup.md)

## Writing rules

- **One file, one form:** write each guide as a **how-to** (steps to achieve a task), a **reference** (flags, endpoints, schemas), or an **explanation** (why a bottleneck or trade-off behaves as it does). Avoid mixing all three in one page.
- **Index pages only link:** `README.md` files orient the reader and link to guides, setups, and benchmarks.
- **Ground claims in measurements:** link every performance or accuracy number to its dated folder under [`benchmarks/`](../benchmarks/README.md). Mark unmeasured paths clearly as unmeasured.
