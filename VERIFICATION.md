# Verification of the raw Wasm core

Cloudflare job `0adf84faad9a4b6c8e0c5175` on 2026-12-28 returned **184 UNSAT, zero SAT and zero unknown** with Z3 5.5.0. The count includes individual cases, induction steps and helper lemmas. It measures the obligations below. It does not establish whole-interpreter correctness.

## Reproduce

```sh
./scripts/cf_run.sh ./scripts/verify_formal.sh
NEED_EEST=1 NEED_BENCH=1 ./scripts/cf_run.sh 'SAMPLES=21 WARMUP=3 ./scripts/test.sh'
```

The second command runs the first gate before host tests. The gate rebuilds and validates the modules, runs Python with assertions enabled and saves `build/proofs.log` in the container. Each solver gets 90 seconds. A counterexample, timeout, unknown result, failed structural assertion or unsupported executed instruction fails the gate. The table reports solver creation through check, rounded to milliseconds. A displayed zero means less than half a millisecond. Assembly, symbolic execution and Python expression construction are outside these timings.

## Evidence and assumptions

`verify/wat.py` reads the concatenated **normal build input** `build/guillotine.wat` used by wasm-tools. It extracts functions, constants and the dispatch ladder. It executes selected instruction trees on symbolic locals, operand stacks, globals and memory, splitting branches by their predicates. Wasm shifts mask counts and integer operations wrap at the instruction width. The harness uses concrete disjoint memory locations for many objects and symbolic reads for arbitrary code and stack contents. Some proofs start or stop inside a function. Structural checks guard the selected instruction slices. Z3 checks the negation of each claim. Concrete instruction checks can simplify to constants before search.

The trusted base includes the parser and instruction models, Python harness, Z3, assembler and runtime. The suite does not check binary translation, Cranelift machine code, the trace build, host crypto, or all callers of each contract. Explicit summaries replace calls at proof boundaries. Composition of separately checked lemmas and the induction arguments below is by inspection.

| Source under `src/` | Proof module under `verify/` | Property and scope |
| --- | --- | --- |
| 10_u256.wat, 56_interp_arith.wat, 59_run.wat | prove.py | Four little-endian i64 limbs against 256-bit arithmetic, comparisons, logical operations, shifts, BYTE, SIGNEXTEND and CLZ. Helper shifts and byte indices are in range. Opcode checks cover the outer guards. |
| 10_u256.wat | product.py | Low 256 and full 512 product, partial-product distribution, carries and intermediate bounds. |
| 10_u256.wat | division.py | Zero, native, single-limb and wide cases, signed magnitude conversion, ADDMOD and MULMOD reduction. Correctness on return. |
| 40_gas.wat, 41_memory.wat | safety.py | Word rounding, exact quadratic cost, monotonicity, growth, zero fill, offset guards and gas subtraction. |
| 41_memory.wat, 57_interp_env.wat | copies.py | Padded copy and fill ranges, MCOPY expansion calls, failure exits, dynamic fee and stack handoff. |
| 42_jumpdest.wat | jump.py | Backward scan invariant, anchor descent and shared forward decoder for instruction boundaries. |
| 00_header.wat, 30_state.wat, 60_fusion.wat | safety.py | Fixed region ordering, capacity, allocation guards, slot memo and schedule sizing. |
| 50_optab.wat, 60_fusion.wat, 59_run.wat | safety.py | Table initialization, block summary induction, packed BEGIN and inline landing checks. |
| 60_fusion.wat, 59_run.wat | analyzer.py, fusion.py, prove.py | Selection examples for 42 named fusions and ten SWAP1 rewrites, symbolic handler effects and reciprocal arithmetic. |
| 20_keccak.wat | safety.py | Empty digest and single-block state for 32 and 64 bytes up to the common permutation. |

### Arithmetic certificates

With radix R = 2⁶⁴, the product proof lifts the multiplier instructions to integers. A digit product lies in [0, (R−1)²]. A split of z with high part h has low part z−Rh. The carry checks bound each wide operation and the congruence checks allow arbitrary scalar wrap counts. Distributivity connects the sum of shifted products to the input words. The full product is below 2⁵¹².

