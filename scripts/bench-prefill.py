#!/usr/bin/env python3
"""Measure prefill latency against a llama.cpp OpenAI-compatible server.

Sends short and long prompt buckets, records per-call wall times, and writes
JSON results. Bucket token counts are tokenizer-dependent; each row records
the server's reported prompt_tokens.
"""

from __future__ import annotations

import argparse
import json
import statistics
import sys
import time
import urllib.error
import urllib.request
from pathlib import Path


def build_short(n: int, filler: int) -> str:
    return (
        "Name one operational risk of serving inference from one small self-hosted machine "
        "to a chat assistant running on another device on the same network, and state "
        "whether that risk is structural or a configuration choice. Variant {n}."
        " Note {f}."
    ).format(n=n, f=filler)


def build_long(n: int, points: int) -> str:
    base = (
        "A maintenance review of a small self-hosted machine that serves one OpenAI-compatible "
        "inference endpoint on a local network. The machine runs a single server process that keeps "
        "a compact language model resident in memory and answers short requests from other devices. "
        "Reading the prompt is the expensive part on this class of hardware because the model must "
        "walk every input token through the network once before the first output token can be chosen. "
        "Output length is small and mostly bounded by memory bandwidth rather than compute, so the "
        "power governor of the processor mainly changes the reading phase. Task {n}: summarize the "
        "key operational risks of this setup, covering host reboots, model file replacement, "
        "concurrent clients against a single working slot, and a power governor that keeps the "
        "processor clock low between requests. State which risks are structural and which are "
        "configuration choices. "
    )
    pad = " ".join(
        f"Point {i}: keep the audit trail short and factual about host {i}."
        for i in range(points)
    )
    return base.format(n=n) + " " + pad


def parse_args(argv: list[str] | None = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        description=(
            "Measure prefill latency against a llama.cpp server. "
            "Bucket token sizes are tokenizer-dependent; prompt_tokens is "
            "recorded per row from the server response."
        ),
        formatter_class=argparse.ArgumentDefaultsHelpFormatter,
    )
    parser.add_argument(
        "--url",
        required=True,
        help="Server base URL (e.g. http://${LLAMA_HOST}:${LLAMA_PORT}); "
        "/v1/chat/completions is appended.",
    )
    parser.add_argument(
        "--model",
        required=True,
        help="Server model alias.",
    )
    parser.add_argument(
        "--calls",
        type=int,
        default=10,
        help="Measured calls per prompt-size bucket (excludes warmup).",
    )
    parser.add_argument(
        "--warmup",
        type=int,
        default=1,
        help="Warmup calls per bucket, excluded from medians.",
    )
    parser.add_argument(
        "--start-index",
        type=int,
        default=0,
        dest="start_index",
        help="First prompt variant index; must be unused across runs when "
        "the server may cache prompts.",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=None,
        help="Write the JSON result to this path (default: stdout).",
    )
    parser.add_argument(
        "--cache-prompt",
        action=argparse.BooleanOptionalAction,
        default=False,
        help="Pass cache_prompt to the server (default: false).",
    )
    parser.add_argument(
        "--label",
        default="unknown",
        help="Run label recorded into the JSON output.",
    )
    parser.add_argument(
        "--max-tokens",
        type=int,
        default=4,
        dest="max_tokens",
        help="max_tokens sent with each request.",
    )
    parser.add_argument(
        "--timeout",
        type=float,
        default=120.0,
        help="Per-request timeout in seconds.",
    )
    parser.add_argument(
        "--short-filler",
        type=int,
        default=1,
        dest="short_filler",
        help="Number embedded in the short prompt (varies the text, "
        "~constant token count).",
    )
    parser.add_argument(
        "--long-points",
        type=int,
        default=27,
        dest="long_points",
        help="Number of padding points for long-bucket prompts "
        "(affects token count; tokenizer-dependent).",
    )
    return parser.parse_args(argv)


