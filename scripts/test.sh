#!/usr/bin/env bash
# The full correctness gate. Run inside the Cloudflare container:
#   NEED_EEST=1 NEED_BENCH=1 ./scripts/cf_run.sh ./scripts/test.sh
# Steps: assemble the core, build the host, host and core unit tests (every
# opcode vector as bytecode in all three tier modes), EEST in all three tier
# modes, trace consistency, and 90/90 parity against the Zig reference.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
./scripts/verify_formal.sh
./scripts/build_host.sh
./build/guillotine_wasm_tests
./tests/core_tests.sh
if [[ "${NEED_EEST:-0}" == 1 ]]; then
  test -d "$EEST_DIR"
fi
if [[ -d "${EEST_DIR:-/nonexistent}" ]]; then
  for tier in adaptive 0 1; do
    echo "== EEST --tier $tier"
    ./build/guillotine-wasm-eest --dir "$EEST_DIR" --threads "$(nproc)" --tier "$tier" 2> "build/eest-$tier.err" | tee "build/eest-$tier.out" \
      || { grep -v "EEST STATS" "build/eest-$tier.err" | head -40; exit 1; }
    if [[ "${NEED_EEST:-0}" == 1 ]]; then
      grep -qx 'EEST SUMMARY: passed=66652 failed=0 total=66652' "build/eest-$tier.out"
    fi
  done
fi
if [[ "${NEED_BENCH:-0}" == 1 ]]; then
  test -x /tmp/bins/guillotine-compare
fi
if [[ -x /tmp/bins/guillotine-compare ]]; then
  ./tests/trace_checks.sh
  python3 scripts/compare.py warm cold
fi
