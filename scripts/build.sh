#!/usr/bin/env bash
# Assemble the hand-written core. Run inside the Cloudflare container.
#   build/guillotine.wasm        normal build
#   build/guillotine_trace.wasm  instrumented build (";;@T " lines enabled)
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
mkdir -p build
FEATURES=tail-call,simd,bulk-memory,multi-value,wide-arithmetic,mutable-global,sign-extension,saturating-float-to-int,reference-types
{ echo "(module"; cat src/*.wat; echo ")"; } > build/guillotine.wat
{ echo "(module"; cat src/*.wat | sed -E -e '/;;@N[[:space:]]*$/d' -e 's/^([[:space:]]*);;@T /\1/'; echo ")"; } > build/guillotine_trace.wat
for name in guillotine guillotine_trace; do
  wasm-tools parse build/$name.wat -o build/$name.wasm
  wasm-tools validate --features "$FEATURES" build/$name.wasm
done
ls -l build/*.wasm