def post_chat(
    endpoint: str,
    model: str,
    content: str,
    *,
    cache_prompt: bool,
    max_tokens: int,
    timeout: float,
) -> tuple[float, int | None]:
    body = json.dumps(
        {
            "model": model,
            "messages": [{"role": "user", "content": content}],
            "max_tokens": max_tokens,
            "temperature": 0,
            "cache_prompt": cache_prompt,
        }
    ).encode()
    req = urllib.request.Request(
        endpoint,
        data=body,
        headers={"Content-Type": "application/json"},
    )
    t0 = time.perf_counter()
    with urllib.request.urlopen(req, timeout=timeout) as response:
        raw = response.read()
    wall_ms = (time.perf_counter() - t0) * 1000.0
    try:
        payload = json.loads(raw)
    except json.JSONDecodeError as exc:
        raise ValueError(f"server returned non-JSON body: {exc}") from exc
    ptok = payload.get("usage", {}).get("prompt_tokens")
    return wall_ms, ptok


def run(args: argparse.Namespace) -> dict:
    if args.calls < 1:
        raise SystemExit("--calls must be >= 1")
    if args.warmup < 0:
        raise SystemExit("--warmup must be >= 0")
    if args.max_tokens < 1:
        raise SystemExit("--max-tokens must be >= 1")
    if args.timeout <= 0:
        raise SystemExit("--timeout must be > 0")
    if args.short_filler < 0:
        raise SystemExit("--short-filler must be >= 0")
    if args.long_points < 0:
        raise SystemExit("--long-points must be >= 0")

    endpoint = args.url.rstrip("/") + "/v1/chat/completions"
    total = args.warmup + args.calls
    rows: list[dict] = []
    medians: dict[str, float] = {}

    builders = {
        "short": lambda n: build_short(n, args.short_filler),
        "long": lambda n: build_long(n, args.long_points),
    }

    for bucket, build_fn in builders.items():
        for i in range(total):
            row_label = "warmup" if i < args.warmup else f"run{i - args.warmup + 1:02d}"
            wall_ms, ptok = post_chat(
                endpoint,
                args.model,
                build_fn(args.start_index + i),
                cache_prompt=args.cache_prompt,
                max_tokens=args.max_tokens,
                timeout=args.timeout,
            )
            rows.append(
                {
                    "bucket": bucket,
                    "label": row_label,
                    "wall_ms": round(wall_ms, 1),
                    "prompt_tokens": ptok,
                }
            )
            print(
                f"{bucket} {row_label}: {wall_ms:.0f} ms (prompt_tokens={ptok})",
                file=sys.stderr,
                flush=True,
            )
        measured = [
            r["wall_ms"]
            for r in rows
            if r["bucket"] == bucket and not str(r["label"]).startswith("warmup")
        ]
        medians[bucket] = round(statistics.median(measured), 1)

    return {
        "model": args.model,
        "label": args.label,
        "medians_ms": medians,
        "rows": rows,
    }


def main(argv: list[str] | None = None) -> int:
    args = parse_args(argv)
    try:
        result = run(args)
    except TimeoutError as exc:
        print(f"request timed out: {exc}", file=sys.stderr)
        return 1
    except ValueError as exc:
        print(f"bad response: {exc}", file=sys.stderr)
        return 1
    except urllib.error.URLError as exc:
        reason = exc.reason
        if isinstance(reason, TimeoutError) or (
            isinstance(reason, OSError) and "timed out" in str(reason).lower()
        ):
            print(f"request timed out: {exc}", file=sys.stderr)
        else:
            print(f"request failed: {exc}", file=sys.stderr)
        return 1

    text = json.dumps(result, indent=2)
    if args.output is not None:
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_text(text + "\n", encoding="utf-8")
        print(f"wrote {args.output}", file=sys.stderr, flush=True)
    else:
        print(text)
    return 0


if __name__ == "__main__":
    sys.exit(main())
