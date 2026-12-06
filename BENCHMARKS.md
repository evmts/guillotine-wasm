# Benchmarks

The main tables come from Cloudflare job `c8c98017169aa4a657669cef` (4 vCPU) running
`scripts/compare.py`, which times `guillotine-wasm-bench` and the Zig reference
`guillotine-compare` back to back on each of the 45 canonical workloads.

**Speed is relative to Zig `guillotine`: above 1.00x is faster than Zig, below is slower.**

| Mode | Geometric mean | Median | Workloads faster than Zig | Parity |
| --- | ---: | ---: | ---: | ---: |
| warm | 0.756x | 0.731x | 9 / 45 | 45 / 45 |
| cold | 0.728x | 0.692x | 6 / 45 | 45 / 45 |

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

## Changes measured against the prior core

The clean run fell short of the 0.85–1.00x target in both modes. SHA-256 now takes
1,129 ns warm against Zig's 980 ns. The new path uses OpenSSL through the existing
crypto import. The core retains its hand-written Wasm implementation of Keccak,
with shortcuts for empty, 32-byte and 64-byte inputs. Tier 1 adds
`DUP1_SWAP2_MUL` and `PUSH_SWAP1_DIV` with a precomputed reciprocal and a
wide fallback. The existing fused memory, shift and comparison handlers remain enabled.

A separate paired run used the WAT from `77b67262` and the current WAT with
the same host in one container, 11 samples and three warmups. Ratios here are
**prior time divided by current time**. Both engines matched Zig on all 90 cases.
The aggregate warm gain was 6%. Cold performance was essentially flat.

| Workload | Warm gain | Cold gain |
| --- | ---: | ---: |
| All 45, geometric mean | 1.060x | 0.993x |
| precompile_sha256 | 3.706x | 3.744x |
| factorial | 2.246x | 1.164x |
| loop_arithmetic | 1.263x | 1.616x |
| curve_3pool | 1.199x | 0.845x |
| curve_tricrypto2 | 1.317x | 1.110x |
| loop_storage | 0.629x | 0.718x |
| loop_keccak_unique | 0.681x | 1.043x |
| onchain_lm_v2 | 1.030x | 1.013x |

The storage and unique-key Keccak regressions need further profiling.
Isolating the 64-entry slot memo in five runs of 101 samples each gave median
warm/cold gains of 1.138x/0.987x on storage and 1.093x/1.099x on transient
storage. That experiment does not explain the full-build slowdown.

Cranelift SPEED_AND_SIZE relative to SPEED gave 0.984x warm and 1.052x cold
in a nine-sample experiment with 90/90 parity. The default remains SPEED.
The earlier tail-call experiment below informed the decision to retain
`br_table`. Tail calls were not remeasured in this run.

## Warm mode

| Workload | Gas used | Zig (ns) | guillotine-wasm (ns) | Speed vs Zig |
| --- | ---: | ---: | ---: | ---: |
| `cold_large_contract` | 21,036 | 330 | 110 | 3.000x |
| `counter` | 43,363 | 620 | 270 | 2.296x |
| `deep_call_revert` | 745,513 | 16,110 | 7,591 | 2.122x |
| `airdrop` | 23,435 | 511 | 340 | 1.503x |
| `fiat_token` | 23,445 | 490 | 349 | 1.404x |
| `loop_create2_deploy` | 1,103,743 | 62,810 | 50,370 | 1.247x |
| `bswap64_opt` | 21,836 | 620 | 550 | 1.127x |
| `usdc_proxy` | 25,644 | 780 | 720 | 1.083x |
| `uniswap_v2_pair` | 23,568 | 570 | 550 | 1.036x |
| `precompile_modexp` | 3,699,628 | 1,118,521 | 1,183,201 | 0.945x |
| `usdt` | 41,285 | 3,330 | 3,540 | 0.941x |
| `precompile_kzg` | 73,988 | 949,751 | 1,039,401 | 0.914x |
| `push0_proxy` | 23,652 | 540 | 600 | 0.900x |
| `seaport` | 24,051 | 1,070 | 1,200 | 0.892x |
| `precompile_sha256` | 61,900 | 980 | 1,129 | 0.868x |
| `bswap64` | 21,986 | 931 | 1,080 | 0.862x |
| `universal_router` | 116,932 | 39,910 | 47,489 | 0.840x |
| `uniswap_v4_pool_manager` | 100,521 | 5,730 | 6,960 | 0.823x |
| `precompile_p256verify` | 30,460 | 39,730 | 50,230 | 0.791x |
| `precompile_bn254_pairing` | 140,120 | 494,421 | 641,510 | 0.771x |
| `precompile_bls12_381` | 29,320 | 2,800 | 3,640 | 0.769x |
| `erc20_transfer` | 13,529,850 | 5,640,685 | 7,572,107 | 0.745x |
| `aggregation_router_v6` | 321,324 | 135,291 | 185,021 | 0.731x |
| `entry_point_v0_7` | 251,245 | 131,980 | 185,481 | 0.712x |
| `loop_keccak_unique` | 199,200 | 632,720 | 892,660 | 0.709x |
| `factorial` | 87,203 | 13,040 | 18,669 | 0.698x |
| `hash_10k` | 2,572,907 | 3,280,973 | 4,843,005 | 0.677x |
| `precompile_ecrecover` | 25,676 | 22,011 | 33,710 | 0.653x |
| `weth` | 51,318 | 1,710 | 2,660 | 0.643x |
| `balancer_vault` | 77,348 | 45,620 | 73,370 | 0.622x |
| `succinct_staking` | 49,735 | 3,460 | 5,580 | 0.620x |
| `loop_transient_storage` | 540,116 | 63,410 | 109,800 | 0.578x |
| `onchain_lm_v2` | 456,640,284 | 128,995,294 | 227,069,499 | 0.568x |
| `burntpix` | 92,399,448 | 18,728,656 | 33,805,850 | 0.554x |
| `loop_storage` | 427,409 | 19,160 | 36,810 | 0.521x |
| `snailtracer` | 205,087,902 | 29,131,676 | 57,080,670 | 0.510x |
| `loop_memory` | 143,910 | 38,560 | 80,460 | 0.479x |
| `fibonacci` | 84,203 | 10,120 | 21,970 | 0.461x |
| `univ2_router` | 22,601 | 630 | 1,369 | 0.460x |
| `loop_staticcall` | 68,576 | 18,980 | 42,600 | 0.446x |
| `uniswap_v3_pool` | 79,765 | 6,631 | 15,251 | 0.435x |
| `curve_3pool` | 55,057 | 8,830 | 20,700 | 0.427x |
| `curve_tricrypto2` | 100,307 | 26,290 | 66,420 | 0.396x |
| `loop_arithmetic` | 154,141 | 59,890 | 160,300 | 0.374x |
| `curve_stableswap` | 157,780 | 34,670 | 98,831 | 0.351x |

