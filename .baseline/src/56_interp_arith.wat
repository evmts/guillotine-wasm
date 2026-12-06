;; ---- Arithmetic, comparison and bitwise handlers (out of line) ----
;; `a` is the top word (t0..t3) and `b` the word under it, at sp - 32.
;; ADD, SUB, MUL, the unsigned comparisons, the bitwise operations, SHL, SHR
;; and the stack operations are inline in $run (59_run.wat).

;; DIV and MOD beyond the inline 64-bit fast path of $run.
(func $op_div (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (call $udivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 0))))

(func $op_mod (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (call $udivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 1))))

(func $op_sdiv (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (call $sdivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 0))))

(func $op_smod (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (call $sdivrem (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.const 1))))

(func $op_addmod (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32) (local $m i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (local.set $m (i32.sub (local.get $sp) (i32.const 64)))
  (return_call $next (local.get $ip) (local.get $m) (local.get $gas)
    (call $addmod (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i64.load (local.get $m)) (i64.load offset=8 (local.get $m)) (i64.load offset=16 (local.get $m)) (i64.load offset=24 (local.get $m)))))

(func $op_mulmod (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32) (local $m i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (local.set $m (i32.sub (local.get $sp) (i32.const 64)))
  (return_call $next (local.get $ip) (local.get $m) (local.get $gas)
    (call $mulmod (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i64.load (local.get $m)) (i64.load offset=8 (local.get $m)) (i64.load offset=16 (local.get $m)) (i64.load offset=24 (local.get $m)))))

;; EXP: a ** b. 10 gas (50 from Spurious Dragon) per byte of the exponent.
(func $op_exp (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32) (local $fee i64)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (local.set $fee (i64.mul
    (i64.sub (i64.const 32) (i64.shr_u (call $clz256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))) (i64.const 3)))
    (select (i64.const 50) (i64.const 10) (i32.ge_u (global.get $fork) (i32.const 3)))))
  (if (i64.gt_u (local.get $fee) (local.get $gas)) (then (call $die) (return)))
  (return_call $next (local.get $ip) (local.get $p) (i64.sub (local.get $gas) (local.get $fee))
    (call $exp256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)))))

;; SIGNEXTEND: a is the byte index, b the value.
(func $op_signextend (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (if (i32.and
        (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)))
        (i64.lt_u (local.get $t0) (i64.const 31)))
    (then (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
      (call $signext256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.wrap_i64 (local.get $t0))))))
  (return_call $drop_next (local.get $ip) (local.get $p) (local.get $gas)))

(func $op_slt (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (i64.extend_i32_u (call $slt256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3) (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)))) (i64.const 0) (i64.const 0) (i64.const 0)))

(func $op_sgt (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (i64.extend_i32_u (call $slt256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3))) (i64.const 0) (i64.const 0) (i64.const 0)))

;; BYTE: a is the index from the most significant byte, b the value.
(func $op_byte (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (if (i32.and
        (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)))
        (i64.lt_u (local.get $t0) (i64.const 32)))
    (then (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
      (call $byte256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p)) (i32.wrap_i64 (local.get $t0)))
      (i64.const 0) (i64.const 0) (i64.const 0))))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (i64.const 0) (i64.const 0) (i64.const 0) (i64.const 0)))

(func $op_sar (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (local $p i32)
  (local.set $p (i32.sub (local.get $sp) (i32.const 32)))
  (return_call $next (local.get $ip) (local.get $p) (local.get $gas)
    (call $sar256 (i64.load (local.get $p)) (i64.load offset=8 (local.get $p)) (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))
      (select (i32.wrap_i64 (local.get $t0)) (i32.const 255)
        (i32.and
          (i64.eqz (i64.or (i64.or (local.get $t1) (local.get $t2)) (local.get $t3)))
          (i64.lt_u (local.get $t0) (i64.const 256)))))))

(func $op_clz (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (return_call $next (local.get $ip) (local.get $sp) (local.get $gas)
    (call $clz256 (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3)) (i64.const 0) (i64.const 0) (i64.const 0)))

;; ---- Stack handlers ----
