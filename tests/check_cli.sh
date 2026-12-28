#!/usr/bin/env bash
# Run the README examples and CLI diagnostics with the checked-in workload.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
B="$ROOT/build/guillotine-wasm-bench"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
python3 - "$B" "$T" <<'PY'
import json, subprocess, sys
from pathlib import Path

bench, tmp = sys.argv[1:]
for name, contents, expected in [
    ("missing", None, ("Cannot open",)),
    ("broken", '{"name":', ("Invalid JSON", "byte")),
    ("incomplete", "{}", ("schema", "name")),
    ("bad-gas", '{"name":"test","hardfork":"OSAKA","block":{},"accounts":[],'
                '"tx":{"to":"0x123","gas_limit":-1}}', ("schema", "tx.gas_limit")),
]:
    path = Path(tmp, name + ".json")
    if contents is not None:
        path.write_text(contents)
    result = subprocess.run([bench, "--workload", path], capture_output=True, text=True)
    assert result.returncode == 2 and not result.stdout, result
    assert str(path) in result.stderr and all(s in result.stderr for s in expected), result.stderr

# Exercise the three README examples in the same job.
args = [bench, "--workload", str(Path(bench).resolve().parents[1] / "tests" / "counter.json")]
timing = json.loads(subprocess.check_output(args + ["--engine", "guillotine-wasm", "--mode", "warm"]))
*steps, summary = map(json.loads, subprocess.check_output(args + ["--trace", "-"]).splitlines())
profile = json.loads(subprocess.check_output(args + ["--mode", "warm", "--trace-profile", "-"]))
assert timing["status"] == "ok" and timing["samples"] > 0
assert steps and summary["summary"] and summary["steps"] == len(steps) == profile["total_evm_ops"]
assert all(timing[k] == summary[k] == profile[k] for k in ("workload", "success", "gas_used", "output_hex"))
PY
