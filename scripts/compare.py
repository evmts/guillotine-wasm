"""Compare guillotine-wasm-bench against the Zig reference on the 45-workload suite.

Run inside the container with NEED_BENCH=1. Prints one row per workload and
mode, the median speed ratio (above 1.00 means faster than Zig), and exits
nonzero on any gas, success or output mismatch.

Set BASELINE to an earlier guillotine-wasm-bench binary to time it in the same
container. Each row then ends with new/baseline speed (above 1.00 means the
new build is faster), and the baseline must return the same gas and output.
"""

import json
import math
import os
import re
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
    try:
        row = json.loads(proc.stdout)
    except ValueError as exc:
        return {"error": f"{engine}: {exc}"}
    count = "sample_count" if engine == "guillotine" else "samples"
    if (not isinstance(row, dict) or row.get("status") != "ok" or row.get("engine") != engine
            or row.get("mode") != mode or not isinstance(row.get("workload"), str) or not row["workload"]
            or type(row.get(count)) is not int or row[count] != int(samples) or row[count] <= 0
            or type(row.get("success")) is not bool or type(row.get("gas_used")) is not int or row["gas_used"] < 0
            or not isinstance(row.get("output_hex"), str)
            or not re.fullmatch(r"0x(?:[a-fA-F0-9]{2})*", row["output_hex"])
            or type(row.get("median_ns")) not in (int, float) or not 0 < row["median_ns"] < math.inf):
        return {"error": f"{engine}: invalid measurement {proc.stdout[-300:]}"}
    return row


def compare(files, mode):
    baseline = os.getenv("BASELINE")
    ratios, gains = [], []
    failed = 0
    for path in files:
        a = run("/tmp/bins/guillotine-compare", "guillotine", path, mode)
        old = run(baseline, "guillotine-wasm", path, mode) if baseline else None
        b = run("./build/guillotine-wasm-bench", "guillotine-wasm", path, mode)
        if "error" in b or "error" in a or (old and "error" in old):
            failed += 1
            print(mode, path.stem, "ERROR", a.get("error", ""), b.get("error", ""),
                  (old or {}).get("error", ""), flush=True)
            continue
        diff = [k for k in KEYS if a[k] != b[k]]
        gain = ""
        if old:
            diff += ["baseline_" + k for k in KEYS if old[k] != b[k]]
        if diff:
            failed += 1
            print(mode, b["workload"], a["gas_used"], b["gas_used"], ",".join(diff), flush=True)
            continue
        if old:
            gains.append(old["median_ns"] / b["median_ns"])
            gain = f"{gains[-1]:.3f}"
        ratios.append(a["median_ns"] / b["median_ns"])
        print(mode, b["workload"], a["gas_used"], b["gas_used"], int(a["median_ns"]),
              int(b["median_ns"]), f"{ratios[-1]:.3f}", "PASS", gain, flush=True)
    if failed:
        return failed
    if ratios:
        print(mode, "median speed ratio vs Zig", f"{statistics.median(ratios):.3f}",
              "geomean", f"{statistics.geometric_mean(ratios):.3f}")
    if gains:
        print(mode, "median speedup over baseline", f"{statistics.median(gains):.3f}",
              "geomean", f"{statistics.geometric_mean(gains):.3f}")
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
