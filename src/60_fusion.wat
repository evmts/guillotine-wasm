;; ---- Tier 1: schedules, basic blocks and superinstruction fusion ----
;; A schedule is a flat array of 8-byte items {h:u16, a:u16, b:u32}; wider PUSH
;; data follows its item as one or four raw words. Every basic block starts
;; with a BEGIN item that checks the stack once and charges the block's static
;; gas once. A schedule fills in one region at a time: the map holds, per code
;; offset, the item index of a compiled block entry or a visit countdown. An
;; entry is compiled on its third visit; colder code stays in Tier 0.
;;
;; Schedule record: 0 items:i32, 4 count:i32, 8 map:i32, 12 cap:i32, then the
;; map (codelen + 1 words) and the items (3 * codelen + 16).
;;
;; Handler ids above 255 (host/names.h mirrors the fusion names):
;;   256 BEGIN  257 T0NEXT  258 PUSH  259 PUSH64  260 PUSH256  261 POP_RUN
;;   262 PUSH_JUMP  263 PUSH_JUMPI  264 ISZERO_PUSH_JUMPI  265 LT_PUSH_JUMPI
;;   266 GT_PUSH_JUMPI  267 EQ_PUSH_JUMPI  268 AND_MASK160  269 FALL
;;   270 SWAP1_POP  271 PUSH_MLOAD  272 PUSH_MSTORE  273 MLOAD_PUSH_SAR
;;   274 DUP_ADD_MLOAD  275 DUP_DUP_LT_PUSH_JUMPI  276 DUP_DUP_GT_PUSH_JUMPI
;;   277 DUP_DUP_EQ_PUSH_JUMPI  278 DUP_ISZERO_PUSH_JUMPI  279 DUP1_SWAP2_ADD
;;   280 PUSH_ADD  281 PUSH_SUB  282 PUSH_MUL  283 PUSH_AND  284 PUSH_OR
;;   285 PUSH_XOR  286 PUSH_LT  287 PUSH_GT  288 PUSH_EQ  289 PUSH_SHL
;;   290 PUSH_SHR  292 PUSH_SAR
;;   296 DUP_ADD  297 DUP_SUB  298 DUP_MUL  299 DUP_AND  300 DUP_OR  301 DUP_XOR
;;   302 DUP_LT  303 DUP_GT  304 DUP_EQ  305 SWAP1_SUB
;;   306 DUP1_SWAP2_MUL  307 PUSH_SWAP1_DIV
;; SWAP1 before a commutative operation is dropped, and SWAP1 before LT, GT,
;; SLT or SGT becomes the mirrored comparison; those reuse the opcode's handler.
;;
;; A fused item stands for its opcodes in order: $blk_use accounts for each of
;; them, so the block's gas and stack bounds are those of the unfused code.

(global $hot (mut i32) (i32.const 3))     ;; visits before an entry is compiled
(global $b_out (mut i32) (i32.const 0))   ;; next free item
(global $b_blk (mut i32) (i32.const 0))   ;; open block's BEGIN item, 0 when closed
(global $b_need (mut i32) (i32.const 0))  ;; words the block needs on entry
(global $b_peak (mut i32) (i32.const 0))  ;; highest growth above the entry depth
(global $b_delta (mut i32) (i32.const 0)) ;; net growth so far
(global $b_gas (mut i32) (i32.const 0))   ;; static gas so far

;; Allocate an empty schedule for code object $o. Returns it, or 0 when the
;; arena has no room; the code then stays in Tier 0.
(func $sched_new (param $o i32) (result i32)
  (local $s i32) (local $n i32) (local $mapsz i32)
  (local.set $n (i32.load (local.get $o)))
  (local.set $mapsz (i32.and (i32.add (i32.shl (i32.add (local.get $n) (i32.const 1)) (i32.const 2)) (i32.const 7))
    (i32.const -8)))
  (local.set $s (call $code_alloc (i32.load offset=52 (local.get $o))
    (i32.add (i32.add (i32.const 16) (local.get $mapsz))
      (i32.shl (i32.add (i32.mul (local.get $n) (i32.const 3)) (i32.const 16)) (i32.const 3)))))
  (if (i32.eqz (local.get $s)) (then (return (i32.const 0))))
  (i32.store offset=8 (local.get $s) (i32.add (local.get $s) (i32.const 16)))
  (i32.store (local.get $s) (i32.add (i32.add (local.get $s) (i32.const 16)) (local.get $mapsz)))
  (i32.store offset=4 (local.get $s) (i32.const 0))
  (i32.store offset=12 (local.get $s) (i32.add (i32.mul (local.get $n) (i32.const 3)) (i32.const 16)))
  (memory.fill (i32.add (local.get $s) (i32.const 16)) (i32.const 255) (local.get $mapsz))
  (i32.store offset=44 (local.get $o) (local.get $s))
  (local.get $s))

