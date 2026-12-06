;; ---- Out-of-line handlers ----
;; The interpreter loop ($run, 59_run.wat) runs the hot handlers inline. Every
;; other handler is a function of type $h in the table $T. It receives the
;; machine state as arguments and finishes in one of two ways:
;;   - it continues: it tail-calls $next (or $put / $drop_next), which writes
;;     the state for the following item to the yield record;
;;   - it ends the frame: it sets $rs, $rg and the return buffer and returns.
;; Yield record at 0x20820: ip:i32 (0 = frame ended), sp:i32, gas:i64, t0..t3.

;; Continue with the item after $ip.
(func $next (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (i32.store (i32.const 0x20820) (i32.add (local.get $ip) (i32.const 8)))
  (i32.store (i32.const 0x20824) (local.get $sp))
  (i64.store (i32.const 0x20828) (local.get $gas))
  (i64.store (i32.const 0x20830) (local.get $t0))
  (i64.store (i32.const 0x20838) (local.get $t1))
  (i64.store (i32.const 0x20840) (local.get $t2))
  (i64.store (i32.const 0x20848) (local.get $t3)))

;; Push v over the top word t, then continue.
(func $put (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
  (param $v0 i64) (param $v1 i64) (param $v2 i64) (param $v3 i64)
  (i64.store (local.get $sp) (local.get $t0))
  (i64.store offset=8 (local.get $sp) (local.get $t1))
  (i64.store offset=16 (local.get $sp) (local.get $t2))
  (i64.store offset=24 (local.get $sp) (local.get $t3))
  (return_call $next (local.get $ip) (i32.add (local.get $sp) (i32.const 32)) (local.get $gas)
    (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3)))

;; Push the U256 stored at $p.
(func $put_mem (param $ip i32) (param $sp i32) (param $gas i64)
  (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64) (param $p i32)
  (return_call $put (local.get $ip) (local.get $sp) (local.get $gas)
    (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3)
    (i64.load (local.get $p)) (i64.load offset=8 (local.get $p))
    (i64.load offset=16 (local.get $p)) (i64.load offset=24 (local.get $p))))

;; The word at $sp becomes the top word, then continue. Callers pass the
;; stack pointer already lowered past the words they consumed.
(func $drop_next (param $ip i32) (param $sp i32) (param $gas i64)
  (return_call $next (local.get $ip) (local.get $sp) (local.get $gas)
    (i64.load (local.get $sp)) (i64.load offset=8 (local.get $sp))
    (i64.load offset=16 (local.get $sp)) (i64.load offset=24 (local.get $sp))))

(func $fail (type $h) (call $die))

;;@T (func $prof_dispatch (param $ip i32)
;;@T   (if (i32.and (i32.eq (i32.load (i32.const 0x10174)) (i32.const 2))
;;@T         (i32.or (i32.lt_u (local.get $ip) (global.get $TMP))
;;@T           (i32.gt_u (local.get $ip) (i32.add (global.get $TMP) (i32.const 8)))))
;;@T     (then (call $prof (i32.const 1) (i32.load16_u (local.get $ip))))))
;;@T (func $t0_trace (param $pc i32) (param $op i32) (param $gas i64) (param $cost i32) (param $sp i32)
;;@T   (param $t0 i64) (param $t1 i64) (param $t2 i64) (param $t3 i64)
;;@T   (local $mode i32)
;;@T   (local.set $mode (i32.load (i32.const 0x10174)))
;;@T   (if (i32.eq (local.get $mode) (i32.const 1)) (then
;;@T     (call $trace_step (local.get $pc) (local.get $op) (local.get $gas) (local.get $cost) (global.get $depth)
;;@T       (global.get $sbase)
;;@T       (i32.add (i32.shr_s (i32.sub (local.get $sp) (global.get $sbase)) (i32.const 5)) (i32.const 1))
;;@T       (local.get $t0) (local.get $t1) (local.get $t2) (local.get $t3)
;;@T       (global.get $msize) (global.get $refund))))
;;@T   (if (i32.eq (local.get $mode) (i32.const 3)) (then (call $prof (i32.const 0) (local.get $op))))
;;@T   (if (i32.eq (local.get $mode) (i32.const 2)) (then
;;@T     (if (i32.eqz (i32.and (i32.and (i32.eq (local.get $op) (i32.const 0x5b)) (i32.ne (global.get $sched) (i32.const 0)))
;;@T           (i64.ge_s (local.get $gas) (i64.const 1))))
;;@T       (then (call $prof (i32.const 2) (local.get $op)))
;;@T       (else (if (i32.ge_u (i32.load (i32.add (global.get $map) (i32.shl (local.get $pc) (i32.const 2)))) (i32.const 0xffffff00))
;;@T         (then (call $prof (i32.const 2) (local.get $op)))))))))

;; The $len-byte big-endian immediate at $p (1 <= len <= 32) as a U256.
(func $push_imm (param $p i32) (param $len i32) (result i64 i64 i64 i64)
  (local $v0 i64) (local $v1 i64) (local $v2 i64) (local $v3 i64)
  (call $load_be (local.get $p))
  (local.set $v3) (local.set $v2) (local.set $v1) (local.set $v0)
  (call $shr256 (local.get $v0) (local.get $v1) (local.get $v2) (local.get $v3)
    (i32.sub (i32.const 256) (i32.shl (local.get $len) (i32.const 3)))))

;; ---- Tier 0 jumps ----
;; Map values: an item index below SEEN (0xffffff00), or a visit count counting
;; down from UNSEEN (0xffffffff). $visit answers COLD (0xfffffffe) or BAD (0xffffffff).

;; A taken Tier 0 jump to the U256 d. Returns -1 for a bad target, 1 when the
;; code has a schedule (the map then picks the tier), or 0 after setting $pc
;; to keep running Tier 0. Without a schedule the target is proved locally
;; and the jump adds heat.
(func $t0_take (param $d0 i64) (param $d1 i64) (param $d2 i64) (param $d3 i64) (result i32)
  (local $to i32) (local $pv i32) (local $heat i32)
  (if (i32.or
        (i64.ne (i64.or (i64.or (local.get $d1) (local.get $d2)) (local.get $d3)) (i64.const 0))
        (i64.ge_u (local.get $d0) (i64.extend_i32_u (global.get $codelen))))
    (then (return (i32.const -1))))
  (local.set $to (i32.wrap_i64 (local.get $d0)))
  (if (i32.ne (i32.load8_u (i32.add (global.get $code) (local.get $to))) (i32.const 0x5b))
    (then (return (i32.const -1))))
  (if (global.get $sched) (then (return (i32.const 1))))
  ;; 16-entry cache of targets this frame already proved, stored as target + 1.
  (local.set $pv (i32.add (i32.add (global.get $fp) (i32.const 128))
    (i32.shl (i32.and (local.get $to) (i32.const 15)) (i32.const 2))))
  (if (i32.ne (i32.load (local.get $pv)) (i32.add (local.get $to) (i32.const 1))) (then
    (if (i32.eqz (call $is_boundary (global.get $code) (local.get $to))) (then (return (i32.const -1))))
    (i32.store (local.get $pv) (i32.add (local.get $to) (i32.const 1)))))
  (local.set $heat (i32.add (i32.load offset=40 (global.get $cobj)) (i32.const 1)))
  (i32.store offset=40 (global.get $cobj) (local.get $heat))
  (if (i32.and (i32.ge_u (local.get $heat) (global.get $thresh))
        (i32.le_u (global.get $codelen) (i32.const 49152)))
    (then
      (call $adopt)
      (if (global.get $sched) (then (return (i32.const 1))))))
  (global.set $pc (local.get $to))
  (i32.const 0))