For nonzero d, equality qd + r = n with 0 ≤ r < d uniquely identifies unsigned quotient and remainder. The checks allow arbitrary proposals from `$divrem_core` and `$div128`. They check multiplier operands, successful certificate paths and returned limbs. The wide reduction retains 769 bits for two abstract products and the remainder. Signed division applies the unsigned result to magnitudes and restores signs modulo 2²⁵⁶, including MIN / −1. Modular operations pass the full sum or product to reduction when needed. Native paths use Wasm unsigned division and remainder. These are partial-correctness proofs. They leave estimator termination, absence of traps for good inputs and estimator scratch-memory discipline outside the model.

### Boundary induction

For bytecode in a valid buffer and target t ≤ 2³²−33, start the backward walk at t. The search checks distances 1 through min(at, 32). Its step either finds a possible instruction covering at or rules out that distance and advances. Any forward decode crossing at would start within that window because an instruction consumes at most 33 bytes. Thus no candidate implies a true boundary. A candidate can itself be data, so the walk decreases at and eventually anchors or falls back to zero. The suffix is structurally identical to `$is_boundary_scan`. Each step advances by the reference opcode length until it reaches or crosses t. Starting at a true boundary gives the same answer in both directions as decoding from zero. The caller separately checks code length and the JUMPDEST byte.

### Size and block invariants

Word rounding assumes n < 2³⁴. For 0 ≤ w < 2²⁹ the lifted cost instructions compute 3w + floor(w²/512) without unsigned overflow. Growth assumes a valid aligned old size and an increasing end ≤ 2³³. The cost summary uses monotonicity and checks both arguments. On success the delta fits available gas and the new range fits the slab. Failure preserves size and returns the error sentinel.

The fixed 65,536-page layout includes room for 1,026 context records and 1,025 stacks of 1,024 words. Allocation checks start with valid cursors, code allocation requests up to 2³¹ bytes and schedule lengths up to 49,152 bytes. Memo hits assume a live slot pointer and compare owner and all key limbs. These checks cover the listed allocation paths and layout. They do not prove every load and store in the module safe.

For entry depth 0…1024, the block invariant is depth ≥ need and depth + peak ≤ 1024. Appending a row intersects this condition with that opcode's input and output bounds and adds its fee. The step assumes need, peak and absolute delta ≤ 2²⁴, prior gas ≤ 950,000 and stack change −16…1. Closing and reading a block assumes a 20-bit fee and nonnegative signed i64 gas. Both entry paths check the same predicate and deduct exactly the fee on acceptance. Opcode metadata supplies prices. The table checks cover row bounds and initialization, leaving independent fork pricing and reachability of the summary bounds to integration tests.

### Bulk copy contracts

`copy.padded` checks the exact sequence and arguments of `memory.copy` and `memory.fill` for symbolic i32 base pointers, source length, requested length and a 256-bit source offset. The prefix is the smaller of the request and the available bytes. An out-of-range offset gives an empty prefix. A zero fill covers the remaining suffix.

`copy.mcopy` runs the handler with symbolic stack words and independent signed gas results for each `$mem_touch` call. It checks both calls' complete arguments, short-circuiting on a negative result, and rejection when the remaining gas cannot cover the per-word fee. A successful path must emit the copy with the correct source and destination, pop three words and hand off the remaining gas.

These checks model bulk operations as events in Wasm i32 address arithmetic. They assume valid buffers for nonempty copies, an admitted length that fits i32 after successful expansion, and Wasm's overlapping-copy semantics. They check neither the copied bytes nor the implementation of the Wasm runtime. The separate `mem_touch` and `mem_grow` proofs cover the expansion helpers. A real Wasmtime test independently checks the returned memory image.

To check sensitivity, run `./scripts/cf_run.sh './scripts/build.sh && python3 -Bu verify/copy_controls.py'`. Each isolated edit is assembled and validated before proof. An incorrect fill byte, word price or stack adjustment must produce a solver counterexample in the relevant contract. A build failure or solver timeout fails the control.

### Fusion contracts

`region.N` executes one selection iteration for handler ID N, checking the ordered opcode charges, emitted operands and successor. It uses active opcode rows and summaries for immediate decoding and destination resolution. Pattern choices include PUSH4 with symbolic data, PUSH20 for the mask, selected DUP depths and a three-POP run. This samples source spellings, widths and depths. It does not quantify over every possible byte stream, fork or scheduling history.

`run.*` checks the selected dispatch slices against sequential stack, value, memory or branch effects under valid stack and schedule assumptions. Memory growth, wide arithmetic and jump handoffs are separate contracts. For reciprocal division, R = inv·d + e with 1 ≤ e ≤ d and x·inv = qR + lo. Then R(x−qd) = xe + lo·d < 2Rd, so one conditional subtraction suffices. The wide case uses certified division. Fuzzing and EEST exercise the composition of selection, dispatch and external effects.

