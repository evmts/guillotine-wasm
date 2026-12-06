#!/usr/bin/env bash
# Assemble the host-validation stub core (tests/stub.wat) into build/stub/.
# Not part of the production build. Use with GUILLOTINE_WASM_DIR=build/stub.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"
mkdir -p build/stub
clang -E -P -x c tests/stub.wat -o build/stub/guillotine.wat
clang -E -P -x c -DTRACE tests/stub.wat -o build/stub/guillotine_trace.wat
for m in guillotine guillotine_trace; do
  wasm-tools parse "build/stub/$m.wat" -o "build/stub/$m.wasm"
  wasm-tools validate --features all "build/stub/$m.wasm"
done
echo "stub built: build/stub/guillotine.wasm build/stub/guillotine_trace.wasm"
