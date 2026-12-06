;; ---- Keccak-256 ----
;; State: 25 lanes at 0x23000.

;; Round constants, 24 little-endian lanes.
(data (i32.const 0x20900)
  "\01\00\00\00\00\00\00\00" ;; 0x0000000000000001
  "\82\80\00\00\00\00\00\00" ;; 0x0000000000008082
  "\8a\80\00\00\00\00\00\80" ;; 0x800000000000808a
  "\00\80\00\80\00\00\00\80" ;; 0x8000000080008000
  "\8b\80\00\00\00\00\00\00" ;; 0x000000000000808b
  "\01\00\00\80\00\00\00\00" ;; 0x0000000080000001
  "\81\80\00\80\00\00\00\80" ;; 0x8000000080008081
  "\09\80\00\00\00\00\00\80" ;; 0x8000000000008009
  "\8a\00\00\00\00\00\00\00" ;; 0x000000000000008a
  "\88\00\00\00\00\00\00\00" ;; 0x0000000000000088
  "\09\80\00\80\00\00\00\00" ;; 0x0000000080008009
  "\0a\00\00\80\00\00\00\00" ;; 0x000000008000000a
  "\8b\80\00\80\00\00\00\00" ;; 0x000000008000808b
  "\8b\00\00\00\00\00\00\80" ;; 0x800000000000008b
  "\89\80\00\00\00\00\00\80" ;; 0x8000000000008089
  "\03\80\00\00\00\00\00\80" ;; 0x8000000000008003
  "\02\80\00\00\00\00\00\80" ;; 0x8000000000008002
  "\80\00\00\00\00\00\00\80" ;; 0x8000000000000080
  "\0a\80\00\00\00\00\00\00" ;; 0x000000000000800a
  "\0a\00\00\80\00\00\00\80" ;; 0x800000008000000a
  "\81\80\00\80\00\00\00\80" ;; 0x8000000080008081
  "\80\80\00\00\00\00\00\80" ;; 0x8000000000008080
  "\01\00\00\80\00\00\00\00" ;; 0x0000000080000001
  "\08\80\00\80\00\00\00\80" ;; 0x8000000080008008
)

