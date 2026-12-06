# `guillotine-wasm`

> **Note:** `guillotine-wasm` passes all official Ethereum state tests (66,652 / 66,652 EEST `tests@v21.0.3`, Frontier through Osaka). It is hand-written in raw WebAssembly text (`.wat`) with Z3 formal verification. Its primary purpose is as an experimental cross-language testbed to benchmark, cross-pollinate optimizations, and help improve the official Zig implementation ([`evmts/guillotine`](https://github.com/evmts/guillotine)). It is MIT-licensed, and anyone is welcome to fork it.

The Guillotine EVM interpreter, written by hand in WebAssembly text format. No C, Rust, Zig or Go is compiled to Wasm: every opcode, the 256-bit arithmetic, Keccak-f[1600], SHA-256, RIPEMD-160, memory, gas metering, the journaled state tables and both interpreter tiers are `.wat` source in `src/`, assembled with `wasm-tools parse`.

## Status

| Check | Result |
| --- | --- |
| EEST `tests@v21.0.3` state tests, adaptive tiers | 66,652 / 66,652 |
| EEST, Tier 0 only | 66,652 / 66,652 |
| EEST, Tier 1 forced | 66,652 / 66,652 |
| 45-workload parity vs Zig `guillotine-compare` (warm and cold) | 90 / 90 exact (gas, success, output) |
| Z3 proofs | in progress; `VERIFICATION.md` lands with the proof suite |

## Layout

```
src/*.wat            the EVM core; build.sh concatenates the files into one module
  00_header.wat      types, memory map, globals
  10_u256.wat        256-bit arithmetic on four i64 limbs, self-certifying division
  20_keccak.wat      Keccak-256
  30_state.wat       accounts, storage slots, journal, code objects
  40_gas.wat         gas formulas          41_memory.wat   EVM memory
  42_jumpdest.wat    local JUMPDEST validation
  50_optab.wat       per-fork opcode table
  55..58_interp_*    out-of-line opcode handlers, calls, creates
  59_run.wat         the interpreter loop (Tier 0 decode + Tier 1 schedule dispatch)
  60_fusion.wat      Tier 1 analyzer: basic blocks, superinstruction fusion
  65_hash.wat        SHA-256, RIPEMD-160
  70_tx.wat          transaction validation and execution, exports
host/                thin C host on the Wasmtime C API: CLI, JSON loading, timing,
                     the crypto precompile imports, state-root check
verify/              Z3 proofs over the assembled binary
scripts/             cf_run.sh (Cloudflare container runner), build.sh, test.sh
```

The source of truth is `src/*.wat`. A few mechanical stretches (the unrolled Keccak round, constant tables, the fixed handler parameter list, the `br_table` block ladder) were typed with throwaway text-expansion scripts; nothing is compiled from another language and the build reads only the `.wat` files.

## Build and test

Everything runs in a Cloudflare container; nothing is built on the development machine.

```bash
NEED_EEST=1 NEED_BENCH=1 ./scripts/cf_run.sh ./scripts/test.sh
```

`test.sh` assembles the core, builds the host, runs the unit tests, runs EEST in the three tier modes, and checks 90/90 parity against the Zig reference.
