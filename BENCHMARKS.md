# Benchmarks

All numbers come from one Cloudflare container run (4 vCPU AMD EPYC, 12 GiB) of
`scripts/compare.py`, which times `guillotine-wasm-bench` and the Zig reference
`guillotine-compare` back to back on each of the 45 canonical workloads.

**Speed is relative to Zig `guillotine`: above 1.00x is faster than Zig, below is slower.**

| Mode | Geometric mean | Median | Workloads faster than Zig | Parity |
| --- | ---: | ---: | ---: | ---: |
| warm | 0.712x | 0.716x | 7 / 45 | 45 / 45 |
| cold | 0.671x | 0.699x | 7 / 45 | 45 / 45 |

Every row matches the reference exactly on `success`, `gas_used` and
`output_hex` (90 / 90). Each cell is the median of 21 samples after 3 warmup
runs. The container is a shared machine: repeated runs move single workloads
by 10 to 40 percent, short ones most, and the geometric mean by a few points.
Compare engines inside one run only.

## How to reproduce

```bash
NEED_BENCH=1 ./scripts/cf_run.sh './scripts/build.sh && ./scripts/build_host.sh && SAMPLES=21 WARMUP=3 python3 scripts/compare.py warm cold'
```

`warm` keeps compiled Tier 1 schedules across samples, the state of a node
that has run the contracts before. `cold` starts every sample with an empty
code cache, so it includes Tier 0 execution, JUMPDEST proofs and compilation.
Only the message call is timed; loading the pre-state is not.

## Warm mode

| Workload | Gas used | Zig | guillotine-wasm | Speed vs Zig |
| --- | ---: | ---: | ---: | ---: |
| `counter` | 43,363 | 820 ns | 430 ns | 1.91x |
| `airdrop` | 23,435 | 520 ns | 340 ns | 1.53x |
| `deep_call_revert` | 745,513 | 11.72 µs | 7.74 µs | 1.51x |
| `bswap64_opt` | 21,836 | 910 ns | 610 ns | 1.49x |
| `cold_large_contract` | 21,036 | 340 ns | 249 ns | 1.36x |
| `bswap64` | 21,986 | 920 ns | 690 ns | 1.33x |
| `seaport` | 24,051 | 850 ns | 770 ns | 1.10x |
| `precompile_modexp` | 3,699,628 | 1.11 ms | 1.11 ms | 1.00x |
| `uniswap_v2_pair` | 23,568 | 580 ns | 589 ns | 0.98x |
| `loop_create2_deploy` | 1,103,743 | 60.95 µs | 62.11 µs | 0.98x |
| `fiat_token` | 23,445 | 500 ns | 520 ns | 0.96x |
| `usdt` | 41,285 | 3.77 µs | 4.06 µs | 0.93x |
| `precompile_kzg` | 73,988 | 1.00 ms | 1.08 ms | 0.93x |
| `usdc_proxy` | 25,644 | 560 ns | 610 ns | 0.92x |
| `univ2_router` | 22,601 | 640 ns | 770 ns | 0.83x |
| `uniswap_v4_pool_manager` | 100,521 | 5.85 µs | 7.25 µs | 0.81x |
| `aggregation_router_v6` | 321,324 | 162.40 µs | 202.04 µs | 0.80x |
| `precompile_p256verify` | 30,460 | 40.58 µs | 54.50 µs | 0.74x |
| `precompile_bn254_pairing` | 140,120 | 548.34 µs | 748.09 µs | 0.73x |
| `loop_keccak_unique` | 199,200 | 626.91 µs | 857.39 µs | 0.73x |
| `entry_point_v0_7` | 251,245 | 161.61 µs | 221.32 µs | 0.73x |
| `precompile_ecrecover` | 25,676 | 29.05 µs | 39.98 µs | 0.73x |
| `loop_staticcall` | 68,576 | 26.19 µs | 36.58 µs | 0.72x |
| `universal_router` | 116,932 | 41.92 µs | 61.78 µs | 0.68x |
| `loop_transient_storage` | 540,116 | 68.03 µs | 102.90 µs | 0.66x |
| `balancer_vault` | 77,348 | 36.61 µs | 55.46 µs | 0.66x |
| `erc20_transfer` | 13,529,850 | 5.68 ms | 8.62 ms | 0.66x |
| `push0_proxy` | 23,652 | 380 ns | 590 ns | 0.64x |
| `precompile_bls12_381` | 29,320 | 2.92 µs | 4.67 µs | 0.62x |
| `fibonacci` | 84,203 | 13.60 µs | 21.96 µs | 0.62x |
| `uniswap_v3_pool` | 79,765 | 8.91 µs | 14.53 µs | 0.61x |
| `hash_10k` | 2,572,907 | 2.97 ms | 4.97 ms | 0.60x |
| `weth` | 51,318 | 1.77 µs | 3.00 µs | 0.59x |
| `onchain_lm_v2` | 456,640,284 | 142.31 ms | 245.62 ms | 0.58x |
| `loop_memory` | 143,910 | 42.17 µs | 78.05 µs | 0.54x |
| `snailtracer` | 205,087,902 | 32.62 ms | 60.86 ms | 0.54x |
| `burntpix` | 92,399,448 | 20.60 ms | 38.87 ms | 0.53x |
| `loop_storage` | 427,409 | 19.86 µs | 37.96 µs | 0.52x |
| `curve_stableswap` | 157,780 | 36.85 µs | 82.84 µs | 0.45x |
| `curve_3pool` | 55,057 | 7.98 µs | 20.32 µs | 0.39x |
| `factorial` | 87,203 | 8.42 µs | 22.16 µs | 0.38x |
| `succinct_staking` | 49,735 | 4.16 µs | 11.03 µs | 0.38x |
| `loop_arithmetic` | 154,141 | 56.53 µs | 166.05 µs | 0.34x |
| `curve_tricrypto2` | 100,307 | 20.31 µs | 64.28 µs | 0.32x |
| `precompile_sha256` | 61,900 | 1.00 µs | 4.55 µs | 0.22x |

