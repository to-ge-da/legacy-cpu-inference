# Host: `<Era / Microarchitecture>` (`<CPU model>`, `<C>C/<T>T`, `<SIMD flags>`, `<RAM size & config>`)

Copy this template to `llama/setups/<cpu>-<ram-size>gb.md` (lowercase kebab-case) and add one row to [`llama/setups/README.md`](../../llama/setups/README.md). Values come from recorded runs in [`benchmarks/`](../../benchmarks/README.md) only; keep unmeasured cells as `n/a`.

## Hardware

| Component | Spec |
|---|---|
| CPU | `<model, cores/threads, base/boost clock>` |
| SIMD flags | `<e.g. AVX2, FMA, F16C>` |
| RAM | `<total size, channels, DDR generation & speed>` |
| Storage | `<NVMe / SATA SSD / HDD>` |
| GPU | `<none or discrete/iGPU model>` |
| OS & governor | `<distro/kernel, cpufreq driver, default governor>` |

## LLM generation

| Model | Quant | llama.cpp build | Flags | Prefill | Decode | Date |
|---|---|---|---|---|---|---|
| `<model.gguf>` | `<quant>` | `<build>` | `<llama-server flags>` | `n/a` | `n/a` | `YYYY-MM-DD` |

## Decision inference

Keep classification, verdict, and threshold runs separate from speed rows above.

| Model | Quant | Mode / endpoint | Summary | Benchmark | Date |
|---|---|---|---|---|---|
| `<model.gguf>` | `<quant>` | `<e.g. /v1/chat/completions temp=0+grammar or /v1/systemone>` | `<measured rates / stability>` | `<link to benchmarks/YYYY-MM-DD-slug/>` | `YYYY-MM-DD` |

## Notes

`<Known thermal, memory-bandwidth, or build-floor constraints on this hardware.>`
