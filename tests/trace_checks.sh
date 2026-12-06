#!/usr/bin/env bash
# Trace and profile consistency against the real core. Needs NEED_BENCH=1.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
B="$ROOT/build/guillotine-wasm-bench"
T=$(mktemp -d)
rc=0
for w in deep_call_revert loop_staticcall; do
  "$B" --workload /tmp/workloads/$w.json --trace "$T/$w.ndjson" || rc=1
  "$B" --workload /tmp/workloads/$w.json --mode cold --trace-profile "$T/$w.prof" || rc=1
  python3 - "$T/$w.ndjson" "$T/$w.prof" "$w" <<'PY' || rc=1
import json, sys, collections
steps = 0; depths = collections.Counter(); summary = None
for line in open(sys.argv[1]):
    d = json.loads(line)
    if d.get("summary"): summary = d; continue
    assert d["step"] == steps, (d["step"], steps)
    steps += 1; depths[d["depth"]] += 1
p = json.load(open(sys.argv[2]))
ok = summary["steps"] == steps == p["total_evm_ops"] and max(depths) > 1 \
     and summary["gas_used"] == p["gas_used"] and summary["output_hex"] == p["output_hex"]
print(f"trace {sys.argv[3]}: steps={steps} summary.steps={summary['steps']} "
      f"profile.total_evm_ops={p['total_evm_ops']} max_depth={max(depths)} "
      f"depth_histogram={dict(sorted(depths.items())[:6])} {'OK' if ok else 'MISMATCH'}")
sys.exit(0 if ok else 1)
PY
done
for w in fibonacci snailtracer precompile_bn254_pairing precompile_sha256; do
  for m in warm cold; do
    "$B" --workload /tmp/workloads/$w.json --mode $m --trace-profile "$T/p.json" || rc=1
    python3 - "$T/p.json" <<'PY' || rc=1
import json, sys
d = json.load(open(sys.argv[1]))
pre = {k: v for k, v in d["precompile_calls"].items() if v}
sum_ok = d["tier0_ops"] + d["tier1_ops"] == d["total_evm_ops"]
print(f"{d['workload']:26} {d['mode']:4} ops={d['total_evm_ops']} t0={d['tier0_ops']} "
      f"t1={d['tier1_ops']} sum_ok={sum_ok} dispatches={d['total_dispatches']} "
      f"promotions={d['tier_promotions']} blocks={d['blocks_compiled']} "
      f"compile_ns={d['compile_ns']} proofs={d['jumpdest_proofs']} pre={pre} "
      f"fusions={[f[0] for f in d['top_fusions'][:4]]}")
sys.exit(0 if sum_ok else 1)
PY
  done
done
exit $rc
