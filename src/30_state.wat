;; ---- World state: accounts, storage slots, journal, code objects ----
;; Accounts and slots live in dense tables and are found through open-addressed
;; indexes of record pointers. Records never move, so the journal and the slot
;; lists can hold raw pointers. Every allocation is checked against its region
;; end and traps on exhaustion.

;; ---- Journal: (address, length, old bytes). Reverting replays it backwards. ----
(func $jpush (param $p i32) (param $n i32) (result i32)
  (local $e i32)
  (local.set $e (global.get $jtop))
  (if (i32.gt_u (i32.add (local.get $e) (i32.const 40)) (global.get $JOURNAL_END))
    (then (unreachable)))
  (global.set $jtop (i32.add (local.get $e) (i32.const 40)))
  (i32.store (local.get $e) (local.get $p))
  (i32.store offset=4 (local.get $e) (local.get $n))
  (local.get $e))

(func $save1 (param $p i32)
  (i32.store8 offset=8 (call $jpush (local.get $p) (i32.const 1)) (i32.load8_u (local.get $p))))

(func $save4 (param $p i32)
  (i32.store offset=8 (call $jpush (local.get $p) (i32.const 4)) (i32.load (local.get $p))))

(func $save8 (param $p i32)
  (i64.store offset=8 (call $jpush (local.get $p) (i32.const 8)) (i64.load (local.get $p))))

(func $save32 (param $p i32)
  (local $e i32)
  (local.set $e (call $jpush (local.get $p) (i32.const 32)))
  (i64.store offset=8 (local.get $e) (i64.load (local.get $p)))
  (i64.store offset=16 (local.get $e) (i64.load offset=8 (local.get $p)))
  (i64.store offset=24 (local.get $e) (i64.load offset=16 (local.get $p)))
  (i64.store offset=32 (local.get $e) (i64.load offset=24 (local.get $p))))

(func $revert (param $mark i32)
  (local $e i32) (local $p i32) (local $n i32)
  (local.set $e (global.get $jtop))
  (block $done (loop $undo
    (br_if $done (i32.le_u (local.get $e) (local.get $mark)))
    (local.set $e (i32.sub (local.get $e) (i32.const 40)))
    (local.set $p (i32.load (local.get $e)))
    (local.set $n (i32.load offset=4 (local.get $e)))
    (if (i32.eq (local.get $n) (i32.const 32))
      (then
        (i64.store (local.get $p) (i64.load offset=8 (local.get $e)))
        (i64.store offset=8 (local.get $p) (i64.load offset=16 (local.get $e)))
        (i64.store offset=16 (local.get $p) (i64.load offset=24 (local.get $e)))
        (i64.store offset=24 (local.get $p) (i64.load offset=32 (local.get $e))))
      (else (if (i32.eq (local.get $n) (i32.const 1))
        (then (i32.store8 (local.get $p) (i32.load8_u offset=8 (local.get $e))))
        (else (if (i32.eq (local.get $n) (i32.const 8))
          (then (i64.store (local.get $p) (i64.load offset=8 (local.get $e))))
          (else (i32.store (local.get $p) (i32.load offset=8 (local.get $e)))))))))
    (br $undo)))
  (global.set $jtop (local.get $mark)))

;; Mark the flag at $p warm. Returns whether it already was.
(func $warm (param $p i32) (result i32)
  (if (i32.load8_u (local.get $p)) (then (return (i32.const 1))))
  (call $save1 (local.get $p))
  (i32.store8 (local.get $p) (i32.const 1))
  (i32.const 0))

;; ---- Accounts ----
(func $acct_hash (param $a0 i64) (param $a1 i64) (param $a2 i64) (result i32)
  (local $h i64)
  (local.set $h (i64.xor (i64.xor (local.get $a0) (local.get $a1)) (local.get $a2)))
  (local.set $h (i64.mul (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 32)))
    (i64.const 0xd6e8feb86659fd93)))
  (i32.wrap_i64 (i64.xor (local.get $h) (i64.shr_u (local.get $h) (i64.const 32)))))