;; Keccak-f[1600] on the 25 lanes at $s.
(func $keccak_f (param $s i32)
  (local $r i32)
  (local $a0 i64) (local $a1 i64) (local $a2 i64) (local $a3 i64) (local $a4 i64) (local $a5 i64) (local $a6 i64) (local $a7 i64) (local $a8 i64) (local $a9 i64) (local $a10 i64) (local $a11 i64) (local $a12 i64) (local $a13 i64) (local $a14 i64) (local $a15 i64) (local $a16 i64) (local $a17 i64) (local $a18 i64) (local $a19 i64) (local $a20 i64) (local $a21 i64) (local $a22 i64) (local $a23 i64) (local $a24 i64)
  (local $b0 i64) (local $b1 i64) (local $b2 i64) (local $b3 i64) (local $b4 i64) (local $b5 i64) (local $b6 i64) (local $b7 i64) (local $b8 i64) (local $b9 i64) (local $b10 i64) (local $b11 i64) (local $b12 i64) (local $b13 i64) (local $b14 i64) (local $b15 i64) (local $b16 i64) (local $b17 i64) (local $b18 i64) (local $b19 i64) (local $b20 i64) (local $b21 i64) (local $b22 i64) (local $b23 i64) (local $b24 i64)
  (local $c0 i64) (local $c1 i64) (local $c2 i64) (local $c3 i64) (local $c4 i64) (local $d0 i64) (local $d1 i64) (local $d2 i64) (local $d3 i64) (local $d4 i64)
  (local.set $a0 (i64.load offset=0 (local.get $s)))
  (local.set $a1 (i64.load offset=8 (local.get $s)))
  (local.set $a2 (i64.load offset=16 (local.get $s)))
  (local.set $a3 (i64.load offset=24 (local.get $s)))
  (local.set $a4 (i64.load offset=32 (local.get $s)))
  (local.set $a5 (i64.load offset=40 (local.get $s)))
  (local.set $a6 (i64.load offset=48 (local.get $s)))
  (local.set $a7 (i64.load offset=56 (local.get $s)))
  (local.set $a8 (i64.load offset=64 (local.get $s)))
  (local.set $a9 (i64.load offset=72 (local.get $s)))
  (local.set $a10 (i64.load offset=80 (local.get $s)))
  (local.set $a11 (i64.load offset=88 (local.get $s)))
  (local.set $a12 (i64.load offset=96 (local.get $s)))
  (local.set $a13 (i64.load offset=104 (local.get $s)))
  (local.set $a14 (i64.load offset=112 (local.get $s)))
  (local.set $a15 (i64.load offset=120 (local.get $s)))
  (local.set $a16 (i64.load offset=128 (local.get $s)))
  (local.set $a17 (i64.load offset=136 (local.get $s)))
  (local.set $a18 (i64.load offset=144 (local.get $s)))
  (local.set $a19 (i64.load offset=152 (local.get $s)))
  (local.set $a20 (i64.load offset=160 (local.get $s)))
  (local.set $a21 (i64.load offset=168 (local.get $s)))
  (local.set $a22 (i64.load offset=176 (local.get $s)))
  (local.set $a23 (i64.load offset=184 (local.get $s)))
  (local.set $a24 (i64.load offset=192 (local.get $s)))
  (loop $round
    ;; theta
    (local.set $c0 (i64.xor (i64.xor (i64.xor (local.get $a0) (local.get $a5)) (i64.xor (local.get $a10) (local.get $a15))) (local.get $a20)))
    (local.set $c1 (i64.xor (i64.xor (i64.xor (local.get $a1) (local.get $a6)) (i64.xor (local.get $a11) (local.get $a16))) (local.get $a21)))
    (local.set $c2 (i64.xor (i64.xor (i64.xor (local.get $a2) (local.get $a7)) (i64.xor (local.get $a12) (local.get $a17))) (local.get $a22)))
    (local.set $c3 (i64.xor (i64.xor (i64.xor (local.get $a3) (local.get $a8)) (i64.xor (local.get $a13) (local.get $a18))) (local.get $a23)))
    (local.set $c4 (i64.xor (i64.xor (i64.xor (local.get $a4) (local.get $a9)) (i64.xor (local.get $a14) (local.get $a19))) (local.get $a24)))
    (local.set $d0 (i64.xor (local.get $c4) (i64.rotl (local.get $c1) (i64.const 1))))
    (local.set $d1 (i64.xor (local.get $c0) (i64.rotl (local.get $c2) (i64.const 1))))
    (local.set $d2 (i64.xor (local.get $c1) (i64.rotl (local.get $c3) (i64.const 1))))
    (local.set $d3 (i64.xor (local.get $c2) (i64.rotl (local.get $c4) (i64.const 1))))
    (local.set $d4 (i64.xor (local.get $c3) (i64.rotl (local.get $c0) (i64.const 1))))
    ;; rho and pi: b[y + 5*((2x+3y) mod 5)] = rotl(a[x + 5y] ^ d[x], r[x][y])
    (local.set $b0 (i64.xor (local.get $a0) (local.get $d0)))
    (local.set $b10 (i64.rotl (i64.xor (local.get $a1) (local.get $d1)) (i64.const 1)))
    (local.set $b20 (i64.rotl (i64.xor (local.get $a2) (local.get $d2)) (i64.const 62)))
    (local.set $b5 (i64.rotl (i64.xor (local.get $a3) (local.get $d3)) (i64.const 28)))
    (local.set $b15 (i64.rotl (i64.xor (local.get $a4) (local.get $d4)) (i64.const 27)))
    (local.set $b16 (i64.rotl (i64.xor (local.get $a5) (local.get $d0)) (i64.const 36)))
    (local.set $b1 (i64.rotl (i64.xor (local.get $a6) (local.get $d1)) (i64.const 44)))
    (local.set $b11 (i64.rotl (i64.xor (local.get $a7) (local.get $d2)) (i64.const 6)))
    (local.set $b21 (i64.rotl (i64.xor (local.get $a8) (local.get $d3)) (i64.const 55)))
    (local.set $b6 (i64.rotl (i64.xor (local.get $a9) (local.get $d4)) (i64.const 20)))
    (local.set $b7 (i64.rotl (i64.xor (local.get $a10) (local.get $d0)) (i64.const 3)))
    (local.set $b17 (i64.rotl (i64.xor (local.get $a11) (local.get $d1)) (i64.const 10)))
    (local.set $b2 (i64.rotl (i64.xor (local.get $a12) (local.get $d2)) (i64.const 43)))
    (local.set $b12 (i64.rotl (i64.xor (local.get $a13) (local.get $d3)) (i64.const 25)))
    (local.set $b22 (i64.rotl (i64.xor (local.get $a14) (local.get $d4)) (i64.const 39)))
    (local.set $b23 (i64.rotl (i64.xor (local.get $a15) (local.get $d0)) (i64.const 41)))
    (local.set $b8 (i64.rotl (i64.xor (local.get $a16) (local.get $d1)) (i64.const 45)))
    (local.set $b18 (i64.rotl (i64.xor (local.get $a17) (local.get $d2)) (i64.const 15)))
    (local.set $b3 (i64.rotl (i64.xor (local.get $a18) (local.get $d3)) (i64.const 21)))
    (local.set $b13 (i64.rotl (i64.xor (local.get $a19) (local.get $d4)) (i64.const 8)))
    (local.set $b14 (i64.rotl (i64.xor (local.get $a20) (local.get $d0)) (i64.const 18)))
    (local.set $b24 (i64.rotl (i64.xor (local.get $a21) (local.get $d1)) (i64.const 2)))
    (local.set $b9 (i64.rotl (i64.xor (local.get $a22) (local.get $d2)) (i64.const 61)))
    (local.set $b19 (i64.rotl (i64.xor (local.get $a23) (local.get $d3)) (i64.const 56)))
    (local.set $b4 (i64.rotl (i64.xor (local.get $a24) (local.get $d4)) (i64.const 14)))
    ;; chi
    (local.set $a0 (i64.xor (local.get $b0) (i64.and (i64.xor (local.get $b1) (i64.const -1)) (local.get $b2))))
    (local.set $a1 (i64.xor (local.get $b1) (i64.and (i64.xor (local.get $b2) (i64.const -1)) (local.get $b3))))
    (local.set $a2 (i64.xor (local.get $b2) (i64.and (i64.xor (local.get $b3) (i64.const -1)) (local.get $b4))))
    (local.set $a3 (i64.xor (local.get $b3) (i64.and (i64.xor (local.get $b4) (i64.const -1)) (local.get $b0))))
    (local.set $a4 (i64.xor (local.get $b4) (i64.and (i64.xor (local.get $b0) (i64.const -1)) (local.get $b1))))
    (local.set $a5 (i64.xor (local.get $b5) (i64.and (i64.xor (local.get $b6) (i64.const -1)) (local.get $b7))))
    (local.set $a6 (i64.xor (local.get $b6) (i64.and (i64.xor (local.get $b7) (i64.const -1)) (local.get $b8))))
    (local.set $a7 (i64.xor (local.get $b7) (i64.and (i64.xor (local.get $b8) (i64.const -1)) (local.get $b9))))
    (local.set $a8 (i64.xor (local.get $b8) (i64.and (i64.xor (local.get $b9) (i64.const -1)) (local.get $b5))))
    (local.set $a9 (i64.xor (local.get $b9) (i64.and (i64.xor (local.get $b5) (i64.const -1)) (local.get $b6))))
    (local.set $a10 (i64.xor (local.get $b10) (i64.and (i64.xor (local.get $b11) (i64.const -1)) (local.get $b12))))
    (local.set $a11 (i64.xor (local.get $b11) (i64.and (i64.xor (local.get $b12) (i64.const -1)) (local.get $b13))))
    (local.set $a12 (i64.xor (local.get $b12) (i64.and (i64.xor (local.get $b13) (i64.const -1)) (local.get $b14))))
    (local.set $a13 (i64.xor (local.get $b13) (i64.and (i64.xor (local.get $b14) (i64.const -1)) (local.get $b10))))
    (local.set $a14 (i64.xor (local.get $b14) (i64.and (i64.xor (local.get $b10) (i64.const -1)) (local.get $b11))))
    (local.set $a15 (i64.xor (local.get $b15) (i64.and (i64.xor (local.get $b16) (i64.const -1)) (local.get $b17))))
    (local.set $a16 (i64.xor (local.get $b16) (i64.and (i64.xor (local.get $b17) (i64.const -1)) (local.get $b18))))
    (local.set $a17 (i64.xor (local.get $b17) (i64.and (i64.xor (local.get $b18) (i64.const -1)) (local.get $b19))))
    (local.set $a18 (i64.xor (local.get $b18) (i64.and (i64.xor (local.get $b19) (i64.const -1)) (local.get $b15))))
    (local.set $a19 (i64.xor (local.get $b19) (i64.and (i64.xor (local.get $b15) (i64.const -1)) (local.get $b16))))
    (local.set $a20 (i64.xor (local.get $b20) (i64.and (i64.xor (local.get $b21) (i64.const -1)) (local.get $b22))))
    (local.set $a21 (i64.xor (local.get $b21) (i64.and (i64.xor (local.get $b22) (i64.const -1)) (local.get $b23))))
    (local.set $a22 (i64.xor (local.get $b22) (i64.and (i64.xor (local.get $b23) (i64.const -1)) (local.get $b24))))
    (local.set $a23 (i64.xor (local.get $b23) (i64.and (i64.xor (local.get $b24) (i64.const -1)) (local.get $b20))))
    (local.set $a24 (i64.xor (local.get $b24) (i64.and (i64.xor (local.get $b20) (i64.const -1)) (local.get $b21))))
    ;; iota
    (local.set $a0 (i64.xor (local.get $a0)
      (i64.load (i32.add (i32.const 0x20900) (i32.shl (local.get $r) (i32.const 3))))))
    (local.set $r (i32.add (local.get $r) (i32.const 1)))
    (br_if $round (i32.lt_u (local.get $r) (i32.const 24))))
  (i64.store offset=0 (local.get $s) (local.get $a0))
  (i64.store offset=8 (local.get $s) (local.get $a1))
  (i64.store offset=16 (local.get $s) (local.get $a2))
  (i64.store offset=24 (local.get $s) (local.get $a3))
  (i64.store offset=32 (local.get $s) (local.get $a4))
  (i64.store offset=40 (local.get $s) (local.get $a5))
  (i64.store offset=48 (local.get $s) (local.get $a6))
  (i64.store offset=56 (local.get $s) (local.get $a7))
  (i64.store offset=64 (local.get $s) (local.get $a8))
  (i64.store offset=72 (local.get $s) (local.get $a9))
  (i64.store offset=80 (local.get $s) (local.get $a10))
  (i64.store offset=88 (local.get $s) (local.get $a11))
  (i64.store offset=96 (local.get $s) (local.get $a12))
  (i64.store offset=104 (local.get $s) (local.get $a13))
  (i64.store offset=112 (local.get $s) (local.get $a14))
  (i64.store offset=120 (local.get $s) (local.get $a15))
  (i64.store offset=128 (local.get $s) (local.get $a16))
  (i64.store offset=136 (local.get $s) (local.get $a17))
  (i64.store offset=144 (local.get $s) (local.get $a18))
  (i64.store offset=152 (local.get $s) (local.get $a19))
  (i64.store offset=160 (local.get $s) (local.get $a20))
  (i64.store offset=168 (local.get $s) (local.get $a21))
  (i64.store offset=176 (local.get $s) (local.get $a22))
  (i64.store offset=184 (local.get $s) (local.get $a23))
  (i64.store offset=192 (local.get $s) (local.get $a24)))

