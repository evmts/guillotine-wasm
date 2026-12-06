;; ---- The interpreter loop ----
;; One function runs a whole frame. `ip` walks the schedule; the handler id of
;; each item selects a block through one br_table. The hot handlers are inline
;; here with the top stack word in the locals t0..t3. Every other handler is
;; a function in the table $T: it runs out of line and hands the machine state
;; back through the yield record (see $next in 55_interp_core.wat).
;;
;; Tier 0 is the T0NEXT handler: it decodes one opcode, checks it against
;; OPTAB, writes it to the scratch item TMP and dispatches that; the item
;; after TMP is T0NEXT again.
;;
;; Stack discipline: a frame holding n words keeps words 0..n-2 at
;; sbase + 32*i, the top word in t0..t3, and sp = sbase + 32*(n-1).
(func $run (param $ip i32) (param $sp i32) (param $gas i64)
  (local $t0 i64) (local $t1 i64) (local $t2 i64) (local $t3 i64)
  (local $v0 i64) (local $v1 i64) (local $v2 i64) (local $v3 i64) (local $x i64)
  (local $lo v128) (local $hi v128)
  (local $h i32) (local $p i32) (local $q i32) (local $n i32) (local $b i32) (local $i i32)
  (local $pc i32) (local $op i32) (local $o i32) (local $len i32)
  (local $tgt i32) (local $known i32) (local $take i32)
  (loop $dispatch
    (local.set $h (i32.load16_u (local.get $ip)))
;;@T     (call $prof_dispatch (local.get $ip))
    (block $land
    (block $cold
    (block $gas
    (block $msize
    (block $pc
    (block $returndatasize
    (block $codesize
    (block $address
    (block $caller
    (block $callvalue
    (block $calldatasize
    (block $calldataload
    (block $imm_shr
    (block $imm_shl
    (block $imm_eq
    (block $imm_gt
    (block $imm_lt
    (block $imm_xor
    (block $imm_or
    (block $imm_and
    (block $imm_mul
    (block $imm_sub
    (block $imm_add
    (block $push_mstore
    (block $push_mload
    (block $swap1_pop
    (block $mask160
    (block $eq_jumpi
    (block $gt_jumpi
    (block $lt_jumpi
    (block $iszero_jumpi
    (block $jumpi_s
    (block $fall
    (block $jump_s
    (block $jumpi
    (block $jump
    (block $mstore
    (block $mload
    (block $shr
    (block $shl
    (block $not
    (block $xor
    (block $or
    (block $and
    (block $iszero
    (block $eq
    (block $gt
    (block $lt
    (block $mod
    (block $div
    (block $mul
    (block $sub
    (block $add
    (block $swap
    (block $dup
    (block $dup1
    (block $popn
    (block $pop
    (block $push0
    (block $push256
    (block $push64
    (block $push
    (block $stop
    (block $t0next
    (block $begin
      (br_table
        $stop $add $mul $sub $div $cold $mod $cold  ;; 0x000
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x008
        $lt $gt $cold $cold $eq $iszero $and $or  ;; 0x010
        $xor $not $cold $shl $shr $cold $cold $cold  ;; 0x018
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x020
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x028
        $address $cold $cold $caller $callvalue $calldataload $calldatasize $cold  ;; 0x030
        $codesize $cold $cold $cold $cold $returndatasize $cold $cold  ;; 0x038
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x040
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x048
        $pop $mload $mstore $cold $cold $cold $jump $jumpi  ;; 0x050
        $pc $msize $gas $cold $cold $cold $cold $push0  ;; 0x058
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x060
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x068
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x070
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x078
        $dup1 $dup $dup $dup $dup $dup $dup $dup  ;; 0x080
        $dup $dup $dup $dup $dup $dup $dup $dup  ;; 0x088
        $swap $swap $swap $swap $swap $swap $swap $swap  ;; 0x090
        $swap $swap $swap $swap $swap $swap $swap $swap  ;; 0x098
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0a0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0a8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0b0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0b8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0c0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0c8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0d0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0d8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0e0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0e8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0f0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x0f8
        $begin $t0next $push $push64 $push256 $popn $jump_s $jumpi_s  ;; 0x100
        $iszero_jumpi $lt_jumpi $gt_jumpi $eq_jumpi $mask160 $fall $swap1_pop $push_mload  ;; 0x108
        $push_mstore $cold $cold $cold $cold $cold $cold $cold  ;; 0x110
        $imm_add $imm_sub $imm_mul $imm_and $imm_or $imm_xor $imm_lt $imm_gt  ;; 0x118
        $imm_eq $imm_shl $imm_shr $cold $cold $cold $cold $cold  ;; 0x120
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x128
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x130
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x138
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x140
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x148
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x150
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x158
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x160
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x168
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x170
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x178
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x180
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x188
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x190
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x198
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1a0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1a8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1b0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1b8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1c0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1c8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1d0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1d8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1e0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1e8
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1f0
        $cold $cold $cold $cold $cold $cold $cold $cold  ;; 0x1f8
        $cold (local.get $h))
    ) ;; ---- $begin: BEGIN {a: need, b: gas | peak << 20}: one stack check and one gas charge per basic block ----
    (local.set $n (i32.add (i32.shr_s (i32.sub (local.get $sp) (global.get $sbase)) (i32.const 5)) (i32.const 1)))
    (local.set $b (i32.load offset=4 (local.get $ip)))
    (if (i32.or (i32.lt_u (local.get $n) (i32.load16_u offset=2 (local.get $ip)))
          (i32.gt_u (i32.add (local.get $n) (i32.shr_u (local.get $b) (i32.const 20))) (i32.const 1024)))
      (then (call $die) (return)))
    (local.set $gas (i64.sub (local.get $gas) (i64.extend_i32_u (i32.and (local.get $b) (i32.const 0xfffff)))))
    (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $t0next: Tier 0: decode the opcode at $pc, check it against OPTAB, run it through the TMP item ----
    (local.set $pc (global.get $pc))
    (if (i32.ge_u (local.get $pc) (global.get $codelen)) (then
      (global.set $rs (i32.const 1)) (global.set $rg (local.get $gas)) (global.set $ret_len (i32.const 0))
      (return)))
    (local.set $op (i32.load8_u (i32.add (global.get $code) (local.get $pc))))
    (local.set $o (i32.add (global.get $OPTAB) (i32.shl (local.get $op) (i32.const 3))))
;;@T     (call $t0_trace (local.get $pc) (local.get $op) (local.get $gas) (i32.load16_u offset=4 (local.get $o))
;;@T       (local.get $sp) (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3))
    (if (i32.gt_u
          (i32.sub (i32.add (i32.shr_s (i32.sub (local.get $sp) (global.get $sbase)) (i32.const 5)) (i32.const 1))
            (i32.load16_u (local.get $o)))
          (i32.load16_u offset=2 (local.get $o)))
      (then (call $die) (return)))
    (local.set $gas (i64.sub (local.get $gas) (i64.load16_u offset=4 (local.get $o))))
    (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))
    ;; PUSH1..PUSH32 run here. The code is zero-padded, so reading past its end is safe.
    (if (i32.lt_u (i32.sub (local.get $op) (i32.const 0x60)) (i32.const 32)) (then
      (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
      (local.set $len (i32.sub (local.get $op) (i32.const 0x5f)))
      (local.set $q (i32.add (i32.add (global.get $code) (local.get $pc)) (i32.const 1)))
      (global.set $pc (i32.add (i32.add (local.get $pc) (local.get $len)) (i32.const 1)))
      (if (i32.le_u (local.get $len) (i32.const 8))
        (then
          (local.set $t0 (i64.shr_u (call $bswap64 (i64.load align=1 (local.get $q)))
            (i64.extend_i32_u (i32.sub (i32.const 64) (i32.shl (local.get $len) (i32.const 3))))))
          (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0)))
        (else (call $push_imm (local.get $q) (local.get $len)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)))
      (br $dispatch)))
    (if (i32.eq (local.get $op) (i32.const 0x5b)) (then
      (if (global.get $sched) (then
        (local.set $i (i32.load (i32.add (global.get $map) (i32.shl (local.get $pc) (i32.const 2)))))
        (if (i32.lt_u (local.get $i) (i32.const 0xffffff00)) (then
          ;; Fell through into a compiled block. Its header charges the JUMPDEST.
          (local.set $gas (i64.add (local.get $gas) (i64.const 1)))
          (local.set $ip (i32.add (global.get $items) (i32.shl (local.get $i) (i32.const 3))))
          (br $dispatch)))))
      (global.set $pc (i32.add (local.get $pc) (i32.const 1)))
      (br $dispatch)))
    (if (i32.or (i32.eq (local.get $op) (i32.const 0x56)) (i32.eq (local.get $op) (i32.const 0x57))) (then
      (local.set $v0 (local.get $t0)) (local.set $v1 (local.get $t1))
      (local.set $v2 (local.get $t2)) (local.set $v3 (local.get $t3))
      (local.set $take (i32.const 1))
      (if (i32.eq (local.get $op) (i32.const 0x57)) (then
        (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
        (local.set $take (i64.ne (i64.const 0) (i64.or
          (i64.or (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)))
          (i64.or (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))))))
        (local.set $sp (local.get $p))))
      (local.set $sp (i32.sub (local.get $sp) (i32.const 32)))
      (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
      (if (i32.eqz (local.get $take)) (then
        (global.set $pc (i32.add (local.get $pc) (i32.const 1)))
        (br $dispatch)))
      ;; A taken Tier 0 jump: -1 bad target, 0 stay in Tier 0, 1 the schedule decides.
      (local.set $i (call $t0_take (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3)))
      (if (i32.lt_s (local.get $i) (i32.const 0)) (then (call $die) (return)))
      (br_if $dispatch (i32.eqz (local.get $i)))
      (local.set $tgt (i32.wrap_i64 (local.get $v0))) (local.set $known (i32.const 0))
      (br $land)))
    (i32.store16 (global.get $TMP) (local.get $op))
    (i32.store offset=4 (global.get $TMP) (local.get $pc))
    (global.set $pc (i32.add (local.get $pc) (i32.const 1)))
    (local.set $ip (global.get $TMP))
    (br $dispatch)
    ) ;; ---- $stop: STOP ----
    (global.set $rs (i32.const 1)) (global.set $rg (local.get $gas)) (global.set $ret_len (i32.const 0))
    (return)
    ) ;; ---- $push: PUSH of a value below 2^32, held in the item ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load32_u offset=4 (local.get $ip))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $push64: PUSH of a value below 2^64, held in the following item ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load offset=8 (local.get $ip))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 16))) (br $dispatch)
    ) ;; ---- $push256: PUSH of a full word, held in the four following items ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load offset=8 (local.get $ip))) (local.set $t1 (i64.load offset=16 (local.get $ip)))
    (local.set $t2 (i64.load offset=24 (local.get $ip))) (local.set $t3 (i64.load offset=32 (local.get $ip)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 40))) (br $dispatch)
    ) ;; ---- $push0: PUSH0 ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.const 0)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $pop: POP ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $popn: a run of `a` POPs ----
    (local.set $sp (i32.sub (local.get $sp) (i32.shl (i32.load16_u offset=2 (local.get $ip)) (i32.const 5))))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $dup1: DUP1: the top word stays in t0..t3 ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $dup: DUPn, n = opcode - 0x7f: after the spill, word n is at sp - 32*n ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $p (i32.sub (local.get $sp) (i32.shl (i32.sub (local.get $h) (i32.const 0x7f)) (i32.const 5))))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $swap: SWAPn, n = opcode - 0x8f: exchange the top word with the word n below it ----
    (local.set $p (i32.sub (local.get $sp) (i32.shl (i32.sub (local.get $h) (i32.const 0x8f)) (i32.const 5))))
    (local.set $v0 (i64.load (local.get $p))) (local.set $v1 (i64.load offset=8 (local.get $p)))
    (local.set $v2 (i64.load offset=16 (local.get $p))) (local.set $v3 (i64.load offset=24 (local.get $p)))
    (i64.store (local.get $p) (local.get $t0)) (i64.store offset=8 (local.get $p) (local.get $t1))
    (i64.store offset=16 (local.get $p) (local.get $t2)) (i64.store offset=24 (local.get $p) (local.get $t3))
    (local.set $t0 (local.get $v0)) (local.set $t1 (local.get $v1))
    (local.set $t2 (local.get $v2)) (local.set $t3 (local.get $v3))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $add: ADD ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (i64.add128 (local.get $t0) (local.get $t1) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)))
    (local.set $v1) (local.set $v0)
    (local.set $x (i64.extend_i32_u (i32.or (i64.lt_u (local.get $v1) (local.get $t1))
      (i32.and (i64.eq (local.get $v1) (local.get $t1)) (i64.lt_u (local.get $v0) (local.get $t0))))))
    (i64.add128 (local.get $t2) (local.get $t3) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)))
    (local.get $x) (i64.const 0) (i64.add128)
    (local.set $t3) (local.set $t2)
    (local.set $t0 (local.get $v0)) (local.set $t1 (local.get $v1))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $sub: SUB: a - b ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $x (i64.extend_i32_u (i32.or (i64.lt_u (local.get $t1) (i64.load offset=8 (local.get $p)))
      (i32.and (i64.eq (local.get $t1) (i64.load offset=8 (local.get $p))) (i64.lt_u (local.get $t0) (i64.load (local.get $p)))))))
    (i64.sub128 (local.get $t0) (local.get $t1) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)))
    (local.set $t1) (local.set $t0)
    (i64.sub128 (local.get $t2) (local.get $t3) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)))
    (local.get $x) (i64.const 0) (i64.sub128)
    (local.set $t3) (local.set $t2)
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $mul: MUL ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (call $mul256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $div: DIV ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (call $udivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 0)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $mod: MOD ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (call $udivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 1)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $lt: LT: a < b ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i32.or (i64.lt_u (local.get $t3) (i64.load offset=24 (local.get $p)))
      (i32.and (i64.eq (local.get $t3) (i64.load offset=24 (local.get $p)))
        (i32.or (i64.lt_u (local.get $t2) (i64.load offset=16 (local.get $p)))
          (i32.and (i64.eq (local.get $t2) (i64.load offset=16 (local.get $p)))
            (i32.or (i64.lt_u (local.get $t1) (i64.load offset=8 (local.get $p)))
              (i32.and (i64.eq (local.get $t1) (i64.load offset=8 (local.get $p)))
                (i64.lt_u (local.get $t0) (i64.load (local.get $p))))))))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $gt: GT: a > b ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i32.or (i64.gt_u (local.get $t3) (i64.load offset=24 (local.get $p)))
      (i32.and (i64.eq (local.get $t3) (i64.load offset=24 (local.get $p)))
        (i32.or (i64.gt_u (local.get $t2) (i64.load offset=16 (local.get $p)))
          (i32.and (i64.eq (local.get $t2) (i64.load offset=16 (local.get $p)))
            (i32.or (i64.gt_u (local.get $t1) (i64.load offset=8 (local.get $p)))
              (i32.and (i64.eq (local.get $t1) (i64.load offset=8 (local.get $p)))
                (i64.gt_u (local.get $t0) (i64.load (local.get $p))))))))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $eq: EQ ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i64.eqz (i64.or
      (i64.or (i64.xor (local.get $t0) (i64.load (local.get $p))) (i64.xor (local.get $t1) (i64.load offset=8 (local.get $p))))
      (i64.or (i64.xor (local.get $t2) (i64.load offset=16 (local.get $p))) (i64.xor (local.get $t3) (i64.load offset=24 (local.get $p)))))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $iszero: ISZERO ----
    (local.set $take (i64.eqz (i64.or (i64.or (local.get $t0) (local.get $t1)) (i64.or (local.get $t2) (local.get $t3)))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $and: AND ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.and (local.get $t0) (i64.load (local.get $p)))) (local.set $t1 (i64.and (local.get $t1) (i64.load offset=8 (local.get $p)))) (local.set $t2 (i64.and (local.get $t2) (i64.load offset=16 (local.get $p)))) (local.set $t3 (i64.and (local.get $t3) (i64.load offset=24 (local.get $p))))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $or: OR ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.or (local.get $t0) (i64.load (local.get $p)))) (local.set $t1 (i64.or (local.get $t1) (i64.load offset=8 (local.get $p)))) (local.set $t2 (i64.or (local.get $t2) (i64.load offset=16 (local.get $p)))) (local.set $t3 (i64.or (local.get $t3) (i64.load offset=24 (local.get $p))))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $xor: XOR ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.xor (local.get $t0) (i64.load (local.get $p)))) (local.set $t1 (i64.xor (local.get $t1) (i64.load offset=8 (local.get $p)))) (local.set $t2 (i64.xor (local.get $t2) (i64.load offset=16 (local.get $p)))) (local.set $t3 (i64.xor (local.get $t3) (i64.load offset=24 (local.get $p))))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $not: NOT ----
    (local.set $t0 (i64.xor (local.get $t0) (i64.const -1))) (local.set $t1 (i64.xor (local.get $t1) (i64.const -1))) (local.set $t2 (i64.xor (local.get $t2) (i64.const -1))) (local.set $t3 (i64.xor (local.get $t3) (i64.const -1)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $shl: SHL: a is the shift, b the value ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (if (i32.and (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3))) (i64.lt_u (local.get $t0) (i64.const 256)))
      (then (call $shl256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.wrap_i64 (local.get $t0))) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0))
      (else (local.set $t0 (i64.const 0)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $shr: SHR ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (if (i32.and (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3))) (i64.lt_u (local.get $t0) (i64.const 256)))
      (then (call $shr256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.wrap_i64 (local.get $t0))) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0))
      (else (local.set $t0 (i64.const 0)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $mload: MLOAD ----
    (if (i32.eqz (i32.and (i64.eqz (i64.or (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.shr_u (local.get $t0) (i64.const 32))))
          (i64.le_u (i64.add (local.get $t0) (i64.const 32)) (i64.extend_i32_u (global.get $msize))))) (then
      (local.set $gas (call $mem_word (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (local.get $gas)))
      (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))))
    (local.set $q (i32.add (global.get $mem) (i32.wrap_i64 (local.get $t0))))
    (local.set $lo (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load offset=16 align=1 (local.get $q)) (v128.load offset=16 align=1 (local.get $q))))
    (local.set $hi (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load align=1 (local.get $q)) (v128.load align=1 (local.get $q))))
    (local.set $t0 (i64x2.extract_lane 0 (local.get $lo))) (local.set $t1 (i64x2.extract_lane 1 (local.get $lo)))
    (local.set $t2 (i64x2.extract_lane 0 (local.get $hi))) (local.set $t3 (i64x2.extract_lane 1 (local.get $hi)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $mstore: MSTORE: offset, value ----
    (if (i32.eqz (i32.and (i64.eqz (i64.or (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.shr_u (local.get $t0) (i64.const 32))))
          (i64.le_u (i64.add (local.get $t0) (i64.const 32)) (i64.extend_i32_u (global.get $msize))))) (then
      (local.set $gas (call $mem_word (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (local.get $gas)))
      (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))))
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $q (i32.add (global.get $mem) (i32.wrap_i64 (local.get $t0))))
    (local.set $lo (v128.load (local.get $p)))
    (local.set $hi (v128.load offset=16 (local.get $p)))
    (v128.store offset=16 align=1 (local.get $q) (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (local.get $lo) (local.get $lo)))
    (v128.store align=1 (local.get $q) (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (local.get $hi) (local.get $hi)))
    (local.set $sp (i32.sub (local.get $sp) (i32.const 64)))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $jump: JUMP with a dynamic target ----
    (if (i32.or (i64.ne (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.const 0)) (i64.ge_u (local.get $t0) (i64.extend_i32_u (global.get $codelen)))) (then (call $die) (return)))
    (if (i32.ne (i32.load8_u (i32.add (global.get $code) (i32.wrap_i64 (local.get $t0)))) (i32.const 0x5b)) (then (call $die) (return)))
    (local.set $tgt (i32.wrap_i64 (local.get $t0))) (local.set $known (i32.const 0))
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $sp (local.get $p))
    (br $land)
    ) ;; ---- $jumpi: JUMPI with a dynamic target ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i64.ne (i64.const 0) (i64.or
      (i64.or (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)))
      (i64.or (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))))))
    (local.set $sp (i32.sub (local.get $sp) (i32.const 64)))
    (if (i32.eqz (local.get $take)) (then
      (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
      (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (if (i32.or (i64.ne (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.const 0)) (i64.ge_u (local.get $t0) (i64.extend_i32_u (global.get $codelen)))) (then (call $die) (return)))
    (if (i32.ne (i32.load8_u (i32.add (global.get $code) (i32.wrap_i64 (local.get $t0)))) (i32.const 0x5b)) (then (call $die) (return)))
    (local.set $tgt (i32.wrap_i64 (local.get $t0))) (local.set $known (i32.const 0))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (br $land)
    ) ;; ---- $jump_s: PUSH target, JUMP: the target was resolved at compile time ----
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $fall: region link: continue at the code offset in b, reached by falling through ----
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 1)) (br $land)
    ) ;; ---- $jumpi_s: PUSH target, JUMPI: the condition is the top word ----
    (local.set $take (i32.eqz (i64.eqz (i64.or (i64.or (local.get $t0) (local.get $t1)) (i64.or (local.get $t2) (local.get $t3))))))
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $sp (local.get $p))
    (if (i32.eqz (local.get $take)) (then (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $iszero_jumpi: ISZERO, PUSH target, JUMPI ----
    (local.set $take (i64.eqz (i64.or (i64.or (local.get $t0) (local.get $t1)) (i64.or (local.get $t2) (local.get $t3)))))
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $sp (local.get $p))
    (if (i32.eqz (local.get $take)) (then (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $lt_jumpi: LT, PUSH target, JUMPI ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i32.or (i64.lt_u (local.get $t3) (i64.load offset=24 (local.get $p)))
      (i32.and (i64.eq (local.get $t3) (i64.load offset=24 (local.get $p)))
        (i32.or (i64.lt_u (local.get $t2) (i64.load offset=16 (local.get $p)))
          (i32.and (i64.eq (local.get $t2) (i64.load offset=16 (local.get $p)))
            (i32.or (i64.lt_u (local.get $t1) (i64.load offset=8 (local.get $p)))
              (i32.and (i64.eq (local.get $t1) (i64.load offset=8 (local.get $p)))
                (i64.lt_u (local.get $t0) (i64.load (local.get $p))))))))))
    (local.set $sp (i32.sub (local.get $sp) (i32.const 64)))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (if (i32.eqz (local.get $take)) (then (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $gt_jumpi: GT, PUSH target, JUMPI ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i32.or (i64.gt_u (local.get $t3) (i64.load offset=24 (local.get $p)))
      (i32.and (i64.eq (local.get $t3) (i64.load offset=24 (local.get $p)))
        (i32.or (i64.gt_u (local.get $t2) (i64.load offset=16 (local.get $p)))
          (i32.and (i64.eq (local.get $t2) (i64.load offset=16 (local.get $p)))
            (i32.or (i64.gt_u (local.get $t1) (i64.load offset=8 (local.get $p)))
              (i32.and (i64.eq (local.get $t1) (i64.load offset=8 (local.get $p)))
                (i64.gt_u (local.get $t0) (i64.load (local.get $p))))))))))
    (local.set $sp (i32.sub (local.get $sp) (i32.const 64)))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (if (i32.eqz (local.get $take)) (then (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $eq_jumpi: EQ, PUSH target, JUMPI ----
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $take (i64.eqz (i64.or
      (i64.or (i64.xor (local.get $t0) (i64.load (local.get $p))) (i64.xor (local.get $t1) (i64.load offset=8 (local.get $p))))
      (i64.or (i64.xor (local.get $t2) (i64.load offset=16 (local.get $p))) (i64.xor (local.get $t3) (i64.load offset=24 (local.get $p)))))))
    (local.set $sp (i32.sub (local.get $sp) (i32.const 64)))
    (local.set $t0 (i64.load (local.get $sp))) (local.set $t1 (i64.load offset=8 (local.get $sp))) (local.set $t2 (i64.load offset=16 (local.get $sp))) (local.set $t3 (i64.load offset=24 (local.get $sp)))
    (if (i32.eqz (local.get $take)) (then (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)))
    (local.set $tgt (i32.load offset=4 (local.get $ip))) (local.set $known (i32.const 0)) (br $land)
    ) ;; ---- $mask160: PUSH20 0xff..ff, AND ----
    (local.set $t2 (i64.and (local.get $t2) (i64.const 0xffffffff))) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $swap1_pop: SWAP1, POP: drop the word under the top ----
    (local.set $sp (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $push_mload: PUSH offset, MLOAD ----
    (if (i32.or (i32.lt_u (global.get $msize) (i32.const 32)) (i32.eqz (i32.le_u (i32.load offset=4 (local.get $ip)) (i32.sub (global.get $msize) (i32.const 32))))) (then
      (local.set $gas (call $mem_word (i64.load32_u offset=4 (local.get $ip)) (i64.const 0) (i64.const 0) (i64.const 0) (local.get $gas)))
      (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))))
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $q (i32.add (global.get $mem) (i32.load offset=4 (local.get $ip))))
    (local.set $lo (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load offset=16 align=1 (local.get $q)) (v128.load offset=16 align=1 (local.get $q))))
    (local.set $hi (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load align=1 (local.get $q)) (v128.load align=1 (local.get $q))))
    (local.set $t0 (i64x2.extract_lane 0 (local.get $lo))) (local.set $t1 (i64x2.extract_lane 1 (local.get $lo)))
    (local.set $t2 (i64x2.extract_lane 0 (local.get $hi))) (local.set $t3 (i64x2.extract_lane 1 (local.get $hi)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $push_mstore: PUSH offset, MSTORE: the top word is the value ----
    (if (i32.or (i32.lt_u (global.get $msize) (i32.const 32)) (i32.eqz (i32.le_u (i32.load offset=4 (local.get $ip)) (i32.sub (global.get $msize) (i32.const 32))))) (then
      (local.set $gas (call $mem_word (i64.load32_u offset=4 (local.get $ip)) (i64.const 0) (i64.const 0) (i64.const 0) (local.get $gas)))
      (if (i64.lt_s (local.get $gas) (i64.const 0)) (then (call $die) (return)))))
    (local.set $q (i32.add (global.get $mem) (i32.load offset=4 (local.get $ip))))
    (local.set $lo (i64x2.replace_lane 1 (i64x2.splat (local.get $t0)) (local.get $t1)))
    (local.set $hi (i64x2.replace_lane 1 (i64x2.splat (local.get $t2)) (local.get $t3)))
    (v128.store offset=16 align=1 (local.get $q) (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (local.get $lo) (local.get $lo)))
    (v128.store align=1 (local.get $q) (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (local.get $hi) (local.get $hi)))
    (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $p))) (local.set $t1 (i64.load offset=8 (local.get $p))) (local.set $t2 (i64.load offset=16 (local.get $p))) (local.set $t3 (i64.load offset=24 (local.get $p)))
    (local.set $sp (local.get $p))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_add: PUSH x, ADD (x < 2^32) ----
    (i64.add128 (local.get $t0) (local.get $t1) (i64.load32_u offset=4 (local.get $ip)) (i64.const 0))
    (local.set $v1) (local.set $v0)
    (local.set $x (i64.extend_i32_u (i32.and (i64.eqz (local.get $v1)) (i64.ne (local.get $t1) (i64.const 0)))))
    (i64.add128 (local.get $t2) (local.get $t3) (local.get $x) (i64.const 0))
    (local.set $t3) (local.set $t2)
    (local.set $t0 (local.get $v0)) (local.set $t1 (local.get $v1))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_sub: PUSH x, SUB: x - top ----
    (call $sub256 (i64.load32_u offset=4 (local.get $ip)) (i64.const 0) (i64.const 0) (i64.const 0) (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_mul: PUSH x, MUL ----
    (call $mul256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load32_u offset=4 (local.get $ip)) (i64.const 0) (i64.const 0) (i64.const 0)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_and: PUSH x, AND ----
    (local.set $t0 (i64.and (local.get $t0) (i64.load32_u offset=4 (local.get $ip)))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_or: PUSH x, OR ----
    (local.set $t0 (i64.or (local.get $t0) (i64.load32_u offset=4 (local.get $ip))))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_xor: PUSH x, XOR ----
    (local.set $t0 (i64.xor (local.get $t0) (i64.load32_u offset=4 (local.get $ip))))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_lt: PUSH x, LT: x < top ----
    (local.set $take (i32.or (i64.ne (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.const 0)) (i64.lt_u (i64.load32_u offset=4 (local.get $ip)) (local.get $t0))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_gt: PUSH x, GT: x > top ----
    (local.set $take (i32.and (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3))) (i64.gt_u (i64.load32_u offset=4 (local.get $ip)) (local.get $t0))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_eq: PUSH x, EQ ----
    (local.set $take (i32.and (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3))) (i64.eq (i64.load32_u offset=4 (local.get $ip)) (local.get $t0))))
    (local.set $t0 (i64.extend_i32_u (local.get $take))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_shl: PUSH s, SHL: top << s ----
    (if (i32.lt_u (i32.load offset=4 (local.get $ip)) (i32.const 256))
      (then (call $shl256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i32.load offset=4 (local.get $ip))) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0))
      (else (local.set $t0 (i64.const 0)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $imm_shr: PUSH s, SHR: top >> s ----
    (if (i32.lt_u (i32.load offset=4 (local.get $ip)) (i32.const 256))
      (then (call $shr256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i32.load offset=4 (local.get $ip))) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0))
      (else (local.set $t0 (i64.const 0)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $calldataload: CALLDATALOAD ----
    (if (i32.and (i64.eqz (i64.or (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)) (i64.shr_u (local.get $t0) (i64.const 32))))
          (i64.le_u (i64.add (local.get $t0) (i64.const 32)) (i64.extend_i32_u (global.get $inlen))))
      (then
        (local.set $q (i32.add (global.get $input) (i32.wrap_i64 (local.get $t0))))
    (local.set $lo (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load offset=16 align=1 (local.get $q)) (v128.load offset=16 align=1 (local.get $q))))
    (local.set $hi (i8x16.shuffle 15 14 13 12 11 10 9 8 7 6 5 4 3 2 1 0 (v128.load align=1 (local.get $q)) (v128.load align=1 (local.get $q))))
    (local.set $t0 (i64x2.extract_lane 0 (local.get $lo))) (local.set $t1 (i64x2.extract_lane 1 (local.get $lo)))
    (local.set $t2 (i64x2.extract_lane 0 (local.get $hi))) (local.set $t3 (i64x2.extract_lane 1 (local.get $hi))))
      (else
        (call $copy_padded (i32.const 0x23300) (global.get $input) (global.get $inlen) (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i32.const 32))
        (call $load_be (i32.const 0x23300)) (local.set $t3) (local.set $t2) (local.set $t1) (local.set $t0)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $calldatasize: CALLDATASIZE ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.extend_i32_u (global.get $inlen))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $callvalue: CALLVALUE ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $q (i32.add (global.get $fp) (i32.const 32)))
    (local.set $t0 (i64.load (local.get $q))) (local.set $t1 (i64.load offset=8 (local.get $q))) (local.set $t2 (i64.load offset=16 (local.get $q))) (local.set $t3 (i64.load offset=24 (local.get $q)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $caller: CALLER ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $q (global.get $fp))
    (local.set $t0 (i64.load (local.get $q))) (local.set $t1 (i64.load offset=8 (local.get $q))) (local.set $t2 (i64.load offset=16 (local.get $q))) (local.set $t3 (i64.load offset=24 (local.get $q)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $address: ADDRESS ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $q (global.get $self))
    (local.set $t0 (i64.load (local.get $q))) (local.set $t1 (i64.load offset=8 (local.get $q))) (local.set $t2 (i64.load offset=16 (local.get $q))) (local.set $t3 (i64.load offset=24 (local.get $q)))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $codesize: CODESIZE ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.extend_i32_u (global.get $codelen))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $returndatasize: RETURNDATASIZE ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.extend_i32_u (global.get $ret_len))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $pc: PC ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.load32_u offset=4 (local.get $ip))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $msize: MSIZE ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (i64.extend_i32_u (global.get $msize))) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $gas: GAS ----
    (i64.store (local.get $sp) (local.get $t0)) (i64.store offset=8 (local.get $sp) (local.get $t1))
    (i64.store offset=16 (local.get $sp) (local.get $t2)) (i64.store offset=24 (local.get $sp) (local.get $t3))
    (local.set $sp (i32.add (local.get $sp) (i32.const 32)))
    (local.set $t0 (local.get $gas)) (local.set $t1 (i64.const 0)) (local.set $t2 (i64.const 0)) (local.set $t3 (i64.const 0))
    (local.set $ip (i32.add (local.get $ip) (i32.const 8))) (br $dispatch)
    ) ;; ---- $cold: run the handler function out of line ----
    (i32.store (i32.const 0x20820) (i32.const 0))
    (call_indirect $T (type $h) (local.get $ip) (local.get $sp) (local.get $gas)
      (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (local.get $h))
    ;; A handler that continues leaves the next item's address in the yield
    ;; record. One that ended the frame leaves zero.
    (local.set $ip (i32.load (i32.const 0x20820)))
    (if (i32.eqz (local.get $ip)) (then (return)))
    (local.set $sp (i32.load (i32.const 0x20824)))
    (local.set $gas (i64.load (i32.const 0x20828)))
    (local.set $t0 (i64.load (i32.const 0x20830))) (local.set $t1 (i64.load (i32.const 0x20838)))
    (local.set $t2 (i64.load (i32.const 0x20840))) (local.set $t3 (i64.load (i32.const 0x20848)))
    (br $dispatch)
    ) ;; ---- $land: continue at code offset $tgt ----
    ;; The map holds the item index of a compiled entry, or a visit countdown.
    ;; $visit compiles the entry once it is hot; until then Tier 0 runs it.
    (local.set $i (i32.load (i32.add (global.get $map) (i32.shl (local.get $tgt) (i32.const 2)))))
    (if (i32.ge_u (local.get $i) (i32.const 0xffffff00)) (then
      (if (i32.ge_u (local.get $tgt) (global.get $codelen)) (then (call $die) (return)))
      (local.set $i (call $visit (local.get $tgt) (local.get $known)))
      (if (i32.eq (local.get $i) (i32.const 0xffffffff)) (then (call $die) (return)))
      (if (i32.eq (local.get $i) (i32.const 0xfffffffe)) (then
        (global.set $pc (local.get $tgt))
        (local.set $ip (i32.add (global.get $TMP) (i32.const 8)))
        (br $dispatch)))))
    (local.set $ip (i32.add (global.get $items) (i32.shl (local.get $i) (i32.const 3))))
    (br $dispatch)))