;; Give the running frame's code a schedule (creating an empty one if needed).
;; Leaves $sched at 0 when there is no room for one.
(func $adopt
  (local $s i32)
  (local.set $s (i32.load offset=44 (global.get $cobj)))
  (if (i32.eqz (local.get $s)) (then
    (local.set $s (call $sched_new (global.get $cobj)))
    (if (i32.eqz (local.get $s)) (then (return)))))
  (global.set $sched (local.get $s))
  (global.set $items (i32.load (local.get $s)))
  (global.set $map (i32.load offset=8 (local.get $s))))

;; Warm benchmarks: every cached contract that has run gets a schedule, the
;; state of a node that has seen this code before. Its regions still compile
;; only on their third visit.
(func (export "bench_prime")
  (local $b i32) (local $o i32)
  (loop $bucket
    (local.set $o (i32.load (i32.add (i32.const 0x30000) (i32.shl (local.get $b) (i32.const 2)))))
    (block $end (loop $chain
      (br_if $end (i32.eqz (local.get $o)))
      (if (i32.and
            (i32.and (i32.ne (i32.load offset=40 (local.get $o)) (i32.const 0))
              (i32.eqz (i32.load offset=44 (local.get $o))))
            (i32.le_u (i32.load (local.get $o)) (i32.const 49152)))
        (then (drop (call $sched_new (local.get $o)))))
      (local.set $o (i32.load offset=48 (local.get $o)))
      (br $chain)))
    (local.set $b (i32.add (local.get $b) (i32.const 1)))
    (br_if $bucket (i32.lt_u (local.get $b) (i32.const 4096)))))

;; Record an arrival at code offset $t. Returns the item index of its block
;; once the entry is hot, COLD (0xfffffffe) while it should stay in Tier 0, or
;; BAD (0xffffffff) when a jump lands on a 0x5b byte inside PUSH data.
(func $visit (param $t i32) (param $known i32) (result i32)
  (local $mp i32) (local $v i32)
  (local.set $mp (i32.add (global.get $map) (i32.shl (local.get $t) (i32.const 2))))
  (local.set $v (i32.load (local.get $mp)))
  (if (i32.and (i32.eq (local.get $v) (i32.const -1)) (i32.eqz (local.get $known))) (then
    (if (i32.eqz (call $is_boundary (global.get $code) (local.get $t)))
      (then (return (i32.const -1))))))
  (if (i32.ge_u (i32.sub (i32.const 0) (local.get $v)) (global.get $hot))
    (then (return (call $region (local.get $t)))))
  (i32.store (local.get $mp) (i32.sub (local.get $v) (i32.const 1)))
  (i32.const 0xfffffffe))

(func $blk_open
  (if (i32.eqz (global.get $b_blk)) (then
    (global.set $b_blk (global.get $b_out))
    (global.set $b_out (i32.add (global.get $b_out) (i32.const 8)))
;;@T     (if (i32.eq (i32.load (i32.const 0x10174)) (i32.const 2)) (then (call $prof (i32.const 4) (i32.const 0))))
    (global.set $b_need (i32.const 0))
    (global.set $b_peak (i32.const 0))
    (global.set $b_delta (i32.const 0))
    (global.set $b_gas (i32.const 0)))))

;; Write the open block's BEGIN item: {h: 256, a: need, b: gas | peak << 20}.
;; need and peak saturate at 1025, which no stack depth satisfies.
(func $blk_close
  (if (global.get $b_blk) (then
    (i32.store16 (global.get $b_blk) (i32.const 256))
    (i32.store16 offset=2 (global.get $b_blk)
      (select (i32.const 1025) (global.get $b_need) (i32.gt_s (global.get $b_need) (i32.const 1024))))
    (i32.store offset=4 (global.get $b_blk)
      (i32.or (global.get $b_gas)
        (i32.shl
          (select (i32.const 1025) (global.get $b_peak) (i32.gt_s (global.get $b_peak) (i32.const 1024)))
          (i32.const 20))))
    (global.set $b_blk (i32.const 0)))))

