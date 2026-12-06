#!/usr/bin/env bash
# Core tests against build/guillotine.wasm: keccak256 export, t_op, and every
# opcode vector executed as bytecode in all three tier modes.
# opcode vector executed as bytecode in all three tier modes, and the
# tier-differential fuzzer (FUZZ programs, default 20000, seed FUZZ_SEED).
# Usage: tests/core_tests.sh [random_per_op] [seed]
set -euo pipefail
ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
python3 "$ROOT/tests/gen_op_vectors.py" "${1:-400}" "${2:-1}" --all --edges > "$ROOT/build/op_vectors.txt"
exec "$ROOT/build/guillotine_wasm_tests" --core --vectors "$ROOT/build/op_vectors.txt" \
  --fuzz "${FUZZ:-20000}" --seed "${FUZZ_SEED:-1}"