;; Double the account index and reinsert every record.
(func $aidx_grow
  (local $cap i32) (local $p i32) (local $i i32)
  (local.set $cap (i32.shl (global.get $aidx_cap) (i32.const 1)))
  (if (i32.gt_u (i32.shl (local.get $cap) (i32.const 2))
        (i32.sub (global.get $AIDX_END) (global.get $AIDX_BASE)))
    (then (unreachable)))
  (global.set $aidx_cap (local.get $cap))
  (memory.fill (global.get $AIDX_BASE) (i32.const 0) (i32.shl (local.get $cap) (i32.const 2)))
  (local.set $p (global.get $ACCT_BASE))
  (block $done (loop $each
    (br_if $done (i32.ge_u (local.get $p) (global.get $acct_top)))
    (local.set $i (i32.and
      (call $acct_hash (i64.load (local.get $p)) (i64.load offset=8 (local.get $p))
        (i64.load offset=16 (local.get $p)))
      (i32.sub (local.get $cap) (i32.const 1))))
    (block $free (loop $probe
      (br_if $free (i32.eqz (i32.load (i32.add (global.get $AIDX_BASE) (i32.shl (local.get $i) (i32.const 2))))))
      (local.set $i (i32.and (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $cap) (i32.const 1))))
      (br $probe)))
    (i32.store (i32.add (global.get $AIDX_BASE) (i32.shl (local.get $i) (i32.const 2))) (local.get $p))
    (local.set $p (i32.add (local.get $p) (i32.const 96)))
    (br $each))))

;; The record of the account with the 160-bit address a0, a1, low 32 bits of
;; a2. Creates an empty, non-existent record on first use.
(func $account (param $a0 i64) (param $a1 i64) (param $a2 i64) (result i32)
  (local $i i32) (local $e i32) (local $mask i32) (local $slot i32)
  (local.set $a2 (i64.and (local.get $a2) (i64.const 0xffffffff)))
  (local.set $mask (i32.sub (global.get $aidx_cap) (i32.const 1)))
  (local.set $i (i32.and (call $acct_hash (local.get $a0) (local.get $a1) (local.get $a2)) (local.get $mask)))
  (block $miss (loop $probe
    (local.set $slot (i32.add (global.get $AIDX_BASE) (i32.shl (local.get $i) (i32.const 2))))
    (local.set $e (i32.load (local.get $slot)))
    (br_if $miss (i32.eqz (local.get $e)))
    (if (i32.and
          (i32.and (i64.eq (i64.load (local.get $e)) (local.get $a0))
            (i64.eq (i64.load offset=8 (local.get $e)) (local.get $a1)))
          (i64.eq (i64.load offset=16 (local.get $e)) (local.get $a2)))
      (then (return (local.get $e))))
    (local.set $i (i32.and (i32.add (local.get $i) (i32.const 1)) (local.get $mask)))
    (br $probe)))
  (local.set $e (global.get $acct_top))
  (if (i32.gt_u (i32.add (local.get $e) (i32.const 96)) (global.get $ACCT_END)) (then (unreachable)))
  (global.set $acct_top (i32.add (local.get $e) (i32.const 96)))
  (i64.store offset=24 (local.get $e) (i64.const 0))
  (i64.store offset=32 (local.get $e) (i64.const 0))
  (i64.store offset=40 (local.get $e) (i64.const 0))
  (i64.store offset=48 (local.get $e) (i64.const 0))
  (i64.store offset=56 (local.get $e) (i64.const 0))
  (i64.store offset=64 (local.get $e) (i64.const 0))
  (i64.store offset=72 (local.get $e) (i64.const 0))
  (i64.store offset=80 (local.get $e) (i64.const 0))
  (i64.store offset=88 (local.get $e) (i64.const 0))
  (i64.store (local.get $e) (local.get $a0))
  (i64.store offset=8 (local.get $e) (local.get $a1))
  (i64.store offset=16 (local.get $e) (local.get $a2))
  (i32.store (local.get $slot) (local.get $e))
  ;; Keep the index at most half full.
  (if (i32.gt_u
        (i32.shl (i32.div_u (i32.sub (global.get $acct_top) (global.get $ACCT_BASE)) (i32.const 96)) (i32.const 1))
        (global.get $aidx_cap))
    (then (call $aidx_grow)))
  (local.get $e))

;; The account whose address is the U256 at $p (upper 96 bits ignored).
(func $account_at (param $p i32) (result i32)
  (call $account (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p))))

