#!/usr/bin/env bash
# Run the EEST suite and group failures. Needs NEED_EEST=1.
# Usage: tests/eest_report.sh [eest flags...]   e.g. --tier 0 --filter frontier
set -uo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ERR=$(mktemp)
start=$(date +%s%N)
"$ROOT/build/guillotine-wasm-eest" --dir "$EEST_DIR" --threads "$(nproc)" "$@" 2>"$ERR"
rc=$?
echo "rc=$rc elapsed_ms=$(( ($(date +%s%N) - start) / 1000000 ))"
grep "EEST STATS" "$ERR"
python3 - "$ERR" <<'PY'
import re, sys, collections
lines = open(sys.argv[1], errors="replace").read().splitlines()
fails = [l for l in lines if l.startswith("FAIL ")]
traps = [l for l in lines if l.startswith("wasm trap") or l.startswith("wasm error")]
other = [l for l in lines if not l.startswith(("FAIL ", "EEST STATS", " ", "wasm ", "Caused", "\t")) and l.strip()]
def key(l):
    m = re.match(r"FAIL (\S+) (\S+?)(\[.*\])? #\d+ (.*)", l)
    return (m.group(2), re.sub(r"got=\S+", lambda x: x.group(0), m.group(4))) if m else (l, "")
by_kind = collections.Counter(re.sub(r"^FAIL \S+ \S+ #\d+ ", "", l) for l in fails)
by_test = collections.Counter(key(l)[0] for l in fails)
by_fork = collections.Counter(l.split()[1] for l in fails)
print(f"failures={len(fails)} trap_reports={len(traps)}")
print("-- by fork:", dict(by_fork.most_common()))
print("-- by outcome (state/logs/got/expected), top 25:")
for k, n in by_kind.most_common(25): print(f"{n:6} {k}")
print("-- by test function, top 40:")
for k, n in by_test.most_common(40): print(f"{n:6} {k}")
print("-- first distinct failure lines (one per test function), 40:")
seen = set()
for l in fails:
    k = key(l)[0]
    if k in seen: continue
    seen.add(k); print("  " + l[:260])
    if len(seen) >= 40: break
tk = collections.Counter(re.sub(r"0x[0-9a-f]+", "", l)[:160] for l in traps)
print("-- trap messages:")
for k, n in tk.most_common(10): print(f"{n:6} {k}")
for l in other[:10]: print("other:", l[:200])
PY
