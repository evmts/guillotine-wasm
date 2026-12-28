# `guillotine-wasm`

> **Note:** `guillotine-wasm` passes all official Ethereum state tests (66,652 / 66,652 EEST `tests@v21.0.3`, Frontier through Osaka). It is hand-written in raw WebAssembly text (`.wat`) with Z3 formal verification. Its primary purpose is as an experimental cross-language testbed to benchmark, cross-pollinate optimizations, and help improve the official Zig implementation ([`evmts/guillotine`](https://github.com/evmts/guillotine)). It is MIT-licensed, and anyone is welcome to fork it.

The Guillotine EVM interpreter, written by hand in WebAssembly text format. No C, Rust, Zig or Go is compiled to Wasm: every opcode, the 256-bit arithmetic, Keccak-f[1600], RIPEMD-160, memory, gas metering, the journaled state tables and both interpreter tiers are `.wat` source in `src/`, assembled with `wasm-tools parse`. The SHA-256 precompile uses OpenSSL through the native crypto import.

## Status

| Check | Result |
| --- | --- |
| EEST `tests@v21.0.3` state tests, adaptive tiers | 66,652 / 66,652 |
| EEST, Tier 0 only | 66,652 / 66,652 |
| EEST, Tier 1 forced | 66,652 / 66,652 |
| 45-workload parity vs Zig `guillotine-compare` (warm and cold) | 90 / 90 exact (gas, success, output) |
| Speed vs Zig `guillotine` (geometric mean, above 1.00x is faster) | 0.756x warm, 0.728x cold ([BENCHMARKS.md](BENCHMARKS.md)) |
| Z3 proofs | [184 UNSAT checks and their assumptions](VERIFICATION.md) |

## How it runs

- **Tier 0** decodes one opcode at a time and checks stack and static gas against a per-fork table. Jump targets are validated by a local 32-byte backward proof instead of a scan from offset zero, so code that runs once is never analyzed.
- **Tier 1** compiles a region on its third visit into a flat schedule of 8-byte items. Each basic block starts with one item that checks the stack and charges the block's static gas; opcode sequences fuse into superinstructions (`PUSH+OP`, `DUPn+OP`, `DUP_DUP_LT_PUSH_JUMPI`, `MLOAD_PUSH_SAR`, `DUP1_SWAP2_MUL`, `PUSH_SWAP1_DIV`).
- **One loop function** (`59_run.wat`) dispatches schedule items through a `br_table` with the hot handlers inline and the top stack word in four `i64` locals. Colder handlers are functions in a table.
- **State** lives in flat linear-memory tables: a 64-entry memo pointing into one slot table for all accounts (current, original, transient value and warmth in one probe), a journal of (address, old bytes) entries, and bump arenas for code and schedules. The regions are fixed and bounds-checked.
- **Division is self-certifying**: a fast Knuth core computes quotient and remainder, then the verified multiplier recomputes `q * d + r` and the code traps unless it matches. Z3 proves that any returned result is exact.
- **Tracing**: `guillotine-wasm-bench --trace` writes EIP-3155 NDJSON and `--trace-profile` writes dispatch, tier and fusion counters. Both use a second, instrumented build of the core, so the timed build carries no tracing code.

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
  65_hash.wat        unused scalar SHA-256 source, RIPEMD-160
  70_tx.wat          transaction validation and execution, exports
host/                thin C host on the Wasmtime C API: CLI, JSON loading, timing,
                     the crypto precompile imports, state-root check
verify/              Z3 proofs over the validated build’s WAT instructions
scripts/             cf_run.sh (Cloudflare container runner), build.sh, test.sh
```

The source of truth is `src/*.wat`. A few mechanical stretches (the unrolled Keccak round, constant tables, the fixed handler parameter list, the `br_table` block ladder) were typed with throwaway text-expansion scripts; nothing is compiled from another language and the build reads only the `.wat` files.

The standalone R2 helper (`scripts/r2_put.mjs`) uses a single PUT through 32 MiB
and multipart uploads above that size. If the source shrinks during a read, it
reports an unexpected EOF and skips completion. Retry with a stable file.
`node --test tests/r2_put.test.mjs` exercises the helper with a mock transport.

## Build and test

Everything runs in a Cloudflare container; nothing is built on the development machine.

```bash
NEED_EEST=1 NEED_BENCH=1 ./scripts/cf_run.sh ./scripts/test.sh
```

For the correctness suite without the optional reference benchmarks, use `NEED_EEST=1 ./scripts/cf_run.sh ./scripts/test.sh`. A missing Wasm toolchain, native dependency bundle or EEST fixture archive (HTTP 404) triggers a build or download inside Cloudflare using checksum-verified upstream archives. Other HTTP errors fail the job.

The core suite includes an MCOPY oracle for 588 edge combinations and 256 seeded cases in each tier. Each program runs at exact gas and one gas short. Successful runs return all of memory for comparison with a pre-copy byte snapshot. The tests also check the transaction status, gas used, gas remaining and output on failure.

`test.sh` assembles the core, runs the mandatory Z3 gate, builds the host, runs the unit tests (every opcode vector as bytecode in all three tier modes), compares tiers on 20,000 generated programs, runs EEST in the three tier modes, checks the trace output, and checks 90/90 parity against the Zig reference.

To try one workload from a clean checkout, run this block from the repository root with the Cloudflare runner configured. Each job has its own filesystem, so the same job uses the included [counter workload](tests/counter.json), verifies the core, builds the host and runs all three examples.

```bash
./scripts/cf_run.sh '
  ./scripts/verify_formal.sh &&
  ./scripts/build_host.sh &&
  ./build/guillotine-wasm-bench --workload tests/counter.json --engine guillotine-wasm --mode warm &&
  ./build/guillotine-wasm-bench --workload tests/counter.json --trace - &&
  ./build/guillotine-wasm-bench --workload tests/counter.json --mode warm --trace-profile -
'
```

After the build output, look for one JSON timing record, a line per opcode ending with a `"summary":true` record, then one JSON profile. The `-` destination sends both trace formats to standard output.

## Checking documented behavior

The [host integration tests](host/test.c) need the compiled Wasm module. The [test script](scripts/test.sh) assembles that module before building the host and running the [core suite](tests/core_tests.sh). Building just the host leaves the core tests without a module to load. Use the command below for a run without the external benchmark corpus.

Run the selected checks in a Cloudflare Container from the repository root.

```sh
./scripts/cf_run.sh './scripts/test.sh'
```

Update this page in the same change as a [linked test](.smithers/doc-tests.json). The [Smithers check](https://github.com/smithersai/action/blob/201f5da6e2334d60b13ad220f33c391a5403cbab/docs/impact.md) on GitHub checks that dependency. Compilation and test execution stay in Cloudflare.