(func $acct_codelen (param $a i32) (result i32)
  (local $c i32)
  (local.set $c (i32.load offset=72 (local.get $a)))
  (if (result i32) (local.get $c) (then (i32.load (local.get $c))) (else (i32.const 0))))

(func $bal_zero (param $a i32) (result i32)
  (i64.eqz (i64.or
    (i64.or (i64.load offset=32 (local.get $a)) (i64.load offset=40 (local.get $a)))
    (i64.or (i64.load offset=48 (local.get $a)) (i64.load offset=56 (local.get $a))))))

;; EIP-161 emptiness: no nonce, no balance, no code.
(func $acct_empty (param $a i32) (result i32)
  (i32.and
    (i32.and (i64.eqz (i64.load offset=64 (local.get $a))) (call $bal_zero (local.get $a)))
    (i32.eqz (i32.load offset=72 (local.get $a)))))

;; EIP-7702: the code is 0xef0100 || address.
(func $delegated (param $a i32) (result i32)
  (local $c i32)
  (local.set $c (i32.load offset=72 (local.get $a)))
  (if (i32.lt_u (global.get $fork) (i32.const 13)) (then (return (i32.const 0))))
  (if (i32.eqz (local.get $c)) (then (return (i32.const 0))))
  (i32.and (i32.eq (i32.load (local.get $c)) (i32.const 23))
    (i32.eq (i32.and (i32.load offset=64 (local.get $c)) (i32.const 0xffffff)) (i32.const 0x0001ef))))

;; The account a delegated account points at: the 20 bytes after 0xef0100.
(func $delegate_of (param $a i32) (result i32)
  (local $c i32)
  (local.set $c (i32.load offset=72 (local.get $a)))
  ;; Bytes 3..22 are a big-endian address: a2 = bytes 3..6, a1 = 7..14, a0 = 15..22.
  (call $account
    (call $bswap64 (i64.load offset=79 align=1 (local.get $c)))
    (call $bswap64 (i64.load offset=71 align=1 (local.get $c)))
    (i64.shr_u (call $bswap64 (i64.load32_u offset=67 align=1 (local.get $c))) (i64.const 32))))

(func $touch (param $a i32)
  (if (i32.eqz (i32.load8_u offset=80 (local.get $a))) (then
    (call $save1 (i32.add (local.get $a) (i32.const 80)))
    (i32.store8 offset=80 (local.get $a) (i32.const 1))))
  (if (i32.eqz (i32.load8_u offset=76 (local.get $a))) (then
    (call $save1 (i32.add (local.get $a) (i32.const 76)))
    (i32.store8 offset=76 (local.get $a) (i32.const 1)))))

;; balance(a) >= v
(func $bal_ge (param $a i32) (param $v0 i64) (param $v1 i64) (param $v2 i64) (param $v3 i64) (result i32)
  (i32.eqz (call $lt256
    (i64.load offset=32 (local.get $a)) (i64.load offset=40 (local.get $a))
    (i64.load offset=48 (local.get $a)) (i64.load offset=56 (local.get $a))
    (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3))))

(func $bal_add (param $a i32) (param $v0 i64) (param $v1 i64) (param $v2 i64) (param $v3 i64)
  (local $r0 i64) (local $r1 i64) (local $r2 i64) (local $r3 i64)
  (call $add256
    (i64.load offset=32 (local.get $a)) (i64.load offset=40 (local.get $a))
    (i64.load offset=48 (local.get $a)) (i64.load offset=56 (local.get $a))
    (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3))
  (local.set $r3) (local.set $r2) (local.set $r1) (local.set $r0)
  (i64.store offset=32 (local.get $a) (local.get $r0))
  (i64.store offset=40 (local.get $a) (local.get $r1))
  (i64.store offset=48 (local.get $a) (local.get $r2))
  (i64.store offset=56 (local.get $a) (local.get $r3)))

(func $bal_sub (param $a i32) (param $v0 i64) (param $v1 i64) (param $v2 i64) (param $v3 i64)
  (local $r0 i64) (local $r1 i64) (local $r2 i64) (local $r3 i64)
  (call $sub256
    (i64.load offset=32 (local.get $a)) (i64.load offset=40 (local.get $a))
    (i64.load offset=48 (local.get $a)) (i64.load offset=56 (local.get $a))
    (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3))
  (local.set $r3) (local.set $r2) (local.set $r1) (local.set $r0)
  (i64.store offset=32 (local.get $a) (local.get $r0))
  (i64.store offset=40 (local.get $a) (local.get $r1))
  (i64.store offset=48 (local.get $a) (local.get $r2))
  (i64.store offset=56 (local.get $a) (local.get $r3)))

