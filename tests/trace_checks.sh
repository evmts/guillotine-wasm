#!/usr/bin/env bash
# Trace and profile consistency against the real core. Needs NEED_BENCH=1.
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
B="$ROOT/build/guillotine-wasm-bench"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
rc=0
bash "$ROOT/tests/check_cli.sh" || rc=1
for w in deep_call_revert loop_staticcall; do
  "$B" --workload /tmp/workloads/$w.json --trace "$T/$w.ndjson" || rc=1
  "$B" --workload /tmp/workloads/$w.json --mode cold --trace-profile "$T/$w.prof" || rc=1
  python3 - "$T/$w.ndjson" "$T/$w.prof" "$w" <<'PY' || rc=1
import json, sys, collections, re
steps = 0; depths = collections.Counter(); summary = None
for line in open(sys.argv[1]):
    d = json.loads(line)
    assert summary is None
    if d.get("summary"):
        summary = d
        assert d["summary"] is True and d["engine"] == "guillotine-wasm"
        assert type(d["success"]) is bool and type(d["steps"]) is int
        assert re.fullmatch(r"0x(?:[0-9a-f]{2})*", d["output_hex"])
        continue
    for key in "step pc op gas gasCost depth memSize refund".split():
        assert type(d[key]) is int and 0 <= d[key] < 2**64
    assert d["op"] <= 255 and d["depth"] >= 1 and d["memSize"] % 32 == 0
    assert d.get("tier", 0) in (0, 1) and re.fullmatch("[A-Z0-9_]+", d["opName"])
    assert isinstance(d["stack"], list) and all(
        re.fullmatch("0x(?:0|[1-9a-f][0-9a-f]{0,63})", x) for x in d["stack"])
    assert d["step"] == steps, (d["step"], steps)
    steps += 1; depths[d["depth"]] += 1
p = json.load(open(sys.argv[2]))
assert all(summary[k] == p[k] for k in ("engine", "workload", "success", "gas_used", "output_hex"))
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
    python3 - "$T/p.json" "$m" <<'PY' || rc=1
import json, sys, re
d = json.load(open(sys.argv[1]))
assert d["schema_version"] == 1 and d["mode"] == sys.argv[2]
assert d["engine"] == "guillotine-wasm" and isinstance(d["workload"], str)
assert type(d["success"]) is bool and re.fullmatch(r"0x(?:[0-9a-f]{2})*", d["output_hex"])
for key in """gas_used wall_ns total_evm_ops total_dispatches tier0_ops tier1_ops
tier_promotions blocks_compiled compile_ns jumpdest_proofs sload_count sstore_count
tload_count tstore_count keccak_count call_count create_count log_count""".split():
    assert type(d[key]) is int and 0 <= d[key] < 2**64, key
for key in ("top_opcodes", "top_fusions", "top_trigrams"):
    assert isinstance(d[key], list)
    for label, count in d[key]:
        assert isinstance(label, str) and type(count) is int and count > 0
        assert len(label.split(",")) == (3 if key == "top_trigrams" else 1)
for addr, count in d["precompile_calls"].items():
    assert re.fullmatch("0x[0-9a-f]{2,3}", addr) and type(count) is int and count >= 0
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
