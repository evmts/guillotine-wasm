# Architecture

`guillotine-wasm` is one WebAssembly module assembled from `src/*.wat` plus a thin native host. This page describes the module's layout and control flow. `host/abi.h` is the authoritative host contract.

## Build

`scripts/build.sh` concatenates `src/*.wat` in name order inside one `(module ...)` and assembles it with `wasm-tools parse`. It produces two binaries:

| Binary | Contents |
| --- | --- |
| `build/guillotine.wasm` | the core |
| `build/guillotine_trace.wasm` | the same source with every `;;@T` line enabled: step and profile hooks that call `host.trace_step` and `host.prof` |

The timed benchmark loop loads only the first, so tracing adds no code to it.

Required Wasm features: tail calls, SIMD, bulk memory, multi-value, wide arithmetic (`i64.add128`, `i64.sub128`, `i64.mul_wide_u`).

## Linear memory

One 4 GiB memory with fixed regions. Fixed record allocations trap on exhaustion. Schedule allocation can fail and leave code in Tier 0. `verify/safety.py` checks region ordering and selected allocation paths.

```
0x00010000  ENV, TX, RESULT blocks          host <-> core (host/abi.h)
0x00020000  STATIC                          opcode tables, constants, scratch, machine record
0x00100000  CTX      frame save areas       256 bytes per call depth
0x00200000  STACK    EVM stack slab         one contiguous region for every nested frame
0x02400000  IO       host scratch           calldata, access lists, load buffers
0x04000000  AIDX     account index          open addressing, grows by doubling
0x05000000  ACCT     account records        96 bytes each, never move
0x10000000  SIDX     slot index
0x12000000  SLOT     storage slot records   144 bytes each, all accounts in one table
0x30000000  JOURNAL  undo log               40-byte (address, length, old bytes) entries
0x40000000  LOGS     RLP-encoded logs
0x48000000  RET      return data buffer     one buffer: only the running frame's is live
0x50000000  PCODE    persistent code cache  code objects and their schedules, keyed by hash
0x70000000  TCODE    per-transaction code   init code, deployed code, their schedules
0x80000000  MEM      EVM memory slab        a child frame's memory starts where its parent's ends
0xffff0000  end
```

## Data model

- **U256**: four `i64` limbs, least significant first. Stack words and record fields are stored that way; MLOAD, MSTORE and PUSH convert to and from big-endian with a 16-byte SIMD shuffle.
- **Account record**: address, balance, nonce, code object pointer, flags (exists, warm, created, destroyed, touched), head of its slot list.
- **Slot record**: key, current value, original value, transient value, owner, warm flag. A 64-entry memo at `0x34000` indexes by the low six key bits. Hits compare the owner and full key, then read the live record. World reset clears the memo. One probe of the slot index answers SLOAD, SSTORE, TLOAD, TSTORE and the EIP-2929 access check.
- **Journal**: every state write first saves the old bytes. A revert replays the journal backwards to the frame's mark. Records are never freed inside a transaction, so journal entries can hold raw pointers.
- **Code object**: length, cached hash, heat counter, schedule pointer, then the bytes followed by 64 zero bytes, so reading a PUSH immediate past the end needs no bounds check.

## Execution

`$invoke` (58_interp_call.wat) handles one message call or creation: depth and balance checks, journal mark, value transfer, precompile or code execution, code deposit, rollback. `$execute` saves the caller's frame globals, sets up the callee's, and calls `$run`.

`$run` (59_run.wat) is the interpreter loop. Its state is `ip` (current schedule item), `sp`, `gas`, and the top stack word in four locals. Each item is 8 bytes `{h: u16, a: u16, b: u32}`; `h` selects a handler through one `br_table`.

- Hot handlers are inline in the loop.
- Other handlers are functions in the table `$T`. The loop passes them the state as arguments; they write the state for the next item to the machine record (`$next`) or end the frame.
- The out-of-line dispatch path saves state to the machine record and reloads it after the call to limit register spills. Inline arithmetic can call wide helpers directly.

### Tier 0

The `T0NEXT` handler decodes the opcode at `$pc`, checks `depth - need <= span` and the static gas against `OPTAB` (built per fork by `$init_tables`), writes the opcode to a scratch item and dispatches it. PUSH and JUMPDEST run inside `T0NEXT`.

A taken jump validates its target locally (`$is_boundary`, 42_jumpdest.wat): step back through bytes that could be a PUSH covering the target until none remains within 32 bytes, then decode forward. A 16-entry per-frame cache remembers proven targets. Each taken jump adds heat to the code object.

### Tier 1

When a code object's heat reaches one unit per 512 bytes it gets a schedule: a map from code offset to item index (or a visit countdown) and space for items. An entry is compiled on its third visit (`$visit`, `$region` in 60_fusion.wat); until then it keeps running in Tier 0. A frame moves between tiers at jumps.

`$region` compiles from an entry to the next unconditional exit, already compiled JUMPDEST, or conditional jump at least 128 bytes in:

- Every basic block starts with a `BEGIN` item holding the words the block needs, its peak growth and its static gas. One comparison pair checks the stack for the whole block and one subtraction charges its gas. Blocks end at opcodes that observe gas (GAS, SSTORE, calls, creates) and at control flow.
- Static jump targets are resolved at compile time. A landing runs the target's `BEGIN` check inline.
- Opcode sequences fuse into superinstructions; the list is at the top of 60_fusion.wat. A fused item accounts for each of its opcodes in the block's gas and stack bounds. `DUP1_SWAP2_MUL` specializes small products. `PUSH_SWAP1_DIV` stores a reciprocal in a second item for nonzero u32 divisors and corrects the high product for u64 dividends.

### Tier modes

`ENV_TIER_MODE` selects adaptive (default), Tier 0 only, or Tier 1 forced (every entry compiles on first visit). The EEST runner passes in all three.

## Arithmetic

- ADD, SUB, comparisons, bitwise operations and shifts are branch-free limb code, inline in `$run`.
- MUL sums 64x64->128 partial products by column (`i64.mul_wide_u`, `i64.add128`).
- DIV, MOD, SDIV, SMOD, ADDMOD, MULMOD use `$divrem_core`, a Knuth D with reciprocal digit estimates. Its output is never trusted: the caller reloads quotient and remainder, recomputes `q * d + r` with the verified multiplier, and traps unless it equals the dividend and `r < d`. Operands that fit 64 bits take exact fast paths.

## Hashing and precompiles

Keccak-256 and RIPEMD-160 run in the core. Keccak has an empty digest shortcut and direct 32- and 64-byte block setup. SHA-256 uses OpenSSL via the crypto import. Identity is a memory copy. ECRECOVER, MODEXP, BN254, BLAKE2F, KZG, BLS12-381 and P256VERIFY are host imports (`host/pre.c`) linked against secp256k1, GMP, mcl, c-kzg, blst and OpenSSL.

## Host

`host/` embeds the module with the Wasmtime C API: `guillotine-wasm-eest` (parallel state-test runner, computes the state root from the account and slot records), `guillotine-wasm-bench` (benchmark CLI with `--trace` and `--trace-profile`), and `guillotine_wasm_tests`. The host handles precompile pricing for imported functions and embeds the core. In particular, it loads JSON, writes the ENV and TX blocks, recovers signers, and checks results.