;; ---- Storage slots: one table for every account ----
(func $slot_hash (param $a i32) (param $k0 i64) (param $k1 i64) (param $k2 i64) (param $k3 i64) (result i32)
  (local $h i64)
  (local.set $h (i64.xor
    (i64.xor (i64.xor (local.get $k0) (i64.rotl (local.get $k1) (i64.const 17)))
      (i64.xor (i64.rotl (local.get $k2) (i64.const 31)) (i64.rotl (local.get $k3) (i64.const 47))))
    (i64.extend_i32_u (local.get $a))))
  (i32.wrap_i64 (i64.shr_u (i64.mul (local.get $h) (i64.const 0x9e3779b97f4a7c15)) (i64.const 32))))

(func $sidx_grow
  (local $cap i32) (local $p i32) (local $i i32)
  (local.set $cap (i32.shl (global.get $sidx_cap) (i32.const 1)))
  (if (i32.gt_u (i32.shl (local.get $cap) (i32.const 2))
        (i32.sub (global.get $SIDX_END) (global.get $SIDX_BASE)))
    (then (unreachable)))
  (global.set $sidx_cap (local.get $cap))
  (memory.fill (global.get $SIDX_BASE) (i32.const 0) (i32.shl (local.get $cap) (i32.const 2)))
  (local.set $p (global.get $SLOT_BASE))
  (block $done (loop $each
    (br_if $done (i32.ge_u (local.get $p) (global.get $slot_top)))
    (local.set $i (i32.and
      (call $slot_hash (i32.load offset=128 (local.get $p))
        (i64.load (local.get $p)) (i64.load offset=8 (local.get $p))
        (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)))
      (i32.sub (local.get $cap) (i32.const 1))))
    (block $free (loop $probe
      (br_if $free (i32.eqz (i32.load (i32.add (global.get $SIDX_BASE) (i32.shl (local.get $i) (i32.const 2))))))
      (local.set $i (i32.and (i32.add (local.get $i) (i32.const 1)) (i32.sub (local.get $cap) (i32.const 1))))
      (br $probe)))
    (i32.store (i32.add (global.get $SIDX_BASE) (i32.shl (local.get $i) (i32.const 2))) (local.get $p))
    (local.set $p (i32.add (local.get $p) (i32.const 144)))
    (br $each))))