## Cold mode

| Workload | Gas used | Zig | guillotine-wasm | Speed vs Zig |
| --- | ---: | ---: | ---: | ---: |
| `deep_call_revert` | 745,513 | 129.47 µs | 9.03 µs | 14.34x |
| `cold_large_contract` | 21,036 | 460 ns | 180 ns | 2.56x |
| `counter` | 43,363 | 851 ns | 490 ns | 1.74x |
| `airdrop` | 23,435 | 1.25 µs | 910 ns | 1.37x |
| `precompile_p256verify` | 30,460 | 62.67 µs | 48.33 µs | 1.30x |
| `loop_create2_deploy` | 1,103,743 | 64.02 µs | 53.47 µs | 1.20x |
| `aggregation_router_v6` | 321,324 | 322.93 µs | 319.95 µs | 1.01x |
| `precompile_bls12_381` | 29,320 | 3.62 µs | 3.76 µs | 0.96x |
| `fiat_token` | 23,445 | 770 ns | 830 ns | 0.93x |
| `precompile_bn254_pairing` | 140,120 | 562.81 µs | 639.81 µs | 0.88x |
| `seaport` | 24,051 | 1.09 µs | 1.26 µs | 0.86x |
| `weth` | 51,318 | 2.74 µs | 3.18 µs | 0.86x |
| `loop_transient_storage` | 540,116 | 85.00 µs | 103.95 µs | 0.82x |
| `loop_storage` | 427,409 | 35.33 µs | 43.43 µs | 0.81x |
| `universal_router` | 116,932 | 88.93 µs | 109.74 µs | 0.81x |
| `bswap64_opt` | 21,836 | 1.03 µs | 1.29 µs | 0.80x |
| `usdc_proxy` | 25,644 | 1.03 µs | 1.30 µs | 0.79x |
| `uniswap_v2_pair` | 23,568 | 1.32 µs | 1.78 µs | 0.74x |
| `erc20_transfer` | 13,529,850 | 6.22 ms | 8.43 ms | 0.74x |
| `curve_tricrypto2` | 100,307 | 81.70 µs | 113.52 µs | 0.72x |
| `precompile_modexp` | 3,699,628 | 1.12 ms | 1.56 ms | 0.71x |
| `bswap64` | 21,986 | 1.02 µs | 1.46 µs | 0.70x |
| `precompile_kzg` | 73,988 | 826.26 µs | 1.18 ms | 0.70x |
| `precompile_ecrecover` | 25,676 | 22.50 µs | 32.51 µs | 0.69x |
| `entry_point_v0_7` | 251,245 | 218.78 µs | 332.16 µs | 0.66x |
| `succinct_staking` | 49,735 | 18.32 µs | 28.68 µs | 0.64x |
| `burntpix` | 92,399,448 | 23.00 ms | 37.03 ms | 0.62x |
| `snailtracer` | 205,087,902 | 35.59 ms | 58.96 ms | 0.60x |
| `loop_keccak_unique` | 199,200 | 583.48 µs | 967.44 µs | 0.60x |
| `onchain_lm_v2` | 456,640,284 | 141.68 ms | 235.84 ms | 0.60x |
| `loop_staticcall` | 68,576 | 19.79 µs | 33.06 µs | 0.60x |
| `push0_proxy` | 23,652 | 510 ns | 950 ns | 0.54x |
| `balancer_vault` | 77,348 | 63.14 µs | 134.18 µs | 0.47x |
| `usdt` | 41,285 | 4.80 µs | 10.20 µs | 0.47x |
| `fibonacci` | 84,203 | 10.44 µs | 23.02 µs | 0.45x |
| `hash_10k` | 2,572,907 | 3.52 ms | 8.81 ms | 0.40x |
| `curve_stableswap` | 157,780 | 38.23 µs | 97.14 µs | 0.39x |
| `uniswap_v3_pool` | 79,765 | 11.70 µs | 33.21 µs | 0.35x |
| `univ2_router` | 22,601 | 1.37 µs | 4.16 µs | 0.33x |
| `factorial` | 87,203 | 9.00 µs | 31.71 µs | 0.28x |
| `loop_arithmetic` | 154,141 | 53.07 µs | 202.32 µs | 0.26x |
| `uniswap_v4_pool_manager` | 100,521 | 6.20 µs | 24.17 µs | 0.26x |
| `curve_3pool` | 55,057 | 12.05 µs | 49.28 µs | 0.24x |
| `loop_memory` | 143,910 | 33.91 µs | 140.26 µs | 0.24x |
| `precompile_sha256` | 61,900 | 1.06 µs | 6.44 µs | 0.17x |