## Cold mode

| Workload | Gas used | Zig (ns) | guillotine-wasm (ns) | Speed vs Zig |
| --- | ---: | ---: | ---: | ---: |
| `deep_call_revert` | 745,513 | 135,480 | 9,030 | 15.003x |
| `counter` | 43,363 | 910 | 560 | 1.625x |
| `cold_large_contract` | 21,036 | 470 | 320 | 1.469x |
| `airdrop` | 23,435 | 1,300 | 990 | 1.313x |
| `uniswap_v2_pair` | 23,568 | 1,400 | 1,209 | 1.158x |
| `loop_create2_deploy` | 1,103,743 | 58,790 | 57,730 | 1.018x |
| `precompile_ecrecover` | 25,676 | 28,980 | 30,780 | 0.942x |
| `seaport` | 24,051 | 1,090 | 1,170 | 0.932x |
| `precompile_sha256` | 61,900 | 1,050 | 1,130 | 0.929x |
| `succinct_staking` | 49,735 | 22,000 | 24,160 | 0.911x |
| `universal_router` | 116,932 | 74,220 | 81,480 | 0.911x |
| `precompile_modexp` | 3,699,628 | 1,357,981 | 1,495,902 | 0.908x |
| `loop_storage` | 427,409 | 34,010 | 37,760 | 0.901x |
| `precompile_bn254_pairing` | 140,120 | 534,031 | 630,830 | 0.847x |
| `precompile_kzg` | 73,988 | 1,066,451 | 1,260,101 | 0.846x |
| `aggregation_router_v6` | 321,324 | 259,690 | 312,911 | 0.830x |
| `entry_point_v0_7` | 251,245 | 237,730 | 291,791 | 0.815x |
| `usdc_proxy` | 25,644 | 1,080 | 1,340 | 0.806x |
| `bswap64_opt` | 21,836 | 1,000 | 1,250 | 0.800x |
| `fiat_token` | 23,445 | 809 | 1,070 | 0.756x |
| `balancer_vault` | 77,348 | 71,480 | 96,670 | 0.739x |
| `hash_10k` | 2,572,907 | 3,420,703 | 4,923,424 | 0.695x |
| `erc20_transfer` | 13,529,850 | 6,584,846 | 9,519,519 | 0.692x |
| `weth` | 51,318 | 2,200 | 3,180 | 0.692x |
| `bswap64` | 21,986 | 971 | 1,460 | 0.665x |
| `precompile_p256verify` | 30,460 | 45,440 | 68,900 | 0.660x |
| `burntpix` | 92,399,448 | 21,356,808 | 33,604,299 | 0.636x |
| `fibonacci` | 84,203 | 15,740 | 24,780 | 0.635x |
| `push0_proxy` | 23,652 | 510 | 840 | 0.607x |
| `onchain_lm_v2` | 456,640,284 | 130,903,316 | 218,490,172 | 0.599x |
| `snailtracer` | 205,087,902 | 34,365,870 | 58,182,711 | 0.591x |
| `univ2_router` | 22,601 | 1,370 | 2,410 | 0.568x |
| `precompile_bls12_381` | 29,320 | 2,869 | 5,290 | 0.542x |
| `loop_keccak_unique` | 199,200 | 569,530 | 1,072,511 | 0.531x |
| `usdt` | 41,285 | 3,330 | 6,410 | 0.520x |
| `curve_tricrypto2` | 100,307 | 61,150 | 121,951 | 0.501x |
| `loop_transient_storage` | 540,116 | 64,000 | 131,761 | 0.486x |
| `loop_staticcall` | 68,576 | 19,840 | 43,340 | 0.458x |
| `loop_arithmetic` | 154,141 | 56,380 | 130,520 | 0.432x |
| `curve_3pool` | 55,057 | 19,630 | 46,950 | 0.418x |
| `curve_stableswap` | 157,780 | 36,951 | 92,080 | 0.401x |
| `factorial` | 87,203 | 9,610 | 24,900 | 0.386x |
| `uniswap_v4_pool_manager` | 100,521 | 6,100 | 17,450 | 0.350x |
| `uniswap_v3_pool` | 79,765 | 13,590 | 41,950 | 0.324x |
| `loop_memory` | 143,910 | 37,070 | 122,490 | 0.303x |

## Per-opcode cost from the earlier build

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

## Earlier optimization experiments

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