;; The slot record for (account, key): current value, original value,
;; transient value and warmth in one probe. Creates a zero record on first use.
(func $slot (param $a i32) (param $k0 i64) (param $k1 i64) (param $k2 i64) (param $k3 i64) (result i32)
  (local $i i32) (local $e i32) (local $mask i32) (local $cell i32)
  (local $memo i32)
  ;; Slot addresses and key/owner pairs are immutable until world_reset.
  ;; Reverts restore the record in place. Always check all five fields.
  (local.set $memo (i32.add (i32.const 0x34000)
    (i32.shl (i32.and (i32.wrap_i64 (local.get $k0)) (i32.const 63)) (i32.const 2))))
  (local.set $e (i32.load (local.get $memo)))
  (if (local.get $e) (then
    (if (i32.and
          (i32.and
            (i32.and (i64.eq (i64.load (local.get $e)) (local.get $k0))
              (i64.eq (i64.load offset=8 (local.get $e)) (local.get $k1)))
            (i32.and (i64.eq (i64.load offset=16 (local.get $e)) (local.get $k2))
              (i64.eq (i64.load offset=24 (local.get $e)) (local.get $k3))))
          (i32.eq (i32.load offset=128 (local.get $e)) (local.get $a)))
      (then (return (local.get $e))))))
  (local.set $mask (i32.sub (global.get $sidx_cap) (i32.const 1)))
  (local.set $i (i32.and
    (call $slot_hash (local.get $a) (local.get $k0) (local.get $k1) (local.get $k2) (local.get $k3))
    (local.get $mask)))
  (block $miss (loop $probe
    (local.set $cell (i32.add (global.get $SIDX_BASE) (i32.shl (local.get $i) (i32.const 2))))
    (local.set $e (i32.load (local.get $cell)))
    (br_if $miss (i32.eqz (local.get $e)))
    (if (i32.and
          (i32.and
            (i32.and (i64.eq (i64.load (local.get $e)) (local.get $k0))
              (i64.eq (i64.load offset=8 (local.get $e)) (local.get $k1)))
            (i32.and (i64.eq (i64.load offset=16 (local.get $e)) (local.get $k2))
              (i64.eq (i64.load offset=24 (local.get $e)) (local.get $k3))))
          (i32.eq (i32.load offset=128 (local.get $e)) (local.get $a)))
      (then (i32.store (local.get $memo) (local.get $e)) (return (local.get $e))))
    (local.set $i (i32.and (i32.add (local.get $i) (i32.const 1)) (local.get $mask)))
    (br $probe)))
  (local.set $e (global.get $slot_top))
  (if (i32.gt_u (i32.add (local.get $e) (i32.const 144)) (global.get $SLOT_END)) (then (unreachable)))
  (global.set $slot_top (i32.add (local.get $e) (i32.const 144)))
  (i64.store offset=32 (local.get $e) (i64.const 0))
  (i64.store offset=40 (local.get $e) (i64.const 0))
  (i64.store offset=48 (local.get $e) (i64.const 0))
  (i64.store offset=56 (local.get $e) (i64.const 0))
  (i64.store offset=64 (local.get $e) (i64.const 0))
  (i64.store offset=72 (local.get $e) (i64.const 0))
  (i64.store offset=80 (local.get $e) (i64.const 0))
  (i64.store offset=88 (local.get $e) (i64.const 0))
  (i64.store offset=96 (local.get $e) (i64.const 0))
  (i64.store offset=104 (local.get $e) (i64.const 0))
  (i64.store offset=112 (local.get $e) (i64.const 0))
  (i64.store offset=120 (local.get $e) (i64.const 0))
  (i64.store offset=128 (local.get $e) (i64.const 0))
  (i64.store offset=136 (local.get $e) (i64.const 0))
  (i64.store (local.get $e) (local.get $k0))
  (i64.store offset=8 (local.get $e) (local.get $k1))
  (i64.store offset=16 (local.get $e) (local.get $k2))
  (i64.store offset=24 (local.get $e) (local.get $k3))
  (i32.store offset=128 (local.get $e) (local.get $a))
  (i32.store offset=136 (local.get $e) (i32.load offset=84 (local.get $a)))
  (i32.store offset=84 (local.get $a) (local.get $e))
  (i32.store (local.get $cell) (local.get $e))
  (i32.store (local.get $memo) (local.get $e))
  (if (i32.gt_u
        (i32.shl (i32.div_u (i32.sub (global.get $slot_top) (global.get $SLOT_BASE)) (i32.const 144)) (i32.const 1))
        (global.get $sidx_cap))
    (then (call $sidx_grow)))
  (local.get $e))

;; Whether any slot of the account holds a nonzero value (CREATE collision).
(func $has_storage (param $a i32) (result i32)
  (local $s i32)
  (local.set $s (i32.load offset=84 (local.get $a)))
  (block $none (loop $each
    (br_if $none (i32.eqz (local.get $s)))
    (if (i64.ne (i64.const 0) (i64.or
          (i64.or (i64.load offset=32 (local.get $s)) (i64.load offset=40 (local.get $s)))
          (i64.or (i64.load offset=48 (local.get $s)) (i64.load offset=56 (local.get $s)))))
      (then (return (i32.const 1))))
    (local.set $s (i32.load offset=136 (local.get $s)))
    (br $each)))
  (i32.const 0))