## Per-opcode cost

`tests/microbench.py` runs 2,000 iterations of one opcode sequence and reports
nanoseconds per iteration above an empty counting loop (the `empty` row is the
loop itself). Warm mode, same container, Zig in the right column. Negative or
near-zero cells are below the noise floor.

| Sequence | guillotine-wasm | Zig |
| --- | ---: | ---: |
| `empty` | 7.8 ns | 3.1 ns |
| `push_pop` | 2.3 ns | 0.9 ns |
| `add` | 4.1 ns | 3.4 ns |
| `mul` | 11.4 ns | 4.0 ns |
| `div_small` | 5.7 ns | 1.3 ns |
| `div_128` | 24.7 ns | 5.4 ns |
| `div_256` | 76.7 ns | 12.8 ns |
| `div_256_96` | 95.2 ns | 19.6 ns |
| `mod_256_128` | 95.2 ns | 15.6 ns |
| `sdiv` | 17.7 ns | 2.6 ns |
| `addmod` | 23.0 ns | 7.8 ns |
| `mulmod` | 36.3 ns | 3.8 ns |
| `addmod_256` | 133.9 ns | 33.2 ns |
| `mulmod_256` | 163.4 ns | 67.0 ns |
| `exp` | 59.4 ns | 22.4 ns |
| `slt` | 6.0 ns | 3.6 ns |
| `shr` | 6.9 ns | 5.2 ns |
| `byte` | 6.9 ns | 8.5 ns |
| `signextend` | 18.3 ns | 6.2 ns |
| `mstore` | 5.9 ns | 1.6 ns |
| `mload` | 3.1 ns | 3.2 ns |
| `mstore8` | 15.4 ns | 1.1 ns |
| `keccak32` | 440.4 ns | 272.2 ns |
| `keccak64` | 411.2 ns | 297.6 ns |
| `sload` | 28.6 ns | 9.1 ns |
| `sstore` | 34.8 ns | 14.0 ns |
| `tload` | 27.6 ns | 8.4 ns |
| `tstore` | 20.7 ns | 13.1 ns |
| `calldatacopy` | 47.0 ns | 12.2 ns |
| `codecopy` | 29.6 ns | 15.9 ns |
| `calldataload` | 13.9 ns | 5.1 ns |
| `caller` | 5.4 ns | 1.1 ns |
| `timestamp` | 10.5 ns | 3.9 ns |
| `balance_self` | 22.0 ns | 37.8 ns |
| `selfbalance` | 6.8 ns | 16.9 ns |
| `log0` | 62.4 ns | 80.3 ns |
| `dup_swap` | -7.7 ns | -2.8 ns |
| `jump` | 11.6 ns | 0.9 ns |

