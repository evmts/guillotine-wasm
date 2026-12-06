;; ---- Local JUMPDEST validation ----
;; A code offset starts an instruction exactly when the scan from offset zero
;; lands on it. That scan is linear in the code size. Instead, step back to a
;; nearby offset that provably starts an instruction and decode forward from
;; there. verify/prove_jumpdest.py proves the two answers always agree.

;; Distance back from $at to the nearest byte that could be a PUSH whose data
;; covers $at: a byte at $at - d with value in [0x5f + d, 0x7f], 1 <= d <= 32.
;; Zero when no such byte exists.
(func $backstep (param $c i32) (param $at i32) (result i32)
  (local $d i32) (local $limit i32) (local $b i32)
  (local.set $limit (select (local.get $at) (i32.const 32) (i32.lt_u (local.get $at) (i32.const 32))))
  (local.set $d (i32.const 1))
  (block $none (loop $scan
    (br_if $none (i32.gt_u (local.get $d) (local.get $limit)))
    (local.set $b (i32.load8_u (i32.sub (i32.add (local.get $c) (local.get $at)) (local.get $d))))
    (if (i32.and (i32.ge_u (local.get $b) (i32.add (i32.const 0x5f) (local.get $d)))
          (i32.le_u (local.get $b) (i32.const 0x7f)))
      (then (return (local.get $d))))
    (local.set $d (i32.add (local.get $d) (i32.const 1)))
    (br $scan)))
  (i32.const 0))

;; Whether offset $t of the code at $c starts an instruction. $t is inside the code.
;; An offset with no covering candidate behind it starts an instruction. Walk
;; back through candidates until one is found (or give up at offset zero after
;; 64 steps), then decode forward to $t.
(func $is_boundary (param $c i32) (param $t i32) (result i32)
  (local $at i32) (local $back i32) (local $steps i32) (local $op i32)
;;@T   (if (i32.eq (i32.load (i32.const 0x10174)) (i32.const 2)) (then (call $prof (i32.const 5) (i32.const 0))))
  (local.set $at (local.get $t))
  (block $anchored (loop $walk
    (br_if $anchored (i32.eqz (local.get $at)))
    (local.set $back (call $backstep (local.get $c) (local.get $at)))
    (br_if $anchored (i32.eqz (local.get $back)))
    (local.set $at (select (i32.sub (local.get $at) (local.get $back)) (i32.const 0)
      (i32.lt_u (local.get $steps) (i32.const 64))))
    (local.set $steps (i32.add (local.get $steps) (i32.const 1)))
    (br $walk)))
  (block $reached (loop $decode
    (br_if $reached (i32.ge_u (local.get $at) (local.get $t)))
    (local.set $op (i32.load8_u (i32.add (local.get $c) (local.get $at))))
    (local.set $at (i32.add (local.get $at)
      (select (i32.sub (local.get $op) (i32.const 0x5e)) (i32.const 1)
        (i32.and (i32.ge_u (local.get $op) (i32.const 0x60)) (i32.le_u (local.get $op) (i32.const 0x7f))))))
    (br $decode)))
  (i32.eq (local.get $at) (local.get $t)))

;; Reference: scan from offset zero. Used by tests and as the proof's specification.
(func $is_boundary_scan (param $c i32) (param $t i32) (result i32)
  (local $at i32) (local $op i32)
  (block $reached (loop $decode
    (br_if $reached (i32.ge_u (local.get $at) (local.get $t)))
    (local.set $op (i32.load8_u (i32.add (local.get $c) (local.get $at))))
    (local.set $at (i32.add (local.get $at)
      (select (i32.sub (local.get $op) (i32.const 0x5e)) (i32.const 1)
        (i32.and (i32.ge_u (local.get $op) (i32.const 0x60)) (i32.le_u (local.get $op) (i32.const 0x7f))))))
    (br $decode)))
  (i32.eq (local.get $at) (local.get $t)))
