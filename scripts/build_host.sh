#!/usr/bin/env bash
# Build the native wasmtime host for guillotine-wasm (no .wat core needed):
#   build/guillotine-wasm-eest  build/guillotine-wasm-bench  build/guillotine_wasm_tests
# Runs inside the Cloudflare container (./scripts/cf_run.sh). If
# build/guillotine{,_trace}.wasm already exist, also AOT-compiles them to
# .cwasm next to the binaries.
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT"

CAPI=${WASMTIME_C_API:-/opt/wasmtime-c-api}
DEPS=${EVM_DEPS:-/opt/evm-deps}
CAPI_URL=https://github.com/bytecodealliance/wasmtime/releases/download/v48.0.11/wasmtime-v48.0.11-x86_64-linux-c-api.tar.xz

if [[ ! -f "$CAPI/lib/libwasmtime.a" ]]; then
  if ! command -v xz >/dev/null 2>&1; then
    apt-get install -y -qq xz-utils >/dev/null
  fi
  mkdir -p "$CAPI"
  curl -fsSL "$CAPI_URL" | tar -xJ -C "$CAPI" --strip-components=1
fi

CC=${CC:-clang}
CFLAGS=(-O2 -g -std=gnu11 -Wall -Wextra -Wno-unused-parameter -Wno-deprecated-declarations
        -Ihost -I"$CAPI/include" -I"$DEPS/include")
LIBS=("$CAPI/lib/libwasmtime.a" -L"$DEPS/lib" -lckzg -lblst -lsecp256k1 -lmcl -lyyjson
      -lcrypto -lgmp -lstdc++ -lpthread -lm -ldl)

mkdir -p build/obj
pids=()
for src in wasm pre trie keccak eest bench test; do
  "$CC" "${CFLAGS[@]}" -c "host/$src.c" -o "build/obj/$src.o" &
  pids+=($!)
done
for p in "${pids[@]}"; do wait "$p"; done

COMMON=(build/obj/wasm.o build/obj/pre.o build/obj/trie.o build/obj/keccak.o)
"$CC" -o build/guillotine-wasm-eest build/obj/eest.o "${COMMON[@]}" "${LIBS[@]}" &
"$CC" -o build/guillotine-wasm-bench build/obj/bench.o "${COMMON[@]}" "${LIBS[@]}" &
"$CC" -o build/guillotine_wasm_tests build/obj/test.o "${COMMON[@]}" "${LIBS[@]}" &
wait

for m in guillotine guillotine_trace; do
  if [[ -f "build/$m.wasm" ]]; then
    build/guillotine-wasm-bench --aot "build/$m.wasm" "build/$m.cwasm"
    echo "aot: build/$m.cwasm"
  fi
done
echo "host built: build/guillotine-wasm-eest build/guillotine-wasm-bench build/guillotine_wasm_tests"
