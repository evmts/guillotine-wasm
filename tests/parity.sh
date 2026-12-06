#!/usr/bin/env bash
# Parity of guillotine-wasm-bench against the Zig reference on every workload.
# Needs NEED_BENCH=1 (/tmp/bins/guillotine-compare, /tmp/workloads).
# Usage: tests/parity.sh [warm|cold ...]   prints a table; exit 1 on mismatch.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
MODES=("${@:-warm cold}")
OUT=$(mktemp -d)
for mode in ${MODES[@]}; do
  for w in /tmp/workloads/*.json; do
    n=$(basename "$w" .json)
    [[ $n == manifest ]] && continue
    /tmp/bins/guillotine-compare --workload "$w" --engine guillotine --mode "$mode" \
      --warmup 1 --min-samples 1 --max-samples 3 --target-ms 1 >"$OUT/$n.$mode.ref" 2>"$OUT/$n.$mode.referr"
    timeout 600 "$ROOT/build/guillotine-wasm-bench" --workload "$w" --engine guillotine-wasm --mode "$mode" \
      --warmup 1 --min-samples 1 --max-samples 3 --target-ms 1 >"$OUT/$n.$mode.wasm" 2>"$OUT/$n.$mode.err"
    echo $? >"$OUT/$n.$mode.rc"
  done
done
python3 - "$OUT" <<'PY'
import json, os, sys
d = sys.argv[1]
def load(p):
    try:
        return json.loads(open(p).read().strip().splitlines()[-1])
    except Exception:
        return None
rows, bad = [], 0
for f in sorted(os.listdir(d)):
    if not f.endswith(".wasm"): continue
    n, mode = f[:-5].rsplit(".", 1)
    ref, got = load(f"{d}/{n}.{mode}.ref"), load(f"{d}/{n}.{mode}.wasm")
    rc = open(f"{d}/{n}.{mode}.rc").read().strip()
    if not ref or not got:
        err = open(f"{d}/{n}.{mode}.err").read().strip().splitlines()
        rows.append((n, mode, "-", "-", "NO RESULT rc=" + rc + " " + (err[0][:90] if err else ""))); bad += 1; continue
    gas = got["gas_used"] == ref["gas_used"]
    out = got["output_hex"] == ref["output_hex"]
    ok = gas and out and got["success"] == ref["success"]
    bad += not ok
    rows.append((n, mode, f'{got["gas_used"]}/{ref["gas_used"]}', "yes" if out else "NO",
                 "ok" if ok else "MISMATCH" + ("" if got["success"] == ref["success"] else " success")))
    rows[-1] += (got.get("median_ns"), ref.get("median_ns"))
print(f"{'workload':28} {'mode':5} {'gas wasm/ref':>24} {'out':4} status  median_ns wasm/ref")
for r in rows:
    print(f"{r[0]:28} {r[1]:5} {r[2]:>24} {r[3]:4} {r[4]}" + (f"  {r[5]}/{r[6]}" if len(r) > 5 else ""))
print(f"PARITY: {len(rows) - bad}/{len(rows)} match")
sys.exit(1 if bad else 0)
PY
