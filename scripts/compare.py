"""Compare guillotine-wasm-bench against the Zig reference on the 45-workload suite.

Run inside the container with NEED_BENCH=1. Prints one row per workload and
mode, the median speed ratio (above 1.00 means faster than Zig), and exits
nonzero on any gas, success or output mismatch.
"""

import json
import os
from pathlib import Path
import statistics
import subprocess
import sys

KEYS = ("workload", "success", "gas_used", "output_hex")


def run(binary, engine, path, mode):
    samples = os.getenv("SAMPLES", "3")
    args = [binary, "--workload", str(path), "--engine", engine, "--mode", mode,
            "--warmup", os.getenv("WARMUP", "1"), "--min-samples", samples,
            "--max-samples", samples, "--target-ms", os.getenv("TARGET_MS", "0")]
    proc = subprocess.run(args, capture_output=True, text=True)
    if proc.returncode != 0:
        return {"error": (proc.stderr or proc.stdout).strip()[-300:]}
    return json.loads(proc.stdout)


def compare(files, mode):
    ratios = []
    failed = 0
    for path in files:
        a = run("/tmp/bins/guillotine-compare", "guillotine", path, mode)
        b = run("./build/guillotine-wasm-bench", "guillotine-wasm", path, mode)
        if "error" in b or "error" in a:
            failed += 1
            print(mode, path.stem, "ERROR", a.get("error", ""), b.get("error", ""), flush=True)
            continue
        diff = [k for k in KEYS if a[k] != b[k]]
        failed += bool(diff)
        ratios.append(a["median_ns"] / b["median_ns"])
        print(mode, b["workload"], a["gas_used"], b["gas_used"], int(a["median_ns"]),
              int(b["median_ns"]), f"{ratios[-1]:.3f}", ",".join(diff) or "PASS", flush=True)
    if ratios:
        print(mode, "median speed ratio vs Zig", f"{statistics.median(ratios):.3f}",
              "geomean", f"{statistics.geometric_mean(ratios):.3f}")
    return failed


if __name__ == "__main__":
    files = [f for f in sorted(Path("/tmp/workloads").glob("[!.]*.json"))
             if "tx" in json.loads(f.read_bytes())]
    if len(files) != 45:
        sys.exit(f"expected 45 workloads, found {len(files)}")
    modes = sys.argv[1:] or ["warm", "cold"]
    failed = sum(compare(files, mode) for mode in modes)
    print("parity", f"{len(files) * len(modes) - failed}/{len(files) * len(modes)}", "mismatches", failed)
    sys.exit(bool(failed))
