;; ---- EVM memory ----
;; Every frame's memory is a prefix of [MEM_BASE, MEM_END). A child frame's
;; memory starts where its parent's ends, and the parent cannot grow while the
;; child runs, so frames never overlap.

;; Grow this frame's memory to cover byte offset $end (exclusive), charging
;; the expansion. $end > $msize and $end <= 2^33. Returns the gas left, or -1
;; when the gas or the memory region is exhausted.
(func $mem_grow (param $end i64) (param $gas i64) (result i64)
  (local $w i64) (local $old i64) (local $cost i64) (local $size i64)
  (local.set $w (call $words (local.get $end)))
  (local.set $old (i64.shr_u (i64.extend_i32_u (global.get $msize)) (i64.const 5)))
  (local.set $cost (i64.sub (call $mem_cost (local.get $w)) (call $mem_cost (local.get $old))))
  (if (i64.gt_u (local.get $cost) (local.get $gas)) (then (return (i64.const -1))))
  (local.set $size (i64.shl (local.get $w) (i64.const 5)))
  (if (i64.gt_u (i64.add (i64.extend_i32_u (global.get $mem)) (local.get $size))
        (i64.extend_i32_u (global.get $MEM_END)))
    (then (return (i64.const -1))))
  (memory.fill (i32.add (global.get $mem) (global.get $msize)) (i32.const 0)
    (i32.sub (i32.wrap_i64 (local.get $size)) (global.get $msize)))
  (global.set $msize (i32.wrap_i64 (local.get $size)))
  (i64.sub (local.get $gas) (local.get $cost)))

;; Make [o, o + n) addressable for U256 offset o and length n. Returns the gas
;; left or -1. A zero length touches nothing, whatever the offset.
(func $mem_touch
  (param $o0 i64) (param $o1 i64) (param $o2 i64) (param $o3 i64)
  (param $n0 i64) (param $n1 i64) (param $n2 i64) (param $n3 i64)
  (param $gas i64) (result i64)
  (local $end i64)
  (if (i64.eqz (i64.or (i64.or (local.get $n0) (local.get $n1)) (i64.or (local.get $n2) (local.get $n3))))
    (then (return (local.get $gas))))
  (if (i64.ne (i64.const 0) (i64.or
        (i64.or (i64.or (local.get $o1) (local.get $o2)) (i64.or (local.get $o3) (local.get $n1)))
        (i64.or (i64.or (local.get $n2) (local.get $n3))
          (i64.shr_u (i64.or (local.get $o0) (local.get $n0)) (i64.const 32)))))
    (then (return (i64.const -1))))
  (local.set $end (i64.add (local.get $o0) (local.get $n0)))
  (if (i64.le_u (local.get $end) (i64.extend_i32_u (global.get $msize)))
    (then (return (local.get $gas))))
  (call $mem_grow (local.get $end) (local.get $gas)))

;; Make the 32 bytes at U256 offset o addressable. Returns the gas left or -1.
(func $mem_word (param $o0 i64) (param $o1 i64) (param $o2 i64) (param $o3 i64) (param $gas i64)
  (result i64)
  (local $end i64)
  (if (i64.ne (i64.const 0) (i64.or
        (i64.or (local.get $o1) (local.get $o2))
        (i64.or (local.get $o3) (i64.shr_u (local.get $o0) (i64.const 32)))))
    (then (return (i64.const -1))))
  (local.set $end (i64.add (local.get $o0) (i64.const 32)))
  (if (i64.le_u (local.get $end) (i64.extend_i32_u (global.get $msize)))
    (then (return (local.get $gas))))
  (call $mem_grow (local.get $end) (local.get $gas)))

;; Copy $n bytes of the source [$src, $src + $len) starting at U256 offset b
;; to $dst, zero-filling past the end of the source.
(func $copy_padded
  (param $dst i32) (param $src i32) (param $len i32)
  (param $b0 i64) (param $b1 i64) (param $b2 i64) (param $b3 i64) (param $n i32)
  (local $z i32) (local $off i32)
  (if (i32.and
        (i64.eqz (i64.or (i64.or (local.get $b1) (local.get $b2)) (local.get $b3)))
        (i64.lt_u (local.get $b0) (i64.extend_i32_u (local.get $len))))
    (then
      (local.set $off (i32.wrap_i64 (local.get $b0)))
      (local.set $z (i32.sub (local.get $len) (local.get $off)))
      (if (i32.gt_u (local.get $z) (local.get $n)) (then (local.set $z (local.get $n))))
      (memory.copy (local.get $dst) (i32.add (local.get $src) (local.get $off)) (local.get $z))))
  (memory.fill (i32.add (local.get $dst) (local.get $z)) (i32.const 0)
    (i32.sub (local.get $n) (local.get $z))))
