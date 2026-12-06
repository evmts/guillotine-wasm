# `evmts/guillotine-wasm` — Agent Instructions

Open-source **RAW WebAssembly (hand-written `.wat` -> `.wasm`)** implementation of the **Guillotine EVM interpreter**, **formally verified as it goes** using Z3 SMT proofs!

## Hard Rules
1. **RAW HAND-WRITTEN WEBASSEMBLY (`.wat`) FOR THE ENTIRE EVM CORE:**
   - **STRICTLY FORBIDDEN:** Do NOT compile C, Rust, Zig, or Go to `.wasm` for the EVM interpreter! The ENTIRE EVM interpreter (`U256` 4-limb `i64` arithmetic, Tier 0 lazy local JUMPDEST validation, Tier 1 fused dispatch schedule with `br_table` / `return_call_indirect` tail-call dispatch, memory expansion, stack, gas metering, storage/transient/journal/access-list flat tables in Wasm linear memory, Keccak-f[1600], all opcodes Frontier..Osaka) MUST be hand-written in **raw WebAssembly Text Format (`.wat`)** assembled directly via `wasm-tools parse` / `wat2wasm` and validated via `wasm-tools validate`!
   - Host embedding (for CLI / EEST JSON loading / cryptographic precompile imports `0x01`, `0x05`–`0x11`, `0x100` where needed / clock timing) uses a thin host runner (Node 24 V8 Wasm or Wasmtime C/Rust/Python host or Wasmtime CLI — prefer **Wasmtime 48** or **Node 24 V8 Wasm** calling exported `.wasm` functions directly inside one process for microsecond benchmark fidelity!).
2. **FORMAL VERIFICATION AS YOU GO (REQUIRED!):**
   - Alongside EVERY core `.wat` module (`u256.wat`, `gas.wat`, `stack.wat`, `jumpdest.wat`, `memory.wat`, `fusion.wat`), build a **machine-checked Z3 SMT formal verification suite** (`verify/*.py` using `z3-solver` + `wasm-tools` AST/instruction extraction) that **parses the actual `.wat` / `.wasm` code** (or verifies its exact bit-vector semantics!) and proves:
     - Exact 256-bit equivalence against EVM Yellow Paper / 256-bit bitvector spec for `ADD`, `SUB`, `MUL`, `DIV`, `SDIV`, `MOD`, `SMOD`, `ADDMOD`, `MULMOD`, `SIGNEXTEND`, `LT`/`GT`/`SLT`/`SGT`/`EQ`/`ISZERO`, `AND`/`OR`/`XOR`/`NOT`/`BYTE`/`SHL`/`SHR`/`SAR`/`CLZ`!
     - Exact memory expansion quadratic gas formula & overflow-safety (`memory_gas(n)` monotonic, no 32-bit/64-bit wraparound)!
     - Exact stack underflow/overflow bounds preservation for basic-block pre-validation & every superinstruction fusion!
     - Exact local 32-byte JUMPDEST backstep soundness (every proven target equals full-scan from PC=0 for all 32-byte windows)!
     - Exact linear memory region isolation (stack slab, memory slab, dispatch schedule, slot table, undo log never alias or overflow!).
   - Document EVERY proven theorem, proof time, and coverage matrix in `VERIFICATION.md` and run `scripts/verify_formal.sh` as a mandatory CI gate!
3. **Cloudflare Containers ONLY (`./scripts/cf_run.sh`):** NEVER build locally or download EEST fixtures onto the Mac!
4. **Use `jj` ONLY (never raw `git`):** Commit and push directly to `main` via `jj` after every verified milestone.
5. **README Notice (REQUIRED):** Near the top of `README.md`, clearly state that `guillotine-wasm` passes all official Ethereum state tests (66,652/66,652 EEST `tests@v21.0.3`, Frontier–Osaka), is hand-written in raw WebAssembly (`.wat`) with Z3 formal verification, is primarily used as an experimental cross-language testbed to help improve the official Zig Guillotine EVM (`https://github.com/evmts/guillotine`), and anyone is welcome to fork it.
6. **Cross-Fleet Knowledge & Canonical Tracing:** Read `/tmp/guillotine-cf/FLEET_BOARD.md` completely! Implement BOTH `--trace <path|->` (EIP-3155 NDJSON) and `--trace-profile <path|->` (structured performance/fusion JSON) in `guillotine-wasm-bench` with ZERO overhead when disabled.

## Milestones
1. Core raw `.wat` EVM modules + Z3 formal verification suite (`VERIFICATION.md`, 0 failing proofs!) + unit tests passing on Cloudflare.
2. Parallel `guillotine-wasm-eest` runner passing **66,652 / 66,652** EEST `tests@v21.0.3` Frontier–Osaka cases on Cloudflare (adaptive + Tier 0 + Tier 1).
3. `guillotine-wasm-bench` CLI with exact JSON contract + `--trace` + `--trace-profile`, verified at **90 / 90 exact parity** vs Zig `/tmp/bins/guillotine-compare`.
4. Aggressive raw-Wasm optimization (Wasm tail-call `return_call_indirect`, `i64` TOS in 4 Wasm locals, SIMD `v128` where helpful, superinstruction fusions, flat linear-memory SlotStore, verifying every optimization with Z3!) + `BENCHMARKS.md` + `README.md` pushed to `main` via `jj`.