;; Account for opcode $op in the open block. verify/safety.py proves that
;; a depth passing the BEGIN check passes every opcode's own check.
(func $blk_use (param $op i32)
  (local $q i32) (local $t i32)
  (local.set $q (i32.add (global.get $OPTAB) (i32.shl (local.get $op) (i32.const 3))))
  (local.set $t (i32.sub (i32.load16_u (local.get $q)) (global.get $b_delta)))
  (if (i32.gt_s (local.get $t) (global.get $b_need)) (then (global.set $b_need (local.get $t))))
  (global.set $b_delta (i32.add (global.get $b_delta) (i32.load16_s offset=6 (local.get $q))))
  (if (i32.gt_s (global.get $b_delta) (global.get $b_peak)) (then (global.set $b_peak (global.get $b_delta))))
  (global.set $b_gas (i32.add (global.get $b_gas) (i32.load16_u offset=4 (local.get $q)))))

(func $emit (param $h i32) (param $a i32) (param $b i32)
  (i32.store16 (global.get $b_out) (local.get $h))
  (i32.store16 offset=2 (global.get $b_out) (local.get $a))
  (i32.store offset=4 (global.get $b_out) (local.get $b))
  (global.set $b_out (i32.add (global.get $b_out) (i32.const 8))))

(func $emit_raw (param $v i64)
  (i64.store (global.get $b_out) (local.get $v))
  (global.set $b_out (i32.add (global.get $b_out) (i32.const 8))))

;; A static jump target: the offset itself when it is a 0x5b byte inside the
;; code, else codelen, which never maps to an item and fails at run time.
(func $dest (param $i0 i64) (param $i1 i64) (param $i2 i64) (param $i3 i64) (result i32)
  (if (i32.and
        (i64.eqz (i64.or (i64.or (local.get $i1) (local.get $i2)) (local.get $i3)))
        (i64.lt_u (local.get $i0) (i64.extend_i32_u (global.get $codelen))))
    (then (if (i32.eq (i32.load8_u (i32.add (global.get $code) (i32.wrap_i64 (local.get $i0)))) (i32.const 0x5b))
      (then (return (i32.wrap_i64 (local.get $i0)))))))
  (global.get $codelen))

;; The PUSH+OP handler for opcode $op, or 0 when there is none in this fork.
(func $imm_handler (param $op i32) (result i32)
  (local $h i32)
  (block $found
    (local.set $h (i32.const 280)) (br_if $found (i32.eq (local.get $op) (i32.const 0x01)))
    (local.set $h (i32.const 281)) (br_if $found (i32.eq (local.get $op) (i32.const 0x03)))
    (local.set $h (i32.const 282)) (br_if $found (i32.eq (local.get $op) (i32.const 0x02)))
    (local.set $h (i32.const 283)) (br_if $found (i32.eq (local.get $op) (i32.const 0x16)))
    (local.set $h (i32.const 284)) (br_if $found (i32.eq (local.get $op) (i32.const 0x17)))
    (local.set $h (i32.const 285)) (br_if $found (i32.eq (local.get $op) (i32.const 0x18)))
    (local.set $h (i32.const 286)) (br_if $found (i32.eq (local.get $op) (i32.const 0x10)))
    (local.set $h (i32.const 287)) (br_if $found (i32.eq (local.get $op) (i32.const 0x11)))
    (local.set $h (i32.const 288)) (br_if $found (i32.eq (local.get $op) (i32.const 0x14)))
    (local.set $h (i32.const 289)) (br_if $found (i32.eq (local.get $op) (i32.const 0x1b)))
    (local.set $h (i32.const 290)) (br_if $found (i32.eq (local.get $op) (i32.const 0x1c)))
    (local.set $h (i32.const 292)) (br_if $found (i32.eq (local.get $op) (i32.const 0x1d)))
    (return (i32.const 0)))
  (select (i32.const 0) (local.get $h)
    (i32.eq (i32.load16_u (i32.add (global.get $OPTAB) (i32.shl (local.get $op) (i32.const 3)))) (i32.const 0xffff))))

;; The DUPn+OP handler for opcode $op, or 0 when there is none.
(func $dup_handler (param $op i32) (result i32)
  (local $h i32)
  (block $found
    (local.set $h (i32.const 296)) (br_if $found (i32.eq (local.get $op) (i32.const 0x01)))
    (local.set $h (i32.const 297)) (br_if $found (i32.eq (local.get $op) (i32.const 0x03)))
    (local.set $h (i32.const 298)) (br_if $found (i32.eq (local.get $op) (i32.const 0x02)))
    (local.set $h (i32.const 299)) (br_if $found (i32.eq (local.get $op) (i32.const 0x16)))
    (local.set $h (i32.const 300)) (br_if $found (i32.eq (local.get $op) (i32.const 0x17)))
    (local.set $h (i32.const 301)) (br_if $found (i32.eq (local.get $op) (i32.const 0x18)))
    (local.set $h (i32.const 302)) (br_if $found (i32.eq (local.get $op) (i32.const 0x10)))
    (local.set $h (i32.const 303)) (br_if $found (i32.eq (local.get $op) (i32.const 0x11)))
    (local.set $h (i32.const 304)) (br_if $found (i32.eq (local.get $op) (i32.const 0x14)))
    (return (i32.const 0)))
  (local.get $h))