;; ---- Code objects ----
;; Allocate a code object holding a copy of [$src, $src + $n) in the
;; persistent arena ($persist = 1) or the per-transaction arena.
(func $code_new (param $persist i32) (param $src i32) (param $n i32) (result i32)
  (local $o i32) (local $size i32) (local $end i32)
  (local.set $size (i32.and (i32.add (local.get $n) (i32.const 135)) (i32.const -8)))
  (if (local.get $persist)
    (then
      (local.set $o (global.get $pcode_top))
      (local.set $end (global.get $PCODE_END)))
    (else
      (local.set $o (global.get $tcode_top))
      (local.set $end (global.get $TCODE_END))))
  (if (i32.gt_u (local.get $size) (i32.sub (local.get $end) (local.get $o))) (then (unreachable)))
  (if (local.get $persist)
    (then (global.set $pcode_top (i32.add (local.get $o) (local.get $size))))
    (else (global.set $tcode_top (i32.add (local.get $o) (local.get $size)))))
  (memory.fill (local.get $o) (i32.const 0) (i32.const 64))
  (i32.store (local.get $o) (local.get $n))
  (i32.store offset=52 (local.get $o) (local.get $persist))
  (memory.copy (i32.add (local.get $o) (i32.const 64)) (local.get $src) (local.get $n))
  (memory.fill (i32.add (i32.add (local.get $o) (i32.const 64)) (local.get $n)) (i32.const 0)
    (i32.sub (i32.sub (local.get $size) (i32.const 64)) (local.get $n)))
  (local.get $o))

;; Bump allocation of schedule space next to the code. Returns 0 when the
;; arena is full: the code then simply stays in Tier 0.
(func $code_alloc (param $persist i32) (param $size i32) (result i32)
  (local $o i32) (local $end i32)
  (local.set $size (i32.and (i32.add (local.get $size) (i32.const 7)) (i32.const -8)))
  (if (local.get $persist)
    (then
      (local.set $o (global.get $pcode_top))
      (local.set $end (global.get $PCODE_END)))
    (else
      (local.set $o (global.get $tcode_top))
      (local.set $end (global.get $TCODE_END))))
  (if (i32.gt_u (local.get $size) (i32.sub (local.get $end) (local.get $o))) (then (return (i32.const 0))))
  (if (local.get $persist)
    (then (global.set $pcode_top (i32.add (local.get $o) (local.get $size))))
    (else (global.set $tcode_top (i32.add (local.get $o) (local.get $size)))))
  (local.get $o))

;; keccak256 of the code as a stack word, cached in the object.
(func $code_hash (param $o i32) (result i64 i64 i64 i64)
  (local $h0 i64) (local $h1 i64) (local $h2 i64) (local $h3 i64)
  (if (i32.eqz (local.get $o)) (then (return
    (i64.const 0x7bfad8045d85a470) (i64.const 0xe500b653ca82273b)
    (i64.const 0x927e7db2dcc703c0) (i64.const 0xc5d2460186f7233c))))
  (if (i32.eqz (i32.load offset=4 (local.get $o))) (then
    (call $keccak_word (i32.add (local.get $o) (i32.const 64)) (i32.load (local.get $o)))
    (local.set $h3) (local.set $h2) (local.set $h1) (local.set $h0)
    (i64.store offset=8 (local.get $o) (local.get $h0))
    (i64.store offset=16 (local.get $o) (local.get $h1))
    (i64.store offset=24 (local.get $o) (local.get $h2))
    (i64.store offset=32 (local.get $o) (local.get $h3))
    (i32.store offset=4 (local.get $o) (i32.const 1))))
  (i64.load offset=8 (local.get $o)) (i64.load offset=16 (local.get $o))
  (i64.load offset=24 (local.get $o)) (i64.load offset=32 (local.get $o)))

;; The persistent code object for these bytes, shared by hash. Its heat and
;; schedule survive world_reset. 4096 buckets at 0x30000, chained through +48.
(func $code_intern (param $src i32) (param $n i32) (result i32)
  (local $h0 i64) (local $h1 i64) (local $h2 i64) (local $h3 i64) (local $b i32) (local $o i32)
  (call $keccak_word (local.get $src) (local.get $n))
  (local.set $h3) (local.set $h2) (local.set $h1) (local.set $h0)
  (local.set $b (i32.add (i32.const 0x30000)
    (i32.shl (i32.and (i32.wrap_i64 (local.get $h0)) (i32.const 4095)) (i32.const 2))))
  (local.set $o (i32.load (local.get $b)))
  (block $miss (loop $chain
    (br_if $miss (i32.eqz (local.get $o)))
    (if (i32.and
          (i32.and (i64.eq (i64.load offset=8 (local.get $o)) (local.get $h0))
            (i64.eq (i64.load offset=16 (local.get $o)) (local.get $h1)))
          (i32.and (i64.eq (i64.load offset=24 (local.get $o)) (local.get $h2))
            (i64.eq (i64.load offset=32 (local.get $o)) (local.get $h3))))
      (then (return (local.get $o))))
    (local.set $o (i32.load offset=48 (local.get $o)))
    (br $chain)))
  (local.set $o (call $code_new (i32.const 1) (local.get $src) (local.get $n)))
  (i64.store offset=8 (local.get $o) (local.get $h0))
  (i64.store offset=16 (local.get $o) (local.get $h1))
  (i64.store offset=24 (local.get $o) (local.get $h2))
  (i64.store offset=32 (local.get $o) (local.get $h3))
  (i32.store offset=4 (local.get $o) (i32.const 1))
  (i32.store offset=48 (local.get $o) (i32.load (local.get $b)))
  (i32.store (local.get $b) (local.get $o))
  (local.get $o))

