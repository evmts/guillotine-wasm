#!/usr/bin/env bash
# Set CF_ADD=<git-ignored path> to upload it too (e.g. CF_ADD=.baseline for scripts/ab.sh).
# Run raw WebAssembly (.wat -> .wasm), wasmtime, Z3 formal verification, EEST, and benchmarks on Cloudflare (cfbox).
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CFBOX="$HOME/.vibe-orch/bin/cfbox"

NEED_EEST="${NEED_EEST:-0}"
NEED_BENCH="${NEED_BENCH:-0}"
CMD="${*:-wasmtime --version && wasm-tools --version && z3 --version}"

WASM_URL=$("$CFBOX" sign --hours 24 cache/guillotine-wasm-toolchain.tzst)
DEPS_URL=$("$CFBOX" sign --hours 24 cache/guillotine-cc-deps.tzst)
EEST_URL=$("$CFBOX" sign --hours 24 cache/guillotine-eest-v21.0.3.tzst)
GUIL_URL=$("$CFBOX" sign --hours 24 cache/evm2-turbo-guillotine-bins.tzst)
W45_URL=$("$CFBOX" sign --hours 24 cache/evm2-turbo-workloads-45.tzst)

"$CFBOX" run --cpu 4 --r2 ${CF_ADD:+--add "$CF_ADD"} \
  --env "WASM_URL=$WASM_URL" \
  --env "DEPS_URL=$DEPS_URL" \
  --env "EEST_URL=$EEST_URL" \
  --env "GUIL_URL=$GUIL_URL" \
  --env "W45_URL=$W45_URL" \
  --env "NEED_EEST=$NEED_EEST" \
  --env "NEED_BENCH=$NEED_BENCH" \
  --env "CMD=$CMD" \
  "$REPO_ROOT" -- bash -euo pipefail -c '
export DEBIAN_FRONTEND=noninteractive
if ! command -v zstd >/dev/null 2>&1 || ! command -v wat2wasm >/dev/null 2>&1 || ! command -v z3 >/dev/null 2>&1 || ! command -v clang >/dev/null 2>&1 || ! dpkg -s libgmp-dev libssl-dev >/dev/null 2>&1; then
  apt-get update -qq && apt-get install -y -qq zstd wabt z3 python3 clang lld libgmp-dev libssl-dev > /dev/null
fi
mkdir -p /opt /tmp/bins /tmp/workloads /tmp/eest
PIDS=()
curl -fsS "$WASM_URL" | zstd -dcq | tar -xf - -C / &
PIDS+=($!)
curl -fsS "$DEPS_URL" | zstd -dcq | tar -xf - -C /opt &
PIDS+=($!)
if [[ "$NEED_EEST" == "1" ]]; then
  curl -fsS "$EEST_URL" | zstd -dcq | tar -xf - -C /tmp/eest &
  PIDS+=($!)
fi
if [[ "$NEED_BENCH" == "1" ]]; then
  curl -fsS "$GUIL_URL" | zstd -dcq | tar -xf - -C /tmp/bins &
  PIDS+=($!)
  curl -fsS "$W45_URL" | zstd -dcq | tar -xf - -C /tmp &
  PIDS+=($!)
fi
for p in "${PIDS[@]}"; do wait "$p"; done

export PATH="/opt/wasm-tools/bin:$PATH"
export PYTHONPATH="/opt/wasm-tools/pydeps:${PYTHONPATH:-}"
export EVM_DEPS=/opt/evm-deps
export EEST_DIR=/tmp/eest/fixtures/state_tests
cd /work
eval "$CMD"
'
