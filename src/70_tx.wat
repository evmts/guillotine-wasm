;; ---- Transactions ----
;; The host writes the ENV and TX blocks (host/abi.h) and calls one of the
;; exports below. Everything consensus-relevant happens here.

;; U256 at $p < U256 at $q.
(func $ltm (param $p i32) (param $q i32) (result i32)
  (call $lt256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i64.load (local.get $q)) (i64.load offset=8 (local.get $q)) (i64.load offset=16 (local.get $q)) (i64.load offset=24 (local.get $q))))

(func $zerom (param $p i32) (result i32)
  (i64.eqz (i64.or (i64.or (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)))
    (i64.or (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))))))

;; Blob base fee: fake_exponential(1, excess, fraction) of EIP-4844.
;;   total = 0; term = d; i = 1
;;   while term > 0: total += term; term = term * excess / (d * i); i += 1
;;   fee = total / d
;; term * excess is formed at 512 bits and divided limb by limb, so the result
;; is exact whenever it fits a U256. A term or total past 2^256 saturates.
(func (export "env_blobfee")
  (local $d i64) (local $i i64) (local $dv i64) (local $r i64) (local $q i64) (local $j i32) (local $sat i32)
  (local $e0 i64) (local $e1 i64) (local $e2 i64) (local $e3 i64)
  (local $s0 i64) (local $s1 i64) (local $s2 i64) (local $s3 i64)
  (local $m0 i64) (local $m1 i64) (local $m2 i64) (local $m3 i64)
  (local $x0 i64) (local $x1 i64) (local $x2 i64) (local $x3 i64)
  (local.set $d (select (i64.const 5007716) (i64.const 3338477) (i32.ge_u (global.get $fork) (i32.const 13))))
  (local.set $e0 (i64.load (i32.const 0x10140))) (local.set $e1 (i64.load (i32.const 0x10148)))
  (local.set $e2 (i64.load (i32.const 0x10150))) (local.set $e3 (i64.load (i32.const 0x10158)))
  (local.set $m0 (local.get $d))
  (local.set $i (i64.const 1))
  (block $done (loop $term
    (br_if $done (i64.eqz (i64.or (i64.or (local.get $m0) (local.get $m1)) (i64.or (local.get $m2) (local.get $m3)))))
    (call $add256 (local.get $s0) (local.get $s1) (local.get $s2) (local.get $s3) (local.get $m0) (local.get $m1) (local.get $m2) (local.get $m3)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
    (if (call $lt256 (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3) (local.get $s0) (local.get $s1) (local.get $s2) (local.get $s3)) (then (local.set $sat (i32.const 1)) (br $done)))
    (local.set $s0 (local.get $x0)) (local.set $s1 (local.get $x1))
    (local.set $s2 (local.get $x2)) (local.set $s3 (local.get $x3))
    ;; term = term * excess / (d * i): eight product limbs at 0x221c0, long
    ;; division by the one-limb divisor from the top limb down.
    (call $mul512 (local.get $m0) (local.get $m1) (local.get $m2) (local.get $m3) (local.get $e0) (local.get $e1) (local.get $e2) (local.get $e3) (i32.const 0x221c0))
    (local.set $dv (i64.mul (local.get $d) (local.get $i)))
    (local.set $r (i64.const 0))
    (local.set $j (i32.const 56))
    (loop $limb
      (call $div128 (local.get $r) (i64.load (i32.add (i32.const 0x221c0) (local.get $j))) (local.get $dv))
      (local.set $r) (local.set $q)
      (i64.store (i32.add (i32.const 0x221c0) (local.get $j)) (local.get $q))
      (local.set $j (i32.sub (local.get $j) (i32.const 8)))
      (br_if $limb (i32.ge_s (local.get $j) (i32.const 0))))
    (if (i64.ne (i64.const 0) (i64.or
          (i64.or (i64.load (i32.const 0x221e0)) (i64.load (i32.const 0x221e8)))
          (i64.or (i64.load (i32.const 0x221f0)) (i64.load (i32.const 0x221f8)))))
      (then (local.set $sat (i32.const 1)) (br $done)))
    (local.set $m0 (i64.load (i32.const 0x221c0))) (local.set $m1 (i64.load (i32.const 0x221c8)))
    (local.set $m2 (i64.load (i32.const 0x221d0))) (local.set $m3 (i64.load (i32.const 0x221d8)))
    (local.set $i (i64.add (local.get $i) (i64.const 1)))
    (br $term)))
  (if (local.get $sat) (then
    (i64.store (i32.const 0x10120) (i64.const -1)) (i64.store (i32.const 0x10128) (i64.const -1))
    (i64.store (i32.const 0x10130) (i64.const -1)) (i64.store (i32.const 0x10138) (i64.const -1))
    (return)))
  (call $udivrem (local.get $s0) (local.get $s1) (local.get $s2) (local.get $s3) (local.get $d) (i64.const 0) (i64.const 0) (i64.const 0) (i32.const 0))
  (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (i64.store (i32.const 0x10120) (local.get $x0)) (i64.store (i32.const 0x10128) (local.get $x1))
  (i64.store (i32.const 0x10130) (local.get $x2)) (i64.store (i32.const 0x10138) (local.get $x3)))

;; Warm the transaction's access sets and return the intrinsic gas.
;; $to is the recipient (or new contract) record.
(func $tx_prepare (param $to i32) (param $create i32) (result i64)
  (local $f i32) (local $cost i64) (local $p i32) (local $n i32) (local $i i32) (local $a i32)
  (local $nz i64) (local $keys i64)
  (local.set $f (global.get $fork))
  (local.set $cost (i64.const 21000))
  (if (i32.and (local.get $create) (i32.ge_u (local.get $f) (i32.const 1)))
    (then (local.set $cost (i64.const 53000))))
  (if (i32.ge_u (local.get $f) (i32.const 8)) (then
    (i32.store8 offset=77 (call $account_at (i32.const 0x10000)) (i32.const 1))
    (i32.store8 offset=77 (local.get $to) (i32.const 1))
    ;; Precompiles of this fork: 1..4, ..8 Byzantium, 9 Istanbul, 10 Cancun, ..17 Prague, 0x100 Osaka.
    (local.set $i (i32.const 1))
    (loop $pre
      (local.set $a (call $account (i64.extend_i32_u (local.get $i)) (i64.const 0) (i64.const 0)))
      (if (call $pre_id (local.get $a)) (then (i32.store8 offset=77 (local.get $a) (i32.const 1))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $pre (i32.le_u (local.get $i) (i32.const 17))))
    (if (i32.ge_u (local.get $f) (i32.const 14)) (then
      (i32.store8 offset=77 (call $account (i64.const 256) (i64.const 0) (i64.const 0)) (i32.const 1))))
    (if (i32.ge_u (local.get $f) (i32.const 11)) (then
      (i32.store8 offset=77 (call $account_at (i32.const 0x10040)) (i32.const 1))))))
  ;; Calldata: 4 per zero byte, 16 (68 before Istanbul) per nonzero byte.
  (local.set $p (i32.load (i32.const 0x10328)))
  (local.set $n (i32.load (i32.const 0x1032c)))
  (local.set $i (i32.const 0))
  (block $counted (loop $byte
    (br_if $counted (i32.ge_u (local.get $i) (local.get $n)))
    (local.set $nz (i64.add (local.get $nz)
      (i64.extend_i32_u (i32.ne (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 0)))))
    (local.set $i (i32.add (local.get $i) (i32.const 1)))
    (br $byte)))
  (local.set $cost (i64.add (local.get $cost) (i64.add
    (i64.mul (local.get $nz) (select (i64.const 16) (i64.const 68) (i32.ge_u (local.get $f) (i32.const 7))))
    (i64.mul (i64.sub (i64.extend_i32_u (local.get $n)) (local.get $nz)) (i64.const 4)))))
  (if (i32.and (local.get $create) (i32.ge_u (local.get $f) (i32.const 11)))
    (then (local.set $cost (i64.add (local.get $cost)
      (i64.mul (i64.const 2) (call $words (i64.extend_i32_u (local.get $n))))))))
  ;; Access list: 2400 per address, 1900 per storage key.
  (local.set $p (i32.load (i32.const 0x10330)))
  (local.set $n (i32.load (i32.const 0x10334)))
  (block $listed (loop $entry
    (br_if $listed (i32.eqz (local.get $n)))
    (local.set $a (call $account_at (local.get $p)))
    (i32.store8 offset=77 (local.get $a) (i32.const 1))
    (local.set $cost (i64.add (local.get $cost) (i64.const 2400)))
    (local.set $keys (i64.load offset=32 (local.get $p)))
    (local.set $p (i32.add (local.get $p) (i32.const 40)))
    (block $keyed (loop $key
      (br_if $keyed (i64.eqz (local.get $keys)))
      (i32.store8 offset=132 (call $slot (local.get $a) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))) (i32.const 1))
      (local.set $cost (i64.add (local.get $cost) (i64.const 1900)))
      (local.set $p (i32.add (local.get $p) (i32.const 32)))
      (local.set $keys (i64.sub (local.get $keys) (i64.const 1)))
      (br $key)))
    (local.set $n (i32.sub (local.get $n) (i32.const 1)))
    (br $entry)))
  (local.get $cost))

;; EIP-7623 floor: 21000 + 10 per zero byte + 40 per nonzero byte of calldata.
(func $tx_floor (result i64)
  (local $p i32) (local $n i32) (local $i i32) (local $nz i64)
  (local.set $p (i32.load (i32.const 0x10328)))
  (local.set $n (i32.load (i32.const 0x1032c)))
  (block $counted (loop $byte
    (br_if $counted (i32.ge_u (local.get $i) (local.get $n)))
    (local.set $nz (i64.add (local.get $nz)
      (i64.extend_i32_u (i32.ne (i32.load8_u (i32.add (local.get $p) (local.get $i))) (i32.const 0)))))
    (local.set $i (i32.add (local.get $i) (i32.const 1)))
    (br $byte)))
  (i64.add (i64.const 21000)
    (i64.add (i64.mul (local.get $nz) (i64.const 40))
      (i64.mul (i64.sub (i64.extend_i32_u (local.get $n)) (local.get $nz)) (i64.const 10)))))

;; EIP-7702: apply the authorization list. The host recovered each signer.
(func $tx_authorize
  (local $p i32) (local $n i32) (local $t i32) (local $c i32)
  (local.set $p (i32.load (i32.const 0x10338)))
  (local.set $n (i32.load (i32.const 0x1033c)))
  (block $done (loop $each
    (br_if $done (i32.eqz (local.get $n)))
    (block $skip
      ;; Chain id 0 or ours.
      (br_if $skip (i32.eqz (i32.or (call $zerom (local.get $p))
        (i32.and
          (i32.and (i64.eq (i64.load (local.get $p)) (i64.load (i32.const 0x100e0)))
            (i64.eq (i64.load offset=8 (local.get $p)) (i64.load (i32.const 0x100e8))))
          (i32.and (i64.eq (i64.load offset=16 (local.get $p)) (i64.load (i32.const 0x100f0)))
            (i64.eq (i64.load offset=24 (local.get $p)) (i64.load (i32.const 0x100f8))))))))
      (br_if $skip (i32.eqz (i32.load offset=104 (local.get $p))))
      (local.set $t (call $account_at (i32.add (local.get $p) (i32.const 64))))
      (i32.store8 offset=77 (local.get $t) (i32.const 1))
      (br_if $skip (i64.ne (i64.load offset=64 (local.get $t)) (i64.load offset=96 (local.get $p))))
      ;; The authority has no code, or an earlier delegation.
      (br_if $skip (i32.and (i32.ne (i32.load offset=72 (local.get $t)) (i32.const 0))
        (i32.eqz (call $delegated (local.get $t)))))
      (if (i32.load8_u offset=76 (local.get $t))
        (then (global.set $refund (i64.add (global.get $refund) (i64.const 12500)))))
      (i32.store8 offset=76 (local.get $t) (i32.const 1))
      (i64.store offset=64 (local.get $t) (i64.add (i64.load offset=64 (local.get $t)) (i64.const 1)))
      (if (call $zerom (i32.add (local.get $p) (i32.const 32)))
        (then (i32.store offset=72 (local.get $t) (i32.const 0)))
        (else
          ;; 0xef0100 || address, 23 bytes at 0x234c0.
          (i32.store (i32.const 0x234c0) (i32.const 0x0001ef))
          (i32.store align=1 (i32.const 0x234c3)
            (i32.wrap_i64 (i64.shr_u (call $bswap64 (i64.load offset=48 (local.get $p))) (i64.const 32))))
          (i64.store align=1 (i32.const 0x234c7) (call $bswap64 (i64.load offset=40 (local.get $p))))
          (i64.store align=1 (i32.const 0x234cf) (call $bswap64 (i64.load offset=32 (local.get $p))))
          (i32.store offset=72 (local.get $t) (call $code_new (i32.const 0) (i32.const 0x234c0) (i32.const 23))))))
    (local.set $p (i32.add (local.get $p) (i32.const 112)))
    (local.set $n (i32.sub (local.get $n) (i32.const 1)))
    (br $each))))

;; Write the new top-level frame's caller, value, depth and static flag.
(func $tx_frame
  (global.set $fp (global.get $CTX_BASE))
  (global.set $mem (global.get $MEM_BASE))
  (global.set $msize (i32.const 0))
  (memory.copy (i32.const 0x00100100) (i32.const 0x10000) (i32.const 32))
  (memory.copy (i32.const 0x00100120) (i32.const 0x10268) (i32.const 32))
  (i32.store (i32.const 0x00100164) (i32.const 0))
  (i32.store (i32.const 0x00100168) (i32.const 0)))

(func $tx_result (param $limit i64) (param $left i64) (param $used i64)
  (i32.store (i32.const 0x10400) (global.get $rs))
  (i64.store (i32.const 0x10408) (local.get $left))
  (i64.store (i32.const 0x10410) (local.get $used))
  (i32.store (i32.const 0x10418) (global.get $RET_BASE))
  (i32.store (i32.const 0x1041c) (global.get $ret_len))
  (i32.store (i32.const 0x10420) (global.get $LOGS_BASE))
  (i32.store (i32.const 0x10424) (global.get $logs_len))
  (i64.store (i32.const 0x10428) (global.get $refund)))

;; Validate and run the TX block as a full transaction. Returns enum TxError.
(func $tx_run (export "tx_run") (result i32)
  (local $f i32) (local $type i32) (local $flags i32) (local $create i32) (local $s i32) (local $t i32)
  (local $nh i32) (local $i i32) (local $p i32) (local $limit i64) (local $intrinsic i64) (local $floor i64)
  (local $g i64) (local $used i64) (local $r i64) (local $bg i64) (local $m i32)
  (local $a0 i64) (local $a1 i64) (local $a2 i64)
  (local $p0 i64) (local $p1 i64) (local $p2 i64) (local $p3 i64)
  (local $x0 i64) (local $x1 i64) (local $x2 i64) (local $x3 i64)
  (local $y0 i64) (local $y1 i64) (local $y2 i64) (local $y3 i64)
  (local.set $f (global.get $fork))
  (local.set $type (i32.load (i32.const 0x10200)))
  (local.set $flags (i32.load (i32.const 0x10204)))
  (local.set $create (i32.and (local.get $flags) (i32.const 1)))
  (i32.store (i32.const 0x10404) (i32.const 0))
  (if (i32.and (i32.eq (local.get $type) (i32.const 4)) (i32.lt_u (local.get $f) (i32.const 13))) (then (return (i32.const 1))))
  (if (i32.and (i32.eq (local.get $type) (i32.const 3)) (i32.lt_u (local.get $f) (i32.const 12))) (then (return (i32.const 2))))
  (if (i32.and (i32.eq (local.get $type) (i32.const 2)) (i32.lt_u (local.get $f) (i32.const 9))) (then (return (i32.const 3))))
  (if (i32.and (i32.eq (local.get $type) (i32.const 1)) (i32.lt_u (local.get $f) (i32.const 8))) (then (return (i32.const 4))))
  (if (i32.and (local.get $flags) (i32.const 2)) (then
    (if (i32.or (call $ltm (i32.const 0x102e8) (i32.const 0x100e0)) (call $ltm (i32.const 0x100e0) (i32.const 0x102e8)))
      (then (return (i32.const 5))))))
  (memory.copy (i32.const 0x10000) (i32.const 0x10308) (i32.const 32))
  (if (i32.eqz (i32.and (local.get $flags) (i32.const 4))) (then (return (i32.const 6))))
  (local.set $s (call $account_at (i32.const 0x10308)))
  (if (i32.and (local.get $flags) (i32.const 8)) (then
    (if (local.get $create) (then (return (i32.const 7))))
    (if (i32.eqz (i32.load (i32.const 0x1033c))) (then (return (i32.const 8))))))
  (if (i32.and (i32.ne (i32.and (local.get $flags) (i32.const 16)) (i32.const 0)) (local.get $create))
    (then (return (i32.const 9))))
  ;; Gas limit: at most 2^24 from Osaka (EIP-7825), and at most the block's.
  (if (i32.and (i32.ge_u (local.get $f) (i32.const 14))
        (i32.or
          (i64.ne (i64.const 0) (i64.or (i64.or (i64.load (i32.const 0x10210)) (i64.load (i32.const 0x10218)))
            (i64.load (i32.const 0x10220))))
          (i64.gt_u (i64.load (i32.const 0x10208)) (i64.const 16777216))))
    (then (return (i32.const 10))))
  (if (call $ltm (i32.const 0x100c0) (i32.const 0x10208)) (then (return (i32.const 11))))
  (local.set $limit (i64.load (i32.const 0x10208)))
  ;; EIP-3607: the sender has no code, apart from a delegation.
  (if (i32.and (i32.ge_u (local.get $f) (i32.const 9))
        (i32.and (i32.ne (i32.load offset=72 (local.get $s)) (i32.const 0))
          (i32.eqz (call $delegated (local.get $s)))))
    (then (return (i32.const 12))))
  ;; Nonce: the U256 at TX_NONCE against the account's 64-bit nonce.
  (if (i32.or
        (i64.ne (i64.const 0) (i64.or (i64.or (i64.load (i32.const 0x10230)) (i64.load (i32.const 0x10238)))
          (i64.load (i32.const 0x10240))))
        (i64.lt_u (i64.load offset=64 (local.get $s)) (i64.load (i32.const 0x10228))))
    (then (return (i32.const 13))))
  (if (i64.gt_u (i64.load offset=64 (local.get $s)) (i64.load (i32.const 0x10228))) (then (return (i32.const 14))))
  (if (i64.eq (i64.load offset=64 (local.get $s)) (i64.const -1)) (then (return (i32.const 15))))
  (if (i32.and (i32.and (local.get $create) (i32.ge_u (local.get $f) (i32.const 11)))
        (i32.gt_u (i32.load (i32.const 0x1032c)) (i32.const 49152)))
    (then (return (i32.const 16))))
  ;; Fees: tip <= max fee, max fee >= base fee, price = base + min(tip, max - base).
  (if (call $ltm (i32.const 0x10288) (i32.const 0x102a8)) (then (return (i32.const 17))))
  (if (call $ltm (i32.const 0x10288) (i32.const 0x10100)) (then (return (i32.const 18))))
  (call $sub256 (i64.load (i32.const 0x10288)) (i64.load (i32.const 0x10290)) (i64.load (i32.const 0x10298)) (i64.load (i32.const 0x102a0)) (i64.load (i32.const 0x10100)) (i64.load (i32.const 0x10108)) (i64.load (i32.const 0x10110)) (i64.load (i32.const 0x10118))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (if (call $lt256 (i64.load (i32.const 0x102a8)) (i64.load (i32.const 0x102b0)) (i64.load (i32.const 0x102b8)) (i64.load (i32.const 0x102c0)) (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3)) (then
    (local.set $x0 (i64.load (i32.const 0x102a8))) (local.set $x1 (i64.load (i32.const 0x102b0)))
    (local.set $x2 (i64.load (i32.const 0x102b8))) (local.set $x3 (i64.load (i32.const 0x102c0)))))
  (call $add256 (i64.load (i32.const 0x10100)) (i64.load (i32.const 0x10108)) (i64.load (i32.const 0x10110)) (i64.load (i32.const 0x10118)) (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3)) (local.set $p3) (local.set $p2) (local.set $p1) (local.set $p0)
  (i64.store (i32.const 0x10020) (local.get $p0)) (i64.store (i32.const 0x10028) (local.get $p1))
  (i64.store (i32.const 0x10030) (local.get $p2)) (i64.store (i32.const 0x10038) (local.get $p3))
  ;; Blobs.
  (local.set $nh (i32.load (i32.const 0x10344)))
  (if (i32.eqz (i32.and (local.get $flags) (i32.const 16))) (then (local.set $nh (i32.const 0))))
  (i32.store (i32.const 0x1016c) (local.get $nh))
  (i32.store (i32.const 0x10170) (i32.load (i32.const 0x10340)))
  (local.set $bg (i64.mul (i64.extend_i32_u (local.get $nh)) (i64.const 131072)))
  (if (i32.and (local.get $flags) (i32.const 16)) (then
    (if (i32.eqz (local.get $nh)) (then (return (i32.const 19))))
    (if (i32.gt_u (local.get $nh)
          (select (i32.const 9) (i32.const 6) (i32.eq (local.get $f) (i32.const 13))))
      (then (return (i32.const 20))))
    (if (call $ltm (i32.const 0x102c8) (i32.const 0x10120)) (then (return (i32.const 21))))
    (local.set $p (i32.load (i32.const 0x10340)))
    (loop $hash
      (if (i64.ne (i64.shr_u (i64.load offset=24 (i32.add (local.get $p) (i32.shl (local.get $i) (i32.const 5)))) (i64.const 56))
            (i64.const 1))
        (then (return (i32.const 22))))
      (local.set $i (i32.add (local.get $i) (i32.const 1)))
      (br_if $hash (i32.lt_u (local.get $i) (local.get $nh))))))
  ;; Recipient: the given address, or the address the creation will get.
  (if (local.get $create)
    (then
      (call $create_address (local.get $s) (i64.load offset=64 (local.get $s)))
      (local.set $a2) (local.set $a1) (local.set $a0)
      (local.set $t (call $account (local.get $a0) (local.get $a1) (local.get $a2))))
    (else (local.set $t (call $account_at (i32.const 0x10248)))))
  (local.set $intrinsic (i64.add (call $tx_prepare (local.get $t) (local.get $create))
    (select (i64.mul (i64.const 25000) (i64.load32_u (i32.const 0x1033c))) (i64.const 0)
      (i32.and (local.get $flags) (i32.const 8)))))
  (if (i64.lt_u (local.get $limit) (local.get $intrinsic)) (then (return (i32.const 23))))
  (if (i32.ge_u (local.get $f) (i32.const 13)) (then
    (local.set $floor (call $tx_floor))
    (if (i64.lt_u (local.get $limit) (local.get $floor)) (then (return (i32.const 24))))))
  ;; Funds: balance >= value + max fee * limit + max blob fee * blob gas, without overflow.
  (if (i32.eqz (call $bal_ge (local.get $s) (i64.load (i32.const 0x10268)) (i64.load (i32.const 0x10270)) (i64.load (i32.const 0x10278)) (i64.load (i32.const 0x10280)))) (then (return (i32.const 25))))
  (call $sub256 (i64.load offset=32 (local.get $s)) (i64.load offset=40 (local.get $s)) (i64.load offset=48 (local.get $s)) (i64.load offset=56 (local.get $s)) (i64.load (i32.const 0x10268)) (i64.load (i32.const 0x10270)) (i64.load (i32.const 0x10278)) (i64.load (i32.const 0x10280))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (call $udivrem (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3) (local.get $limit) (i64.const 0) (i64.const 0) (i64.const 0) (i32.const 0)) (local.set $y3) (local.set $y2) (local.set $y1) (local.set $y0)
  (if (call $lt256 (local.get $y0) (local.get $y1) (local.get $y2) (local.get $y3) (i64.load (i32.const 0x10288)) (i64.load (i32.const 0x10290)) (i64.load (i32.const 0x10298)) (i64.load (i32.const 0x102a0))) (then (return (i32.const 25))))
  (if (i64.ne (local.get $bg) (i64.const 0)) (then
    (call $mul256 (i64.load (i32.const 0x10288)) (i64.load (i32.const 0x10290)) (i64.load (i32.const 0x10298)) (i64.load (i32.const 0x102a0)) (local.get $limit) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $y3) (local.set $y2) (local.set $y1) (local.set $y0)
    (call $sub256 (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3) (local.get $y0) (local.get $y1) (local.get $y2) (local.get $y3)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
    (call $udivrem (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3) (local.get $bg) (i64.const 0) (i64.const 0) (i64.const 0) (i32.const 0)) (local.set $y3) (local.set $y2) (local.set $y1) (local.set $y0)
    (if (call $lt256 (local.get $y0) (local.get $y1) (local.get $y2) (local.get $y3) (i64.load (i32.const 0x102c8)) (i64.load (i32.const 0x102d0)) (i64.load (i32.const 0x102d8)) (i64.load (i32.const 0x102e0))) (then (return (i32.const 25))))))
  ;; ---- The transaction is valid. Charge, then run. ----
  (call $mul256 (i64.load (i32.const 0x10020)) (i64.load (i32.const 0x10028)) (i64.load (i32.const 0x10030)) (i64.load (i32.const 0x10038)) (local.get $limit) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (call $bal_sub (local.get $s) (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3))
  (call $mul256 (i64.load (i32.const 0x10120)) (i64.load (i32.const 0x10128)) (i64.load (i32.const 0x10130)) (i64.load (i32.const 0x10138)) (local.get $bg) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (call $bal_sub (local.get $s) (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3))
  (i64.store offset=64 (local.get $s) (i64.add (i64.load offset=64 (local.get $s)) (i64.const 1)))
  (i32.store8 offset=76 (local.get $s) (i32.const 1))
  (if (i32.and (local.get $flags) (i32.const 8)) (then (call $tx_authorize)))
  (if (i32.eqz (local.get $create)) (then
    (if (call $delegated (local.get $t))
      (then (i32.store8 offset=77 (call $delegate_of (local.get $t)) (i32.const 1))))))
  (call $tx_frame)
  (local.set $g (call $invoke
    (select (i32.const 0xf0) (i32.const 0xf1) (local.get $create))
    (local.get $t) (local.get $t)
    (i32.load (i32.const 0x10328)) (i32.load (i32.const 0x1032c))
    (i64.sub (local.get $limit) (local.get $intrinsic)) (global.get $STACK_BASE)))
  ;; Refund (capped at a fifth, a half before London), calldata floor, payouts.
  (local.set $used (i64.sub (local.get $limit) (local.get $g)))
  (local.set $r (i64.div_u (local.get $used) (select (i64.const 5) (i64.const 2) (i32.ge_u (local.get $f) (i32.const 9)))))
  (if (i64.lt_s (global.get $refund) (local.get $r)) (then (local.set $r (global.get $refund))))
  (local.set $used (i64.sub (local.get $used) (local.get $r)))
  (if (i64.lt_s (local.get $used) (local.get $floor)) (then (local.set $used (local.get $floor))))
  (call $mul256 (i64.load (i32.const 0x10020)) (i64.load (i32.const 0x10028)) (i64.load (i32.const 0x10030)) (i64.load (i32.const 0x10038)) (i64.sub (local.get $limit) (local.get $used)) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (call $bal_add (local.get $s) (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3))
  (local.set $m (call $account_at (i32.const 0x10040)))
  (call $sub256 (i64.load (i32.const 0x10020)) (i64.load (i32.const 0x10028)) (i64.load (i32.const 0x10030)) (i64.load (i32.const 0x10038)) (i64.load (i32.const 0x10100)) (i64.load (i32.const 0x10108)) (i64.load (i32.const 0x10110)) (i64.load (i32.const 0x10118))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0)
  (call $mul256 (local.get $x0) (local.get $x1) (local.get $x2) (local.get $x3) (local.get $used) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $y3) (local.set $y2) (local.set $y1) (local.set $y0)
  (call $bal_add (local.get $m) (local.get $y0) (local.get $y1) (local.get $y2) (local.get $y3))
  (i32.store8 offset=76 (local.get $m) (i32.const 1))
  (i32.store8 offset=80 (local.get $m) (i32.const 1))
  (call $tx_result (local.get $limit) (i64.sub (local.get $limit) (local.get $used)) (local.get $used))
  (i32.const 0))

;; Benchmark entry, part one (untimed): warm the access sets and return the
;; gas left after the intrinsic cost. Negative: the transaction cannot start.
(func (export "bench_prepare") (result i64)
  (memory.copy (i32.const 0x10000) (i32.const 0x10308) (i32.const 32))
  (i32.store (i32.const 0x1016c) (i32.const 0))
  (i64.sub (i64.load (i32.const 0x10208))
    (call $tx_prepare (call $account_at (i32.const 0x10248)) (i32.const 0))))

;; Benchmark entry, part two (timed): the message call and its settlement.
(func (export "bench_call") (param $gas i64)
  (local $t i32) (local $limit i64) (local $used i64) (local $r i64) (local $floor i64)
  (local.set $limit (i64.load (i32.const 0x10208)))
  (local.set $t (call $account_at (i32.const 0x10248)))
  (call $tx_frame)
  (local.set $gas (call $invoke (i32.const 0xf1) (local.get $t) (local.get $t)
    (i32.load (i32.const 0x10328)) (i32.load (i32.const 0x1032c)) (local.get $gas) (global.get $STACK_BASE)))
  (local.set $used (i64.sub (local.get $limit) (local.get $gas)))
  (local.set $r (i64.div_u (local.get $used) (i64.const 5)))
  (if (i64.lt_s (global.get $refund) (local.get $r)) (then (local.set $r (global.get $refund))))
  (local.set $used (i64.sub (local.get $used) (local.get $r)))
  (if (i32.ge_u (global.get $fork) (i32.const 13)) (then
    (local.set $floor (call $tx_floor))
    (if (i64.lt_s (local.get $used) (local.get $floor)) (then (local.set $used (local.get $floor))))))
  (call $tx_result (local.get $limit) (i64.sub (local.get $limit) (local.get $used)) (local.get $used)))

;; Reset everything for the fork and tier mode in the ENV block.
(func (export "init")
  (global.set $fork (i32.load (i32.const 0x10160)))
  (global.set $tier_mode (i32.load (i32.const 0x10164)))
  (global.set $hot (select (i32.const 1) (i32.const 3) (i32.eq (global.get $tier_mode) (i32.const 2))))
  (call $init_tables)
  (call $world_reset)
  (global.set $pcode_top (global.get $PCODE_BASE))
  (memory.fill (i32.const 0x30000) (i32.const 0) (i32.const 16384))
  ;; The Tier 0 scratch schedule: the opcode item, then H_T0NEXT.
  (i64.store (global.get $TMP) (i64.const 0))
  (i64.store offset=8 (global.get $TMP) (i64.const 257)))

;; Unit-test hook: apply arithmetic opcode $op to the U256 operands at $a (top
;; of stack), $b and $c, writing the U256 result at $out.
(func (export "t_op") (param $op i32) (param $a i32) (param $b i32) (param $c i32) (param $out i32)
  (local $x0 i64) (local $x1 i64) (local $x2 i64) (local $x3 i64) (local $small i32) (local $s i32)
  (local.set $small (i32.and
    (i64.eqz (i64.or (i64.or (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)))
      (i64.load offset=24 (local.get $a))))
    (i64.lt_u (i64.load (local.get $a)) (i64.const 256))))
  (local.set $s (i32.wrap_i64 (i64.load (local.get $a))))
  (block $done
    (if (i32.eq (local.get $op) (i32.const 0x01)) (then (call $add256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x02)) (then (call $mul256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x03)) (then (call $sub256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x04)) (then (call $udivrem (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i32.const 0)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x05)) (then (call $sdivrem (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i32.const 0)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x06)) (then (call $udivrem (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i32.const 1)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x07)) (then (call $sdivrem (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i32.const 1)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x08)) (then (call $addmod (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i64.load (local.get $c)) (i64.load offset=8 (local.get $c)) (i64.load offset=16 (local.get $c)) (i64.load offset=24 (local.get $c))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x09)) (then (call $mulmod (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i64.load (local.get $c)) (i64.load offset=8 (local.get $c)) (i64.load offset=16 (local.get $c)) (i64.load offset=24 (local.get $c))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x0a)) (then (call $exp256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x0b)) (then
      (if (i32.and (local.get $small) (i32.lt_u (local.get $s) (i32.const 31)))
        (then (call $signext256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (local.get $s)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0))
        (else (local.set $x0 (i64.load (local.get $b))) (local.set $x1 (i64.load offset=8 (local.get $b)))
          (local.set $x2 (i64.load offset=16 (local.get $b))) (local.set $x3 (i64.load offset=24 (local.get $b)))))
      (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x10)) (then (local.set $x0 (i64.extend_i32_u (call $lt256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x11)) (then (local.set $x0 (i64.extend_i32_u (call $lt256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a))))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x12)) (then (local.set $x0 (i64.extend_i32_u (call $slt256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)) (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b))))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x13)) (then (local.set $x0 (i64.extend_i32_u (call $slt256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a))))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x1a)) (then
      (if (i32.and (local.get $small) (i32.lt_u (local.get $s) (i32.const 32)))
        (then (local.set $x0 (call $byte256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (local.get $s)))))
      (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x1b)) (then
      (if (local.get $small) (then (call $shl256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (local.get $s)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x1c)) (then
      (if (local.get $small) (then (call $shr256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (local.get $s)) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0))) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x1d)) (then
      (call $sar256 (i64.load (local.get $b)) (i64.load offset=8 (local.get $b)) (i64.load offset=16 (local.get $b)) (i64.load offset=24 (local.get $b)) (select (local.get $s) (i32.const 255) (local.get $small))) (local.set $x3) (local.set $x2) (local.set $x1) (local.set $x0) (br $done)))
    (if (i32.eq (local.get $op) (i32.const 0x1e)) (then (local.set $x0 (call $clz256 (i64.load (local.get $a)) (i64.load offset=8 (local.get $a)) (i64.load offset=16 (local.get $a)) (i64.load offset=24 (local.get $a)))) (br $done)))
    (unreachable))
  (i64.store (local.get $out) (local.get $x0)) (i64.store offset=8 (local.get $out) (local.get $x1))
  (i64.store offset=16 (local.get $out) (local.get $x2)) (i64.store offset=24 (local.get $out) (local.get $x3)))
