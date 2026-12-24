# LLM Generation on Legacy CPUs

Guides and references for generative text inference (`POST /v1/chat/completions`) on older x86_64 and ARM CPUs.

## Current material

- **Runtime install, host check, and GGUF downloads:** [`llama/README.md`](../../llama/README.md)
- **Tested host profiles:** [`llama/setups/README.md`](../../llama/setups/README.md)
- **CPU governor A/B (prefill latency):** [`2026-10-13-governor-ab`](../../benchmarks/2026-10-13-governor-ab/README.md)
- **DFlash2 speculative decoding on the Haswell host (build 13646, production flags):** [`2026-12-24-dflash2-spec-decode`](../../benchmarks/2026-12-24-dflash2-spec-decode/README.md)

## Planned guides

Each topic below gets its own focused file in this directory once backed by measured data or verified flags:

| Topic | Form | Focus |
|---|---|---|
| Server flags & memory layout | Reference / How-to | `-t`, `-c`, `-np`, `--load-mode mmap+mlock`, KV cache sizing on constrained RAM |
| Quantisation on legacy SIMD | Explanation | `Q4_0`, `Q4_K_M`, `Q8_0` trade-offs on AVX2/FMA vs pre-AVX2 CPUs |
| Prefill vs decode bottlenecks | Explanation | Compute-bound prefill vs DDR3/DDR4 memory-bandwidth-bound decode, prompt-cache effects |
| Frequency governors & thermals | Explanation | Why `ondemand` vs `performance` behaves as measured under sustained prefill |