## Individual solver results

Every row returned UNSAT. The copy timings come from the 2026-12-28 run above. Earlier timings are retained from Cloudflare job `c8c98017169aa4a657669cef` on 2026-12-06. Handler names following `$run` identify dispatch slices. Capitalized names following `$region` identify emitted items.

| Obligation | WAT target | Seconds |
| --- | --- | ---: |
| `region.261` | `$region / POP_RUN` | 0.002 |
| `region.262` | `$region / PUSH_JUMP` | 0.001 |
| `region.263` | `$region / PUSH_JUMPI` | 0.001 |
| `region.264` | `$region / ISZERO_PUSH_JUMPI` | 0.001 |
| `region.265` | `$region / LT_PUSH_JUMPI` | 0.001 |
| `region.266` | `$region / GT_PUSH_JUMPI` | 0.001 |
| `region.267` | `$region / EQ_PUSH_JUMPI` | 0.001 |
| `region.268` | `$region / AND_MASK160` | 0.001 |
| `region.270` | `$region / SWAP1_POP` | 0.001 |
| `region.271` | `$region / PUSH_MLOAD` | 0.001 |
| `region.272` | `$region / PUSH_MSTORE` | 0.001 |
| `region.273` | `$region / MLOAD_PUSH_SAR` | 0.001 |
| `region.274` | `$region / DUP_ADD_MLOAD` | 0.001 |
| `region.275` | `$region / DUP_DUP_LT_PUSH_JUMPI` | 0.001 |
| `region.276` | `$region / DUP_DUP_GT_PUSH_JUMPI` | 0.001 |
| `region.277` | `$region / DUP_DUP_EQ_PUSH_JUMPI` | 0.001 |
| `region.278` | `$region / DUP_ISZERO_PUSH_JUMPI` | 0.001 |
| `region.279` | `$region / DUP1_SWAP2_ADD` | 0.001 |
| `region.306` | `$region / DUP1_SWAP2_MUL` | 0.001 |
| `region.307` | `$region / PUSH_SWAP1_DIV` | 0.001 |
| `region.280` | `$region / PUSH_ADD` | 0.001 |
| `region.296` | `$region / DUP_ADD` | 0.001 |
| `region.281` | `$region / PUSH_SUB` | 0.001 |
| `region.297` | `$region / DUP_SUB` | 0.001 |
| `region.282` | `$region / PUSH_MUL` | 0.001 |
| `region.298` | `$region / DUP_MUL` | 0.001 |
| `region.283` | `$region / PUSH_AND` | 0.001 |
| `region.299` | `$region / DUP_AND` | 0.001 |
| `region.284` | `$region / PUSH_OR` | 0.001 |
| `region.300` | `$region / DUP_OR` | 0.001 |
| `region.285` | `$region / PUSH_XOR` | 0.001 |
| `region.301` | `$region / DUP_XOR` | 0.001 |
| `region.286` | `$region / PUSH_LT` | 0.001 |
| `region.302` | `$region / DUP_LT` | 0.001 |
| `region.287` | `$region / PUSH_GT` | 0.001 |
| `region.303` | `$region / DUP_GT` | 0.001 |
| `region.288` | `$region / PUSH_EQ` | 0.001 |
| `region.304` | `$region / DUP_EQ` | 0.001 |
| `region.289` | `$region / PUSH_SHL` | 0.001 |
| `region.290` | `$region / PUSH_SHR` | 0.001 |
| `region.292` | `$region / PUSH_SAR` | 0.001 |
| `region.305` | `$region / SWAP1_SUB` | 0.001 |
| `region.1` | `$region / ADD` | 0.001 |
| `region.2` | `$region / MUL` | 0.001 |
| `region.17` | `$region / GT` | 0.001 |
| `region.16` | `$region / LT` | 0.001 |
| `region.19` | `$region / SGT` | 0.001 |
| `region.18` | `$region / SLT` | 0.001 |
| `region.20` | `$region / EQ` | 0.001 |
| `region.22` | `$region / AND` | 0.001 |
| `region.23` | `$region / OR` | 0.001 |
| `region.24` | `$region / XOR` | 0.001 |
| `run.jump_s` | `$run / $jump_s` | 0.002 |
| `run.jumpi_s` | `$run / $jumpi_s` | 0.014 |
| `run.iszero_jumpi` | `$run / $iszero_jumpi` | 0.007 |
| `run.lt_jumpi` | `$run / $lt_jumpi` | 0.057 |
| `run.gt_jumpi` | `$run / $gt_jumpi` | 0.073 |
| `run.eq_jumpi` | `$run / $eq_jumpi` | 0.025 |
| `run.dup_iszero_jumpi` | `$run / $dup_iszero_jumpi` | 0.029 |
| `run.dup_dup_lt_jumpi` | `$run / $dup_dup_lt_jumpi` | 0.189 |
| `run.dup_dup_gt_jumpi` | `$run / $dup_dup_gt_jumpi` | 0.198 |
| `run.dup_dup_eq_jumpi` | `$run / $dup_dup_eq_jumpi` | 0.169 |
| `run.popn` | `$run / $popn` | 0.018 |
| `run.push_mload` | `$run / $push_mload` | 0.025 |
| `run.push_mstore` | `$run / $push_mstore` | 0.018 |
| `run.mload_push_sar` | `$run / $mload_push_sar` | 0.036 |
| `run.dup_add_mload` | `$run / $dup_add_mload` | 0.570 |
| `run.mul` | `$run / $mul` | 0.001 |
| `run.dup_mul` | `$run / $dup_mul` | 0.001 |
| `run.imm_mul` | `$run / $imm_mul` | 0.323 |
| `run.dup1_swap2_mul` | `$run / $dup1_swap2_mul` | 0.815 |
| `reciprocal.identity` | `$region + $run / $push_swap1_div` | 0.001 |
| `reciprocal.error` | `$region + $run / $push_swap1_div` | 0.008 |
| `reciprocal.correct` | `$region + $run / $push_swap1_div` | 0.007 |
| `run.push_swap1_div` | `$run / $push_swap1_div` | 0.073 |
| `reduce8.check84` | `$reduce8 / $check84` | 7.132 |
| `div.zero` | `$udivrem` | 0.008 |
| `div.native` | `$udivrem` | 0.005 |
| `div.wide` | `$udivrem` | 0.460 |
| `div.single` | `$udivrem` | 0.517 |
| `sdiv.sign` | `$sdivrem` | 1.783 |
| `mod.zero` | `$udivrem` | 0.007 |
| `mod.native` | `$udivrem` | 0.005 |
| `mod.wide` | `$udivrem` | 0.580 |
| `mod.single` | `$udivrem` | 0.971 |
| `smod.sign` | `$sdivrem` | 2.502 |
| `addmod.zero` | `$addmod` | 0.007 |
| `addmod.native` | `$addmod` | 0.016 |
| `addmod.wide` | `$addmod` | 0.084 |
| `mulmod.zero` | `$mulmod` | 0.005 |
| `mulmod.native` | `$mulmod` | 0.007 |
| `mulmod.single` | `$mulmod` | 0.015 |
| `mulmod.wide` | `$mulmod` | 0.007 |
| `backstep.init` | `$backstep` | 0.001 |
| `backstep.step` | `$backstep` | 0.014 |
| `boundary.init` | `$is_boundary + $is_boundary_scan` | 0.001 |
| `boundary.descent` | `$is_boundary + $is_boundary_scan` | 0.019 |
| `boundary.decode` | `$is_boundary + $is_boundary_scan` | 0.012 |
| `words` | `$words` | 0.003 |
| `mem_cost.exact` | `$mem_cost` | 0.004 |
| `mem_cost.monotone` | `$mem_cost` | 0.010 |
| `mem_grow` | `$mem_grow` | 0.029 |
| `regions` | `00_header.wat memory and region globals` | 0.001 |
| `jpush.alloc` | `$jpush` | 0.007 |
| `account.alloc` | `$account` | 0.007 |
| `slot.alloc` | `$slot` | 0.008 |
| `TCODE.alloc` | `$code_alloc` | 0.017 |
| `PCODE.alloc` | `$code_alloc` | 0.019 |
| `blk_use.induction` | `$blk_use` | 0.556 |
| `blk_close.begin` | `$blk_close + $run / $begin` | 0.060 |
| `blk_close.land` | `$blk_close + $run / $land` | 0.030 |
| `slot.memo.index` | `$slot` | 0.004 |
| `slot.memo.hit` | `$slot` | 0.006 |
| `slot.memo.reset` | `$world_reset` | 0.003 |
| `opbase.bounds` | `$OPBASE data / $init_tables` | 0.001 |
| `init_tables` | `$init_tables` | 0.261 |
| `copy.padded` | `$copy_padded` | 0.048 |
| `copy.mcopy` | `$op_mcopy` | 0.130 |
| `mem_touch` | `$mem_touch` | 0.016 |
| `mem_word` | `$mem_word` | 0.010 |
| `TCODE.code` | `$code_new` | 0.043 |
| `PCODE.code` | `$code_new` | 0.075 |
| `sched_new.size` | `$sched_new` | 0.038 |
| `keccak.empty` | `$keccak_absorb` | 0.001 |
| `keccak.pad32` | `$keccak_absorb` | 0.001 |
| `keccak.pad64` | `$keccak_absorb` | 0.001 |
| `mul.distribute` | `$mul256 + $mul512` | 0.001 |
| `mul.bounds` | `$mul256 + $mul512` | 0.006 |
| `mul256.carries` | `$mul256` | 0.010 |
| `mul256` | `$mul256` | 0.001 |
| `mul512.carries` | `$mul512` | 0.050 |
| `mul512` | `$mul512` | 0.001 |
| `add256` | `$add256` | 0.119 |
| `sub256` | `$sub256` | 0.818 |
| `lt256` | `$lt256` | 0.042 |
| `slt256` | `$slt256` | 0.047 |
| `neg256` | `$neg256` | 0.060 |
| `shl256` | `$shl256` | 4.038 |
| `shr256` | `$shr256` | 3.790 |
| `sar256` | `$sar256` | 5.920 |
| `byte256` | `$byte256` | 0.044 |
| `signext256` | `$signext256` | 0.548 |
| `op_signextend` | `$op_signextend` | 0.593 |
| `clz256` | `$clz256` | 0.027 |
| `run.add` | `$run / $add` | 0.211 |
| `run.sub` | `$run / $sub` | 0.461 |
| `run.lt` | `$run / $lt` | 0.059 |
| `run.gt` | `$run / $gt` | 0.044 |
| `run.eq` | `$run / $eq` | 0.006 |
| `run.and` | `$run / $and` | 0.002 |
| `run.or` | `$run / $or` | 0.001 |
| `run.xor` | `$run / $xor` | 0.001 |
| `run.slt` | `$run / $slt` | 0.040 |
| `run.sgt` | `$run / $sgt` | 0.041 |
| `run.iszero` | `$run / $iszero` | 0.005 |
| `run.shl` | `$run / $shl` | 3.872 |
| `run.shr` | `$run / $shr` | 3.920 |
| `run.sar` | `$run / $sar` | 5.508 |
| `run.byte` | `$run / $byte` | 0.078 |
| `run.not` | `$run / $not` | 0.001 |
| `run.imm_add` | `$run / $imm_add` | 0.024 |
| `run.imm_sub` | `$run / $imm_sub` | 0.084 |
| `run.imm_lt` | `$run / $imm_lt` | 0.005 |
| `run.imm_gt` | `$run / $imm_gt` | 0.005 |
| `run.imm_eq` | `$run / $imm_eq` | 0.005 |
| `run.imm_and` | `$run / $imm_and` | 0.001 |
| `run.imm_or` | `$run / $imm_or` | 0.001 |
| `run.imm_xor` | `$run / $imm_xor` | 0.001 |
| `run.imm_shl` | `$run / $imm_shl` | 4.143 |
| `run.imm_shr` | `$run / $imm_shr` | 4.037 |
| `run.imm_sar` | `$run / $imm_sar` | 5.726 |
| `run.dup_add` | `$run / $dup_add` | 0.099 |
| `run.dup_sub` | `$run / $dup_sub` | 0.518 |
| `run.dup_lt` | `$run / $dup_lt` | 0.045 |
| `run.dup_gt` | `$run / $dup_gt` | 0.047 |
| `run.dup_eq` | `$run / $dup_eq` | 0.005 |
| `run.dup_and` | `$run / $dup_and` | 0.002 |
| `run.dup_or` | `$run / $dup_or` | 0.001 |
| `run.dup_xor` | `$run / $dup_xor` | 0.001 |
| `run.dup_index` | `$run / $dup_add shared prefix` | 0.003 |
| `run.mask160` | `$run / $mask160` | 0.001 |
| `run.rsub` | `$run / $rsub` | 0.498 |
| `run.swap1_pop` | `$run / $swap1_pop` | 0.001 |
| `run.dup1_swap2_add` | `$run / $dup1_swap2_add` | 0.104 |
