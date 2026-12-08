# llama.cpp (CPU)

Short notes for running [llama.cpp](https://github.com/ggml-org/llama.cpp) on a generic Linux host (CPU only). Use [`scripts/llama.sh`](../scripts/llama.sh) for check / setup / model.

## Install (pick one)

**Official** — curl installer (from the [llama.cpp README](https://github.com/ggml-org/llama.cpp/blob/master/README.md)) or [release binaries](https://github.com/ggml-org/llama.cpp/releases):

```bash
curl -LsSf https://llama.app/install.sh | sh
```

The curl installer places a `llama` binary under `~/.local/bin` (and a copy under `~/.llama-app`). Release archives unpack to a directory you put on `PATH`.

**Build from source (cmake)** — use a full clone (not `--depth 1`) so git history/tags keep the build identity:

```bash
git clone https://github.com/ggml-org/llama.cpp
cd llama.cpp
cmake -B build
cmake --build build --config Release
```

**mise** (what `./scripts/llama.sh setup` uses):

```bash
mise install llama.cpp@latest
mise use -g llama.cpp
```

Install mise from the [official docs](https://mise.jdx.dev/installing-mise.html) if needed.

## Binaries

| Binary | Role |
|--------|------|
| `llama-cli` | Interactive terminal |
| `llama-server` | HTTP API |
| `llama-bench` | Speed benchmark |
| `llama-quantize` | GGUF conversion |

## Flags

On x86_64, AVX2 / FMA / F16C help; AVX-512 is optional. `GGML_NATIVE=ON` tunes for the build machine; use `OFF` plus explicit flags when the build host and run host may differ.

## Check

```bash
./scripts/llama.sh check
```

RAM and disk use decimal GB (`1 GB = 10^9` bytes). Disk type is reported as NVMe, SATA SSD, or HDD when detection works. `check` also reports each GPU (or `none`) with a suggested llama.cpp backend; missing GPU is informational and does not change the verdict.

The `llama` row carries the build from `llama-server --version`, and the `service` row carries the build the user unit execs. Set `LLAMA_MIN_BUILD` to a numeric build (e.g. `LLAMA_MIN_BUILD=11944 ./scripts/llama.sh check`) to fail when either build is older — an outdated build is what fails on newer GGUFs with `unknown model architecture`. Unset, empty, `0`, or a non-numeric value disables the comparison, and a build that cannot be identified reports `build unknown` without failing.

## Setup

```bash
./scripts/llama.sh setup
```

If llama.cpp is already found (mise, PATH, or the official curl `llama` binary), reports that and exits. If mise is missing, prints install options (mise one-liner first, then the official `curl -LsSf https://llama.app/install.sh | sh`). If mise is present, runs `mise use -g llama.cpp`. When that command fails, setup prints `mise use -g llama.cpp failed`, the same install options, and exits without installing.

## Model download

Download GGUF files with the Hugging Face `hf` CLI (install separately, e.g. `uv tool install hf`):

```bash
./scripts/llama.sh model org/model-GGUF
./scripts/llama.sh model org/model-GGUF '*Q8_0*'
./scripts/llama.sh model org/model-GGUF --dir ~/models/custom
```

Default include is `*.gguf`. Default directory is `~/models/<repo-name>`.
