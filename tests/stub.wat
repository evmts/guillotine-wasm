;; Host-validation stub for the guillotine-wasm ABI (host/abi.h). NOT the EVM.
;; Exports every ABI function with trivial bodies plus a few probes that prove
;; the engine configuration (tail calls, SIMD, wide arithmetic, deep native
;; recursion, traps, re-entrant host imports).
;;
;; Preprocessed with `clang -E -P -x c` (tests/build_stub.sh): -DTRACE gives
;; the instrumented variant guillotine_trace.wasm with host.trace_step/prof.
(module
  (import "host" "precompile"
    (func $precompile (param i32 i32 i32 i64 i32 i32) (result i64)))
#ifdef TRACE
  (import "host" "trace_step"
    (func $trace_step (param i32 i32 i64 i32 i32 i32 i32 i64 i64 i64 i64 i32 i64)))
  (import "host" "prof" (func $prof (param i32 i32)))
#endif
  (memory (export "memory") 65536 65536)

  ;; Stub-private layout above the ABI IO area (which ends at 0x04000000).
  ;; 0x04000000 account pointer table, 0x04040000 slot pointer table,
  ;; 0x04100000 bump heap, 0x05000000 precompile scratch.
  (global $na (mut i32) (i32.const 0))
  (global $ns (mut i32) (i32.const 0))
  (global $heap (mut i32) (i32.const 0x04100000))

  (func $reset
    (global.set $na (i32.const 0))
    (global.set $ns (i32.const 0))
    (global.set $heap (i32.const 0x04100000)))

  (func $alloc (param $n i32) (result i32) (local $p i32)
    (local.set $p (global.get $heap))
    (memory.fill (local.get $p) (i32.const 0) (local.get $n))
    (global.set $heap
      (i32.and (i32.add (i32.add (local.get $p) (local.get $n)) (i32.const 63))
               (i32.const -64)))
    (local.get $p))

  (func (export "init") (call $reset))
  (func (export "world_reset") (call $reset))

  ;; ENV_BLOBBASEFEE (0x10120) = 1
  (func (export "env_blobfee")
    (memory.fill (i32.const 0x10120) (i32.const 0) (i32.const 32))
    (i64.store (i32.const 0x10120) (i64.const 1)))

  (func (export "acct_load")
    (param $addr i32) (param $bal i32) (param $nonce i64) (param $code i32) (param $len i32)
    (result i32) (local $a i32) (local $c i32)
    (local.set $a (call $alloc (i32.const 96)))
    (memory.copy (local.get $a) (local.get $addr) (i32.const 32))
    (memory.copy (i32.add (local.get $a) (i32.const 32)) (local.get $bal) (i32.const 32))
    (i64.store offset=64 (local.get $a) (local.get $nonce))
    (if (local.get $len) (then
      (local.set $c (call $alloc (i32.add (local.get $len) (i32.const 128))))
      (i32.store (local.get $c) (local.get $len))
      (memory.copy (i32.add (local.get $c) (i32.const 64)) (local.get $code) (local.get $len))
      (i32.store offset=72 (local.get $a) (local.get $c))))
    (i32.store8 offset=76 (local.get $a) (i32.const 1))
    (i32.store (i32.add (i32.const 0x04000000) (i32.shl (global.get $na) (i32.const 2)))
               (local.get $a))
    (global.set $na (i32.add (global.get $na) (i32.const 1)))
    (local.get $a))

  (func (export "slot_load") (param $acct i32) (param $key i32) (param $val i32) (local $s i32)
    (local.set $s (call $alloc (i32.const 144)))
    (memory.copy (local.get $s) (local.get $key) (i32.const 32))
    (memory.copy (i32.add (local.get $s) (i32.const 32)) (local.get $val) (i32.const 32))
    (memory.copy (i32.add (local.get $s) (i32.const 64)) (local.get $val) (i32.const 32))
    (i32.store offset=128 (local.get $s) (local.get $acct))
    (i32.store offset=136 (local.get $s) (i32.load offset=84 (local.get $acct)))
    (i32.store offset=84 (local.get $acct) (local.get $s))
    (i32.store (i32.add (i32.const 0x04040000) (i32.shl (global.get $ns) (i32.const 2)))
               (local.get $s))
    (global.set $ns (i32.add (global.get $ns) (i32.const 1))))

  ;; Accept every transaction: status 1, 21000 gas, no logs.
  (func (export "tx_run") (result i32)
    (i32.store (i32.const 0x10400) (i32.const 1))
    (i32.store (i32.const 0x10404) (i32.const 0))
    (i64.store (i32.const 0x10410) (i64.const 21000))
    (i32.store (i32.const 0x10420) (i32.const 0))
    (i32.store (i32.const 0x10424) (i32.const 0))
    (i32.const 0))

  ;; gas_limit (low limb of TX_GAS_LIMIT) - 21000
  (func (export "bench_prepare") (result i64)
    (i64.sub (i64.load (i32.const 0x10208)) (i64.const 21000)))

  ;; Echo calldata, gas_used = 21000 + calldata length, and make one
  ;; ecrecover call through the host import (zero input: empty output).
  (func (export "bench_prime"))
  (func (export "bench_call") (param $gas i64)
#ifdef TRACE
    (local $mode i32)
    (local.set $mode (i32.load (i32.const 0x10174)))
    (if (i32.eq (local.get $mode) (i32.const 1)) (then
      ;; PUSH1 1; PUSH1 2; ADD with a full-width top word
      (call $trace_step (i32.const 0) (i32.const 0x60) (local.get $gas) (i32.const 3)
        (i32.const 0) (i32.const 0x05002000) (i32.const 0)
        (i64.const 0) (i64.const 0) (i64.const 0) (i64.const 0) (i32.const 0) (i64.const 0))
      (call $trace_step (i32.const 2) (i32.const 0x60) (i64.sub (local.get $gas) (i64.const 3))
        (i32.const 3) (i32.const 0) (i32.const 0x05002000) (i32.const 1)
        (i64.const 1) (i64.const 0) (i64.const 0) (i64.const 0) (i32.const 0) (i64.const 0))
      (memory.fill (i32.const 0x05002000) (i32.const 0) (i32.const 32))
      (i64.store (i32.const 0x05002000) (i64.const 1))
      (call $trace_step (i32.const 4) (i32.const 0x01) (i64.sub (local.get $gas) (i64.const 6))
        (i32.const 3) (i32.const 1) (i32.const 0x05002000) (i32.const 2)
        (i64.const -1) (i64.const -1) (i64.const -1) (i64.const 0x0123) (i32.const 64) (i64.const 7))))
    (if (i32.eq (local.get $mode) (i32.const 2)) (then
      (call $prof (i32.const 8) (i32.const 0))
      (call $prof (i32.const 6) (i32.const 0))
      (call $prof (i32.const 4) (i32.const 0))
      (call $prof (i32.const 5) (i32.const 0))
      (call $prof (i32.const 7) (i32.const 0))
      (call $prof (i32.const 3) (i32.const 0))
      (call $prof (i32.const 1) (i32.const 256))
      (call $prof (i32.const 2) (i32.const 0x60))
      (call $prof (i32.const 1) (i32.const 262))
      (call $prof (i32.const 10) (i32.const 4))
      (call $prof (i32.const 10) (i32.const 1))
      (call $prof (i32.const 9) (i32.const 0))))
    (if (i32.eq (local.get $mode) (i32.const 3)) (then
      (call $prof (i32.const 0) (i32.const 0x60))
      (call $prof (i32.const 0) (i32.const 0x60))
      (call $prof (i32.const 0) (i32.const 0x01))
      (call $prof (i32.const 0) (i32.const 0x60))
      (call $prof (i32.const 0) (i32.const 0x60))
      (call $prof (i32.const 0) (i32.const 0x01))))
#endif
    (memory.fill (i32.const 0x05000000) (i32.const 0) (i32.const 128))
    (drop (call $precompile (i32.const 1) (i32.const 0x05000000) (i32.const 128)
      (i64.const 3000) (i32.const 0x05001000) (i32.const 32)))
    (i32.store (i32.const 0x10400) (i32.const 1))
    (i64.store (i32.const 0x10410)
      (i64.add (i64.const 21000) (i64.extend_i32_u (i32.load (i32.const 0x1032c)))))
    (i32.store (i32.const 0x10418) (i32.load (i32.const 0x10328)))
    (i32.store (i32.const 0x1041c) (i32.load (i32.const 0x1032c))))

  ;; The stub does not hash: 32 zero bytes.
  (func (export "keccak256") (param $p i32) (param $n i32) (param $out i32)
    (memory.fill (local.get $out) (i32.const 0) (i32.const 32)))

  (func (export "acct_count") (result i32) (global.get $na))
  (func (export "acct_at") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 0x04000000) (i32.shl (local.get $i) (i32.const 2)))))
  (func (export "slot_count") (result i32) (global.get $ns))
  (func (export "slot_at") (param $i i32) (result i32)
    (i32.load (i32.add (i32.const 0x04040000) (i32.shl (local.get $i) (i32.const 2)))))
  (func (export "acct_code_hash") (param $a i32) (param $out i32)
    (memory.fill (local.get $out) (i32.const 0) (i32.const 32)))

  ;; t_op: only ADD (op 1), via wide-arithmetic i64.add128.
  (func (export "t_op") (param $op i32) (param $a i32) (param $b i32) (param $c i32) (param $out i32)
    (local $l0 i64) (local $l1 i64) (local $h0 i64) (local $h1 i64) (local $carry i64)
    (memory.fill (local.get $out) (i32.const 0) (i32.const 32))
    (if (i32.ne (local.get $op) (i32.const 1)) (then (return)))
    (i64.add128 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a))
                (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)))
    (local.set $l1) (local.set $l0)
    ;; carry = (l1:l0) < (a1:a0) unsigned
    (local.set $carry (i64.extend_i32_u
      (i32.or (i64.lt_u (local.get $l1) (i64.load offset=8 (local.get $a)))
              (i32.and (i64.eq (local.get $l1) (i64.load offset=8 (local.get $a)))
                       (i64.lt_u (local.get $l0) (i64.load (local.get $a)))))))
    (i64.add128 (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a))
                (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)))
    (local.set $h1) (local.set $h0)
    (i64.add128 (local.get $h0) (local.get $h1) (local.get $carry) (i64.const 0))
    (local.set $h1) (local.set $h0)
    (i64.store (local.get $out) (local.get $l0))
    (i64.store offset=8 (local.get $out) (local.get $l1))
    (i64.store offset=16 (local.get $out) (local.get $h0))
    (i64.store offset=24 (local.get $out) (local.get $h1)))

  ;; ---- Stub-only probes (not part of the ABI) ----
  (func (export "pre_passthrough")
    (param i32 i32 i32 i64 i32 i32) (result i64)
    (call $precompile (local.get 0) (local.get 1) (local.get 2) (local.get 3)
                      (local.get 4) (local.get 5)))

  ;; Non-tail recursion: one native frame per level.
  (func $recurse (export "recurse") (param $n i32) (result i32)
    (local $pad0 i64) (local $pad1 i64) (local $pad2 i64) (local $pad3 i64)
    (if (result i32) (i32.eqz (local.get $n))
      (then (i32.const 0))
      (else
        (local.set $pad0 (i64.extend_i32_u (local.get $n)))
        (i32.add (i32.const 1) (call $recurse (i32.sub (local.get $n) (i32.const 1)))))))

  ;; Tail recursion: constant native stack.
  (func $tail_count (export "tail_count") (param $n i32) (param $acc i64) (result i64)
    (if (i32.eqz (local.get $n)) (then (return (local.get $acc))))
    (return_call $tail_count (i32.sub (local.get $n) (i32.const 1))
                             (i64.add (local.get $acc) (i64.const 1))))

  (func (export "boom") (unreachable))

  (func (export "simd_probe") (result i32)
    (i32x4.extract_lane 0
      (i32x4.add (v128.const i32x4 1 2 3 4) (v128.const i32x4 10 20 30 40))))

  ;; High half of a 64x64 product (wide arithmetic).
  (func (export "mul_hi") (param $a i64) (param $b i64) (result i64) (local $hi i64)
    (i64.mul_wide_u (local.get $a) (local.get $b))
    (local.set $hi)
    (drop)
    (local.get $hi))
)