;; ---- Reset ----
(func $world_reset (export "world_reset")
  (global.set $acct_top (global.get $ACCT_BASE))
  (global.set $aidx_cap (i32.const 1024))
  (memory.fill (global.get $AIDX_BASE) (i32.const 0) (i32.const 4096))
  (memory.fill (i32.const 0x34000) (i32.const 0) (i32.const 256))
  (global.set $slot_top (global.get $SLOT_BASE))
  (global.set $sidx_cap (i32.const 4096))
  (memory.fill (global.get $SIDX_BASE) (i32.const 0) (i32.const 16384))
  (global.set $jtop (global.get $JOURNAL_BASE))
  (global.set $logs_len (i32.const 0))
  (global.set $tcode_top (global.get $TCODE_BASE))
  (global.set $refund (i64.const 0))
  (global.set $ret_len (i32.const 0))
  (global.set $fp (global.get $CTX_BASE))
  (global.set $mem (global.get $MEM_BASE))
  (global.set $msize (i32.const 0)))

;; ---- Host loading and inspection ----
(func (export "acct_load")
  (param $addr i32) (param $bal i32) (param $nonce i64) (param $code i32) (param $n i32) (result i32)
  (local $a i32)
  (local.set $a (call $account_at (local.get $addr)))
  (i32.store8 offset=76 (local.get $a) (i32.const 1))
  (i64.store offset=64 (local.get $a) (local.get $nonce))
  (memory.copy (i32.add (local.get $a) (i32.const 32)) (local.get $bal) (i32.const 32))
  (i32.store offset=72 (local.get $a)
    (if (result i32) (local.get $n)
      (then (call $code_intern (local.get $code) (local.get $n)))
      (else (i32.const 0))))
  (local.get $a))

(func (export "slot_load") (param $a i32) (param $key i32) (param $val i32)
  (local $s i32)
  (local.set $s (call $slot (local.get $a)
    (i64.load (local.get $key)) (i64.load offset=8 (local.get $key))
    (i64.load offset=16 (local.get $key)) (i64.load offset=24 (local.get $key))))
  (memory.copy (i32.add (local.get $s) (i32.const 32)) (local.get $val) (i32.const 32))
  (memory.copy (i32.add (local.get $s) (i32.const 64)) (local.get $val) (i32.const 32)))

(func (export "acct_count") (result i32)
  (i32.div_u (i32.sub (global.get $acct_top) (global.get $ACCT_BASE)) (i32.const 96)))
(func (export "acct_at") (param $i i32) (result i32)
  (i32.add (global.get $ACCT_BASE) (i32.mul (local.get $i) (i32.const 96))))
(func (export "slot_count") (result i32)
  (i32.div_u (i32.sub (global.get $slot_top) (global.get $SLOT_BASE)) (i32.const 144)))
(func (export "slot_at") (param $i i32) (result i32)
  (i32.add (global.get $SLOT_BASE) (i32.mul (local.get $i) (i32.const 144))))
(func (export "acct_code_hash") (param $a i32) (param $out i32)
  (local $h0 i64) (local $h1 i64) (local $h2 i64) (local $h3 i64)
  (call $code_hash (i32.load offset=72 (local.get $a)))
  (local.set $h3) (local.set $h2) (local.set $h1) (local.set $h0)
  (call $store_be (local.get $out) (local.get $h0) (local.get $h1) (local.get $h2) (local.get $h3)))