;; XOR the 136-byte block at $p into the state and permute.
(func $keccak_block (param $p i32)
  (local $i i32) (local $q i32)
  (loop $lane
    (local.set $q (i32.add (i32.const 0x23000) (local.get $i)))
    (i64.store (local.get $q)
      (i64.xor (i64.load (local.get $q)) (i64.load align=1 (i32.add (local.get $p) (local.get $i)))))
    (local.set $i (i32.add (local.get $i) (i32.const 8)))
    (br_if $lane (i32.lt_u (local.get $i) (i32.const 136))))
  (call $keccak_f (i32.const 0x23000)))

;; Absorb [$p, $p + $n) into a fresh state at 0x23000 and run the final
;; permutation. The tail is absorbed in place: whole lanes first, then the
;; last partial lane masked to its length with the 0x01 domain byte above it,
;; then the closing 0x80 of pad10*1 in the last byte of the rate. Reads up to
;; seven bytes past the input, which every caller's buffer allows.
(func $keccak_absorb (param $p i32) (param $n i32)
  (local $i i32) (local $q i32) (local $rem i32) (local $lane i64)
  ;; Empty digest in little-endian lanes.
  (if (i32.eqz (local.get $n)) (then
    (i64.store (i32.const 0x23000) (i64.const 0x3c23f7860146d2c5))
    (i64.store (i32.const 0x23008) (i64.const 0xc003c7dcb27d7e92))
    (i64.store (i32.const 0x23010) (i64.const 0x3b2782ca53b600e5))
    (i64.store (i32.const 0x23018) (i64.const 0x70a4855d04d8fa7b))
    (return)))
  ;; One or two words fill whole lanes. Only the suffix needs clearing.
  (if (i32.or (i32.eq (local.get $n) (i32.const 32)) (i32.eq (local.get $n) (i32.const 64))) (then
    (v128.store (i32.const 0x23000) (v128.load (local.get $p)))
    (v128.store (i32.const 0x23010) (v128.load offset=16 (local.get $p)))
    (if (i32.eq (local.get $n) (i32.const 64))
      (then
        (v128.store (i32.const 0x23020) (v128.load offset=32 (local.get $p)))
        (v128.store (i32.const 0x23030) (v128.load offset=48 (local.get $p))))
      (else
        (v128.store (i32.const 0x23020) (v128.const i64x2 1 0))
        (v128.store (i32.const 0x23030) (v128.const i64x2 0 0))))
    (i64.store (i32.const 0x23040) (i64.extend_i32_u (i32.eq (local.get $n) (i32.const 64))))
    (i64.store (i32.const 0x23048) (i64.const 0))
    (v128.store (i32.const 0x23050) (v128.const i64x2 0 0))
    (v128.store (i32.const 0x23060) (v128.const i64x2 0 0))
    (v128.store (i32.const 0x23070) (v128.const i64x2 0 0))
    (v128.store (i32.const 0x23080) (v128.const i64x2 0x8000000000000000 0))
    (v128.store (i32.const 0x23090) (v128.const i64x2 0 0))
    (v128.store (i32.const 0x230a0) (v128.const i64x2 0 0))
    (v128.store (i32.const 0x230b0) (v128.const i64x2 0 0))
    (i64.store (i32.const 0x230c0) (i64.const 0))
    (return_call $keccak_f (i32.const 0x23000))))
  (loop $zero
    (i64.store (i32.add (i32.const 0x23000) (local.get $i)) (i64.const 0))
    (local.set $i (i32.add (local.get $i) (i32.const 8)))
    (br_if $zero (i32.lt_u (local.get $i) (i32.const 200))))
  (block $short (loop $full
    (br_if $short (i32.lt_u (local.get $n) (i32.const 136)))
    (call $keccak_block (local.get $p))
    (local.set $p (i32.add (local.get $p) (i32.const 136)))
    (local.set $n (i32.sub (local.get $n) (i32.const 136)))
    (br $full)))
  (local.set $i (i32.const 0))
  (block $tail (loop $lanes
    (br_if $tail (i32.lt_u (i32.sub (local.get $n) (local.get $i)) (i32.const 8)))
    (local.set $q (i32.add (i32.const 0x23000) (local.get $i)))
    (i64.store (local.get $q)
      (i64.xor (i64.load (local.get $q)) (i64.load align=1 (i32.add (local.get $p) (local.get $i)))))
    (local.set $i (i32.add (local.get $i) (i32.const 8)))
    (br $lanes)))
  (local.set $rem (i32.sub (local.get $n) (local.get $i)))
  (local.set $lane (i64.shl (i64.const 1) (i64.extend_i32_u (i32.shl (local.get $rem) (i32.const 3)))))
  (if (local.get $rem) (then
    (local.set $lane (i64.or (local.get $lane)
      (i64.and (i64.load align=1 (i32.add (local.get $p) (local.get $i)))
        (i64.sub (local.get $lane) (i64.const 1)))))))
  (local.set $q (i32.add (i32.const 0x23000) (local.get $i)))
  (i64.store (local.get $q) (i64.xor (i64.load (local.get $q)) (local.get $lane)))
  (i64.store (i32.const 0x23080) (i64.xor (i64.load (i32.const 0x23080)) (i64.const 0x8000000000000000)))
  (call $keccak_f (i32.const 0x23000)))

;; keccak256 of [$p, $p + $n), 32 digest bytes at $out.
(func $keccak (export "keccak256") (param $p i32) (param $n i32) (param $out i32)
  (call $keccak_absorb (local.get $p) (local.get $n))
  (i64.store align=1 (local.get $out) (i64.load (i32.const 0x23000)))
  (i64.store offset=8 align=1 (local.get $out) (i64.load (i32.const 0x23008)))
  (i64.store offset=16 align=1 (local.get $out) (i64.load (i32.const 0x23010)))
  (i64.store offset=24 align=1 (local.get $out) (i64.load (i32.const 0x23018))))

;; keccak256 as a stack word: the digest read as a big-endian integer.
(func $keccak_word (param $p i32) (param $n i32) (result i64 i64 i64 i64)
  (call $keccak_absorb (local.get $p) (local.get $n))
  (call $bswap64 (i64.load (i32.const 0x23018)))
  (call $bswap64 (i64.load (i32.const 0x23010)))
  (call $bswap64 (i64.load (i32.const 0x23008)))
  (call $bswap64 (i64.load (i32.const 0x23000))))