;; What SWAP1 followed by opcode $op becomes: the same handler for a commutative
;; operation, the mirrored comparison, the reversed subtraction, or 0.
(func $swap1_handler (param $op i32) (result i32)
  (if (i32.or
        (i32.or (i32.eq (local.get $op) (i32.const 0x01)) (i32.eq (local.get $op) (i32.const 0x02)))
        (i32.or (i32.eq (local.get $op) (i32.const 0x14))
          (i32.and (i32.ge_u (local.get $op) (i32.const 0x16)) (i32.le_u (local.get $op) (i32.const 0x18)))))
    (then (return (local.get $op))))
  (if (i32.eq (local.get $op) (i32.const 0x03)) (then (return (i32.const 305))))
  (if (i32.eq (local.get $op) (i32.const 0x10)) (then (return (i32.const 0x11))))
  (if (i32.eq (local.get $op) (i32.const 0x11)) (then (return (i32.const 0x10))))
  (if (i32.eq (local.get $op) (i32.const 0x12)) (then (return (i32.const 0x13))))
  (if (i32.eq (local.get $op) (i32.const 0x13)) (then (return (i32.const 0x12))))
  (i32.const 0))

;; Compile from $start, which begins an instruction, to the next unconditional
;; exit, already compiled JUMPDEST, or conditional jump at least 128 bytes
;; past the start. Returns the index of the region's first item.
(func $region (param $start i32) (result i32)
  (local $c i32) (local $n i32) (local $pc i32) (local $op i32) (local $nb i32) (local $len i32)
  (local $nx i32) (local $first i32) (local $small i32) (local $h i32) (local $k i32) (local $mp i32)
  (local $third i32) (local $n1 i32)
  (local $s i32) (local $i0 i64) (local $i1 i64) (local $i2 i64) (local $i3 i64)
;;@T   (if (i32.eq (i32.load (i32.const 0x10174)) (i32.const 2)) (then (call $prof (i32.const 6) (i32.const 0))))
  (local.set $c (global.get $code))
  (local.set $n (global.get $codelen))
  (local.set $s (global.get $sched))
  (local.set $pc (local.get $start))
  (local.set $first (i32.load offset=4 (local.get $s)))
  (global.set $b_out (i32.add (global.get $items) (i32.shl (local.get $first) (i32.const 3))))
  (global.set $b_blk (i32.const 0))
  (block $done
    (block $eof
      (loop $loop
        (br_if $eof (i32.ge_u (local.get $pc) (local.get $n)))
        ;; The worst instruction emits six items. Never write past the reservation.
        (if (i32.gt_u (i32.add (i32.shr_u (i32.sub (global.get $b_out) (global.get $items)) (i32.const 3)) (i32.const 8))
              (i32.load offset=12 (local.get $s)))
          (then (unreachable)))
        (local.set $op (i32.load8_u (i32.add (local.get $c) (local.get $pc))))
        (if (i32.eq (local.get $op) (i32.const 0x5b)) (then
          (call $blk_close)
          (local.set $mp (i32.add (global.get $map) (i32.shl (local.get $pc) (i32.const 2))))
          (if (i32.lt_u (i32.load (local.get $mp)) (i32.const 0xffffff00)) (then
            ;; Join the region that already owns this JUMPDEST.
            (call $emit (i32.const 269) (i32.const 0) (local.get $pc))
            (br $done)))
          (call $blk_open)
          (i32.store (local.get $mp) (i32.shr_u (i32.sub (global.get $b_blk) (global.get $items)) (i32.const 3)))
          (local.set $pc (i32.add (local.get $pc) (i32.const 1)))
          (global.set $b_gas (i32.const 1))
          (br $loop)))
        ;; The gas field of a BEGIN item holds 20 bits.
        (if (i32.gt_u (global.get $b_gas) (i32.const 900000)) (then (call $blk_close)))
        (call $blk_open)
        (if (i32.eq (i32.load16_u (i32.add (global.get $OPTAB) (i32.shl (local.get $op) (i32.const 3)))) (i32.const 0xffff))
          (then (call $emit (i32.const 0xfe) (i32.const 0) (i32.const 0)) (br $done)))
        (local.set $nb (i32.load8_u (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 1))))
        ;; ---- MLOAD, PUSH s, SAR with s >= 192 ----
        (if (i32.and (i32.eq (local.get $op) (i32.const 0x51))
              (i32.lt_u (i32.sub (local.get $nb) (i32.const 0x60)) (i32.const 32)))
          (then
            (local.set $len (i32.sub (local.get $nb) (i32.const 0x5f)))
            (local.set $nx (i32.add (i32.add (local.get $pc) (local.get $len)) (i32.const 2)))
            (if (i32.and
                  (i32.and (i32.lt_u (local.get $nx) (local.get $n))
                    (i32.eq (i32.load8_u (i32.add (local.get $c) (local.get $nx))) (i32.const 0x1d)))
                  (i32.ne (i32.load16_u (i32.add (global.get $OPTAB) (i32.const 232))) (i32.const 0xffff)))
              (then
                (call $push_imm (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 2)) (local.get $len))
                (local.set $i3) (local.set $i2) (local.set $i1) (local.set $i0)
                (local.set $small (i64.eqz (i64.or (i64.or (local.get $i1) (local.get $i2)) (local.get $i3))))
                (if (i32.or (i32.eqz (local.get $small)) (i64.ge_u (local.get $i0) (i64.const 192))) (then
                  (call $blk_use (local.get $op))
                  (call $blk_use (local.get $nb))
                  (call $blk_use (i32.const 0x1d))
                  ;; a = shift - 192, capped at 63 (every larger shift only keeps the sign)
                  (call $emit (i32.const 273)
                    (select (i32.sub (i32.wrap_i64 (local.get $i0)) (i32.const 192)) (i32.const 63)
                      (i32.and (local.get $small) (i64.lt_u (local.get $i0) (i64.const 256))))
                    (i32.const 0))
                  (local.set $pc (i32.add (local.get $nx) (i32.const 1)))
                  (br $loop)))))))
        ;; ---- PUSH0..PUSH32 and what follows it ----
        (if (i32.lt_u (i32.sub (local.get $op) (i32.const 0x5f)) (i32.const 33)) (then
          (local.set $len (i32.sub (local.get $op) (i32.const 0x5f)))
          (local.set $nx (i32.add (i32.add (local.get $pc) (i32.const 1)) (local.get $len)))
          (local.set $i0 (i64.const 0)) (local.set $i1 (i64.const 0))
          (local.set $i2 (i64.const 0)) (local.set $i3 (i64.const 0))
          (if (local.get $len) (then
            (call $push_imm (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 1)) (local.get $len))
            (local.set $i3) (local.set $i2) (local.set $i1) (local.set $i0)))
          (local.set $small (i32.and
            (i64.eqz (i64.or (i64.or (local.get $i1) (local.get $i2)) (local.get $i3)))
            (i64.le_u (local.get $i0) (i64.const 0xffffffff))))
          ;; The byte after the immediate; the zero padding reads as STOP past the end.
          (local.set $nb (i32.load8_u (i32.add (local.get $c) (local.get $nx))))
          (call $blk_use (local.get $op))
          (local.set $pc (i32.add (local.get $nx) (i32.const 1)))
          (if (i32.eq (local.get $nb) (i32.const 0x56)) (then
            (call $blk_use (local.get $nb))
            (call $emit (i32.const 262) (i32.const 0) (call $dest (local.get $i0) (local.get $i1) (local.get $i2) (local.get $i3)))
            (br $done)))
          (if (i32.eq (local.get $nb) (i32.const 0x57)) (then
            (call $blk_use (local.get $nb))
            (call $emit (i32.const 263) (i32.const 0) (call $dest (local.get $i0) (local.get $i1) (local.get $i2) (local.get $i3)))
            (call $blk_close)
            (if (i32.and (i32.ge_u (i32.sub (local.get $pc) (local.get $start)) (i32.const 128))
                  (i32.lt_u (local.get $pc) (local.get $n)))
              (then (call $emit (i32.const 269) (i32.const 0) (local.get $pc)) (br $done)))
            (br $loop)))
          (if (local.get $small) (then
            ;; Nonzero 32-bit constant divisor. The following item holds
            ;; floor((2^64-1)/d), including the special case d=1.
            (if (i32.and (i32.eq (local.get $nb) (i32.const 0x90))
                  (i32.and (i64.ne (local.get $i0) (i64.const 0))
                    (i32.eq (i32.load8_u (i32.add (local.get $c) (local.get $pc))) (i32.const 4))))
              (then
                (call $blk_use (local.get $nb))
                (call $blk_use (i32.const 4))
                (call $emit (i32.const 307) (i32.const 0) (i32.wrap_i64 (local.get $i0)))
                (call $emit_raw (i64.div_u (i64.const -1) (local.get $i0)))
                (local.set $pc (i32.add (local.get $pc) (i32.const 1)))
                (br $loop)))
            (local.set $h (call $imm_handler (local.get $nb)))
            (if (i32.eq (local.get $nb) (i32.const 0x51)) (then (local.set $h (i32.const 271))))
            (if (i32.eq (local.get $nb) (i32.const 0x52)) (then (local.set $h (i32.const 272))))
            (if (local.get $h) (then
              (call $blk_use (local.get $nb))
              (call $emit (local.get $h) (i32.const 0) (i32.wrap_i64 (local.get $i0)))
              (br $loop)))))
          (if (i32.and (i32.eq (local.get $nb) (i32.const 0x16))
                (i32.and
                  (i32.and (i64.eq (local.get $i0) (i64.const -1)) (i64.eq (local.get $i1) (i64.const -1)))
                  (i32.and (i64.eq (local.get $i2) (i64.const 0xffffffff)) (i64.eqz (local.get $i3)))))
            (then
              (call $blk_use (local.get $nb))
              (call $emit (i32.const 268) (i32.const 0) (i32.const 0))
              (br $loop)))
          ;; A plain PUSH in its narrowest form.
          (local.set $pc (local.get $nx))
          (if (local.get $small)
            (then (call $emit (i32.const 258) (i32.const 0) (i32.wrap_i64 (local.get $i0))))
            (else (if (i64.eqz (i64.or (i64.or (local.get $i1) (local.get $i2)) (local.get $i3)))
              (then
                (call $emit (i32.const 259) (i32.const 0) (i32.const 0))
                (call $emit_raw (local.get $i0)))
              (else
                (call $emit (i32.const 260) (i32.const 0) (i32.const 0))
                (call $emit_raw (local.get $i0)) (call $emit_raw (local.get $i1))
                (call $emit_raw (local.get $i2)) (call $emit_raw (local.get $i3))))))
          (br $loop)))
        ;; ---- LT/GT/EQ/ISZERO, PUSH target, JUMPI ----
        (if (i32.and
              (i32.or (i32.or (i32.eq (local.get $op) (i32.const 0x10)) (i32.eq (local.get $op) (i32.const 0x11)))
                (i32.or (i32.eq (local.get $op) (i32.const 0x14)) (i32.eq (local.get $op) (i32.const 0x15))))
              (i32.lt_u (i32.sub (local.get $nb) (i32.const 0x60)) (i32.const 32)))
          (then
            (local.set $len (i32.sub (local.get $nb) (i32.const 0x5f)))
            (local.set $nx (i32.add (i32.add (local.get $pc) (local.get $len)) (i32.const 2)))
            (if (i32.and (i32.lt_u (local.get $nx) (local.get $n))
                  (i32.eq (i32.load8_u (i32.add (local.get $c) (local.get $nx))) (i32.const 0x57)))
              (then
                (call $push_imm (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 2)) (local.get $len))
                (local.set $i3) (local.set $i2) (local.set $i1) (local.set $i0)
                (call $blk_use (local.get $op))
                (call $blk_use (local.get $nb))
                (call $blk_use (i32.const 0x57))
                (call $emit
                  (select (i32.const 264)
                    (select (i32.const 265)
                      (select (i32.const 266) (i32.const 267) (i32.eq (local.get $op) (i32.const 0x11)))
                      (i32.eq (local.get $op) (i32.const 0x10)))
                    (i32.eq (local.get $op) (i32.const 0x15)))
                  (i32.const 0) (call $dest (local.get $i0) (local.get $i1) (local.get $i2) (local.get $i3)))
                (local.set $pc (i32.add (local.get $nx) (i32.const 1)))
                (call $blk_close)
                (if (i32.and (i32.ge_u (i32.sub (local.get $pc) (local.get $start)) (i32.const 128))
                      (i32.lt_u (local.get $pc) (local.get $n)))
                  (then (call $emit (i32.const 269) (i32.const 0) (local.get $pc)) (br $done)))
                (br $loop)))))
        ;; ---- A run of POPs ----
        (if (i32.eq (local.get $op) (i32.const 0x50)) (then
          (local.set $k (i32.const 0))
          (block $counted (loop $run
            (br_if $counted (i32.ge_u (local.get $pc) (local.get $n)))
            (br_if $counted (i32.ne (i32.load8_u (i32.add (local.get $c) (local.get $pc))) (i32.const 0x50)))
            (br_if $counted (i32.ge_u (local.get $k) (i32.const 1000)))
            (call $blk_use (i32.const 0x50))
            (local.set $pc (i32.add (local.get $pc) (i32.const 1)))
            (local.set $k (i32.add (local.get $k) (i32.const 1)))
            (br $run)))
          (call $emit (select (i32.const 0x50) (i32.const 261) (i32.eq (local.get $k) (i32.const 1)))
            (local.get $k) (i32.const 0))
          (br $loop)))
        ;; ---- DUPn and what follows it ----
        (if (i32.lt_u (i32.sub (local.get $op) (i32.const 0x80)) (i32.const 16)) (then
          (local.set $n1 (i32.sub (local.get $op) (i32.const 0x7f)))
          (local.set $third (i32.load8_u (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 2))))
          ;; DUPi, DUPj, LT/GT/EQ, PUSH target, JUMPI
          (if (i32.and
                (i32.lt_u (i32.sub (local.get $nb) (i32.const 0x80)) (i32.const 16))
                (i32.or (i32.or (i32.eq (local.get $third) (i32.const 0x10)) (i32.eq (local.get $third) (i32.const 0x11)))
                  (i32.eq (local.get $third) (i32.const 0x14))))
            (then
              (local.set $h (i32.load8_u (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 3))))
              (local.set $len (i32.sub (local.get $h) (i32.const 0x5f)))
              (local.set $nx (i32.add (i32.add (local.get $pc) (local.get $len)) (i32.const 4)))
              (if (i32.and (i32.lt_u (i32.sub (local.get $h) (i32.const 0x60)) (i32.const 32))
                    (i32.and (i32.lt_u (local.get $nx) (local.get $n))
                      (i32.eq (i32.load8_u (i32.add (local.get $c) (local.get $nx))) (i32.const 0x57))))
                (then
                  (call $push_imm (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 4)) (local.get $len))
                  (local.set $i3) (local.set $i2) (local.set $i1) (local.set $i0)
                  (call $blk_use (local.get $op))
                  (call $blk_use (local.get $nb))
                  (call $blk_use (local.get $third))
                  (call $blk_use (local.get $h))
                  (call $blk_use (i32.const 0x57))
                  (call $emit
                    (select (i32.const 275) (select (i32.const 276) (i32.const 277) (i32.eq (local.get $third) (i32.const 0x11)))
                      (i32.eq (local.get $third) (i32.const 0x10)))
                    (i32.or (i32.sub (local.get $op) (i32.const 0x80))
                      (i32.shl (i32.sub (local.get $nb) (i32.const 0x80)) (i32.const 4)))
                    (call $dest (local.get $i0) (local.get $i1) (local.get $i2) (local.get $i3)))
                  (local.set $pc (i32.add (local.get $nx) (i32.const 1)))
                  (call $blk_close)
            (if (i32.and (i32.ge_u (i32.sub (local.get $pc) (local.get $start)) (i32.const 128))
                  (i32.lt_u (local.get $pc) (local.get $n)))
              (then (call $emit (i32.const 269) (i32.const 0) (local.get $pc)) (br $done)))
            (br $loop)))))
          ;; DUPn, ISZERO, PUSH target, JUMPI
          (if (i32.and (i32.eq (local.get $nb) (i32.const 0x15))
                (i32.lt_u (i32.sub (local.get $third) (i32.const 0x60)) (i32.const 32)))
            (then
              (local.set $len (i32.sub (local.get $third) (i32.const 0x5f)))
              (local.set $nx (i32.add (i32.add (local.get $pc) (local.get $len)) (i32.const 3)))
              (if (i32.and (i32.lt_u (local.get $nx) (local.get $n))
                    (i32.eq (i32.load8_u (i32.add (local.get $c) (local.get $nx))) (i32.const 0x57)))
                (then
                  (call $push_imm (i32.add (i32.add (local.get $c) (local.get $pc)) (i32.const 3)) (local.get $len))
                  (local.set $i3) (local.set $i2) (local.set $i1) (local.set $i0)
                  (call $blk_use (local.get $op))
                  (call $blk_use (local.get $nb))
                  (call $blk_use (local.get $third))
                  (call $blk_use (i32.const 0x57))
                  (call $emit (i32.const 278) (local.get $n1) (call $dest (local.get $i0) (local.get $i1) (local.get $i2) (local.get $i3)))
                  (local.set $pc (i32.add (local.get $nx) (i32.const 1)))
                  (call $blk_close)
            (if (i32.and (i32.ge_u (i32.sub (local.get $pc) (local.get $start)) (i32.const 128))
                  (i32.lt_u (local.get $pc) (local.get $n)))
              (then (call $emit (i32.const 269) (i32.const 0) (local.get $pc)) (br $done)))
            (br $loop)))))
          ;; DUPn, ADD, MLOAD
          (if (i32.and (i32.eq (local.get $nb) (i32.const 0x01)) (i32.eq (local.get $third) (i32.const 0x51))) (then
            (call $blk_use (local.get $op))
            (call $blk_use (local.get $nb))
            (call $blk_use (local.get $third))
            (call $emit (i32.const 274) (local.get $n1) (i32.const 0))
            (local.set $pc (i32.add (local.get $pc) (i32.const 3)))
            (br $loop)))
          ;; DUP1, SWAP2, ADD or MUL
          (if (i32.and (i32.eq (local.get $op) (i32.const 0x80))
                (i32.and (i32.eq (local.get $nb) (i32.const 0x91))
                  (i32.lt_u (i32.sub (local.get $third) (i32.const 1)) (i32.const 2))))
            (then
              (call $blk_use (local.get $op))
              (call $blk_use (local.get $nb))
              (call $blk_use (local.get $third))
              (call $emit (select (i32.const 279) (i32.const 306) (i32.eq (local.get $third) (i32.const 1)))
                (i32.const 0) (i32.const 0))
              (local.set $pc (i32.add (local.get $pc) (i32.const 3)))
              (br $loop)))
          ;; DUPn, OP
          (local.set $h (call $dup_handler (local.get $nb)))
          (if (local.get $h) (then
            (call $blk_use (local.get $op))
            (call $blk_use (local.get $nb))
            (call $emit (local.get $h) (local.get $n1) (i32.const 0))
            (local.set $pc (i32.add (local.get $pc) (i32.const 2)))
            (br $loop)))))
        ;; ---- SWAP1 and what follows it ----
        (if (i32.eq (local.get $op) (i32.const 0x90)) (then
          (local.set $h (call $swap1_handler (local.get $nb)))
          (if (i32.eq (local.get $nb) (i32.const 0x50)) (then (local.set $h (i32.const 270))))
          (if (local.get $h) (then
            (call $blk_use (local.get $op))
            (call $blk_use (local.get $nb))
            (call $emit (local.get $h) (i32.const 0) (i32.const 0))
            (local.set $pc (i32.add (local.get $pc) (i32.const 2)))
            (br $loop)))))
        ;; ---- Any other opcode: one item; b holds the code offset for PC ----
        (call $blk_use (local.get $op))
        (call $emit (local.get $op) (i32.const 0) (local.get $pc))
        (local.set $pc (i32.add (local.get $pc) (i32.const 1)))
        (br_if $done (i32.or
          (i32.or (i32.eqz (local.get $op)) (i32.eq (local.get $op) (i32.const 0x56)))
          (i32.or (i32.eq (local.get $op) (i32.const 0xf3))
            (i32.or (i32.eq (local.get $op) (i32.const 0xfd)) (i32.eq (local.get $op) (i32.const 0xff))))))
        (if (i32.eq (local.get $op) (i32.const 0x57)) (then
          (call $blk_close)
          (if (i32.and (i32.ge_u (i32.sub (local.get $pc) (local.get $start)) (i32.const 128))
                (i32.lt_u (local.get $pc) (local.get $n)))
            (then (call $emit (i32.const 269) (i32.const 0) (local.get $pc)) (br $done)))
          (br $loop)))
        ;; These read the gas counter, so each one ends its block.
        (if (i32.or (i32.or (i32.eq (local.get $op) (i32.const 0x55)) (i32.eq (local.get $op) (i32.const 0x5a)))
              (i32.ge_u (local.get $op) (i32.const 0xf0)))
          (then (call $blk_close)))
        (br $loop)))
    ;; Running off the end of the code is STOP.
    (call $emit (i32.const 0) (i32.const 0) (i32.const 0)))
  (call $blk_close)
  (i32.store offset=4 (local.get $s) (i32.shr_u (i32.sub (global.get $b_out) (global.get $items)) (i32.const 3)))
  (if (i32.ne (i32.load8_u (i32.add (local.get $c) (local.get $start))) (i32.const 0x5b))
    (then (i32.store (i32.add (global.get $map) (i32.shl (local.get $start) (i32.const 2))) (local.get $first))))
;;@T   (if (i32.eq (i32.load (i32.const 0x10174)) (i32.const 2)) (then (call $prof (i32.const 7) (i32.const 0))))
  (local.get $first))