## What moved the numbers

Each row was measured with both builds in one container (`scripts/ab.sh` for
workloads, `tests/microbench.py` for single opcodes).

| Step | Measured effect |
| --- | --- |
| First working core: one function per handler, `return_call_indirect` dispatch, top of stack in four `i64` parameters | 0.44x warm, 0.47x cold (geometric mean vs Zig). Wasmtime passes only four of the seven handler parameters in registers and every handler pays a prologue and a stack-limit check. |
| One loop function with `br_table` dispatch, hot handlers inline, top of stack in locals | fibonacci 114 µs to 43 µs, factorial 110 µs to 50 µs |
| No local is live across a call inside the loop (state goes to a record before every call and is read back after it), plus the superinstructions `DUPn+OP`, `SWAP1+OP`, `DUP_DUP_cmp_JUMPI`, `DUP_ADD_MLOAD`, `MLOAD_PUSH_SAR`, and the block's BEGIN check folded into the jump that lands on it | factorial 2.09x, onchain_lm_v2 1.69x, entry_point_v0_7 1.51x, snailtracer 1.30x over the previous build; snailtracer dispatches per opcode 0.93 to 0.78 |
| 64-bit fast paths for DIV, MOD, ADDMOD, MULMOD and the certified one-limb division path | `div_128` 55 ns to 24 ns, `addmod` 79 ns to 18 ns, `mulmod` 81 ns to 38 ns |
| Warm runs give every cached contract a schedule (`bench_prime`), as the Zig and C harnesses do | seaport 5.1x, usdc_proxy 1.9x, fiat_token 1.2x |
| Keccak absorbs in place and fixed-size fills are plain stores | removes four runtime library calls per hash and one per frame; within noise on the suite |

## Where the remaining gap is

- **Register allocation of the loop.** Cranelift keeps part of the interpreter
  state (`ip`, three of the four top-of-stack limbs, `gas`) in native stack
  slots inside the 1,200-line loop function, and each `br_table` target gets an
  extra jump. A dispatch costs about 2 ns against about 1 ns in Zig.
- **Wide division.** WebAssembly has no 128-by-64 division, so each quotient
  digit costs two 64-bit divisions or a reciprocal multiply, and every result
  is certified by recomputing `q * d + r` (16 to 32 wide multiplies). That is
  the price of the Z3 proof: `div_256` 77 ns against 13 ns, `mulmod_256`
  163 ns against 67 ns.
- **Out-of-line handlers.** SLOAD, SSTORE, KECCAK256, copies, calls and logs
  leave the loop through an indirect call and reload the state: 8 to 10 ns
  each on top of the work.
- **SHA-256** is scalar WebAssembly; the reference uses SHA-NI
  (`precompile_sha256` 0.2x).
- Calls, creates, reverts and tiny transactions are already at or above the
  reference (`deep_call_revert`, `loop_create2_deploy`, `counter`, `airdrop`).
