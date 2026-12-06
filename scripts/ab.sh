#!/usr/bin/env bash
# A/B timing against an earlier core in the same container.
#   CF_ADD=.baseline NEED_BENCH=1 ./scripts/cf_run.sh './scripts/ab.sh [warm|cold ...]'
# .baseline/src holds the earlier src/*.wat (git-ignored). The host is shared.
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
./scripts/build.sh > /dev/null
./scripts/build_host.sh > /dev/null 2>&1
mkdir -p build_base
{ echo "(module"; cat .baseline/src/*.wat; echo ")"; } > build_base/guillotine.wat
wasm-tools parse build_base/guillotine.wat -o build_base/guillotine.wasm
cp build/guillotine-wasm-bench build_base/
build_base/guillotine-wasm-bench --aot build_base/guillotine.wasm build_base/guillotine.cwasm
BASELINE=build_base/guillotine-wasm-bench SAMPLES="${SAMPLES:-9}" python3 scripts/compare.py "$@"
