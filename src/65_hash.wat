;; ---- SHA-256 and RIPEMD-160 (precompiles 0x02 and 0x03) ----
;; Static data:
;;   0x21800 SHA-256 round constants, 64 x u32     0x21900 SHA-256 initial state
;;   0x21a00 RIPEMD message order left / 0x21a50 right, 80 bytes each
;;   0x21aa0 RIPEMD rotations left / 0x21af0 right, 80 bytes each
;;   0x21b40 RIPEMD constants left / 0x21b54 right, 5 x u32 each   0x21b68 initial state
;; Scratch: 0x23500 schedule W (64 x u32), 0x23600 state, 0x23640 final blocks (128 bytes)
(data (i32.const 0x21800)
  "\98\2f\8a\42\91\44\37\71\cf\fb\c0\b5\a5\db\b5\e9\5b\c2\56\39\f1\11\f1\59\a4\82\3f\92\d5\5e\1c\ab"
  "\98\aa\07\d8\01\5b\83\12\be\85\31\24\c3\7d\0c\55\74\5d\be\72\fe\b1\de\80\a7\06\dc\9b\74\f1\9b\c1"
  "\c1\69\9b\e4\86\47\be\ef\c6\9d\c1\0f\cc\a1\0c\24\6f\2c\e9\2d\aa\84\74\4a\dc\a9\b0\5c\da\88\f9\76"
  "\52\51\3e\98\6d\c6\31\a8\c8\27\03\b0\c7\7f\59\bf\f3\0b\e0\c6\47\91\a7\d5\51\63\ca\06\67\29\29\14"
  "\85\0a\b7\27\38\21\1b\2e\fc\6d\2c\4d\13\0d\38\53\54\73\0a\65\bb\0a\6a\76\2e\c9\c2\81\85\2c\72\92"
  "\a1\e8\bf\a2\4b\66\1a\a8\70\8b\4b\c2\a3\51\6c\c7\19\e8\92\d1\24\06\99\d6\85\35\0e\f4\70\a0\6a\10"
  "\16\c1\a4\19\08\6c\37\1e\4c\77\48\27\b5\bc\b0\34\b3\0c\1c\39\4a\aa\d8\4e\4f\ca\9c\5b\f3\6f\2e\68"
  "\ee\82\8f\74\6f\63\a5\78\14\78\c8\84\08\02\c7\8c\fa\ff\be\90\eb\6c\50\a4\f7\a3\f9\be\f2\78\71\c6")
(data (i32.const 0x21900)
  "\67\e6\09\6a\85\ae\67\bb\72\f3\6e\3c\3a\f5\4f\a5\7f\52\0e\51\8c\68\05\9b\ab\d9\83\1f\19\cd\e0\5b")
(data (i32.const 0x21a00)
  "\00\01\02\03\04\05\06\07\08\09\0a\0b\0c\0d\0e\0f"
  "\07\04\0d\01\0a\06\0f\03\0c\00\09\05\02\0e\0b\08"
  "\03\0a\0e\04\09\0f\08\01\02\07\00\06\0d\0b\05\0c"
  "\01\09\0b\0a\00\08\0c\04\0d\03\07\0f\0e\05\06\02"
  "\04\00\05\09\07\0c\02\0a\0e\01\03\08\0b\06\0f\0d")
(data (i32.const 0x21a50)
  "\05\0e\07\00\09\02\0b\04\0d\06\0f\08\01\0a\03\0c"
  "\06\0b\03\07\00\0d\05\0a\0e\0f\08\0c\04\09\01\02"
  "\0f\05\01\03\07\0e\06\09\0b\08\0c\02\0a\00\04\0d"
  "\08\06\04\01\03\0b\0f\00\05\0c\02\0d\09\07\0a\0e"
  "\0c\0f\0a\04\01\05\08\07\06\02\0d\0e\00\03\09\0b")
(data (i32.const 0x21aa0)
  "\0b\0e\0f\0c\05\08\07\09\0b\0d\0e\0f\06\07\09\08"
  "\07\06\08\0d\0b\09\07\0f\07\0c\0f\09\0b\07\0d\0c"
  "\0b\0d\06\07\0e\09\0d\0f\0e\08\0d\06\05\0c\07\05"
  "\0b\0c\0e\0f\0e\0f\09\08\09\0e\05\06\08\06\05\0c"
  "\09\0f\05\0b\06\08\0d\0c\05\0c\0d\0e\0b\08\05\06")
(data (i32.const 0x21af0)
  "\08\09\09\0b\0d\0f\0f\05\07\07\08\0b\0e\0e\0c\06"
  "\09\0d\0f\07\0c\08\09\0b\07\07\0c\07\06\0f\0d\0b"
  "\09\07\0f\0b\08\06\06\0e\0c\0d\05\0e\0d\0d\07\05"
  "\0f\05\08\0b\0e\0e\06\0e\06\09\0c\09\0c\05\0f\08"
  "\08\05\0c\09\0c\05\0e\06\08\0d\06\05\0f\0d\0b\0b")
(data (i32.const 0x21b40)
  "\00\00\00\00\99\79\82\5a\a1\eb\d9\6e\dc\bc\1b\8f\4e\fd\53\a9")
(data (i32.const 0x21b54)
  "\e6\8b\a2\50\24\d1\4d\5c\f3\3e\70\6d\e9\76\6d\7a\00\00\00\00")
(data (i32.const 0x21b68)
  "\01\23\45\67\89\ab\cd\ef\fe\dc\ba\98\76\54\32\10\f0\e1\d2\c3")

(func $bswap32 (param $x i32) (result i32)
  (i32.or
    (i32.and (i32.rotl (local.get $x) (i32.const 8)) (i32.const 0x00ff00ff))
    (i32.and (i32.rotr (local.get $x) (i32.const 8)) (i32.const 0xff00ff00))))

;; One SHA-256 compression of the 64-byte block at $p into the state at 0x23600.
(func $sha256_block (param $p i32)
  (local $i i32) (local $w i32) (local $x i32) (local $y i32) (local $t1 i32) (local $t2 i32)
  (local $a i32) (local $b i32) (local $c i32) (local $d i32)
  (local $e i32) (local $f i32) (local $g i32) (local $h i32)
  (loop $load
    (i32.store (i32.add (i32.const 0x23500) (local.get $i))
      (call $bswap32 (i32.load align=1 (i32.add (local.get $p) (local.get $i)))))
    (local.set $i (i32.add (local.get $i) (i32.const 4)))
    (br_if $load (i32.lt_u (local.get $i) (i32.const 64))))
  (loop $extend
    (local.set $w (i32.add (i32.const 0x23500) (local.get $i)))
    (local.set $x (i32.load (i32.sub (local.get $w) (i32.const 60))))
    (local.set $y (i32.load (i32.sub (local.get $w) (i32.const 8))))
    (i32.store (local.get $w)
      (i32.add
        (i32.add (i32.load (i32.sub (local.get $w) (i32.const 64)))
          (i32.xor (i32.xor (i32.rotr (local.get $x) (i32.const 7)) (i32.rotr (local.get $x) (i32.const 18)))
            (i32.shr_u (local.get $x) (i32.const 3))))
        (i32.add (i32.load (i32.sub (local.get $w) (i32.const 28)))
          (i32.xor (i32.xor (i32.rotr (local.get $y) (i32.const 17)) (i32.rotr (local.get $y) (i32.const 19)))
            (i32.shr_u (local.get $y) (i32.const 10))))))
    (local.set $i (i32.add (local.get $i) (i32.const 4)))
    (br_if $extend (i32.lt_u (local.get $i) (i32.const 256))))
  (local.set $a (i32.load (i32.const 0x23600))) (local.set $b (i32.load (i32.const 0x23604)))
  (local.set $c (i32.load (i32.const 0x23608))) (local.set $d (i32.load (i32.const 0x2360c)))
  (local.set $e (i32.load (i32.const 0x23610))) (local.set $f (i32.load (i32.const 0x23614)))
  (local.set $g (i32.load (i32.const 0x23618))) (local.set $h (i32.load (i32.const 0x2361c)))
  (local.set $i (i32.const 0))
  (loop $round
    (local.set $t1 (i32.add
      (i32.add (local.get $h)
        (i32.xor (i32.xor (i32.rotr (local.get $e) (i32.const 6)) (i32.rotr (local.get $e) (i32.const 11)))
          (i32.rotr (local.get $e) (i32.const 25))))
      (i32.add
        (i32.xor (i32.and (local.get $e) (local.get $f))
          (i32.and (i32.xor (local.get $e) (i32.const -1)) (local.get $g)))
        (i32.add (i32.load (i32.add (i32.const 0x21800) (local.get $i)))
          (i32.load (i32.add (i32.const 0x23500) (local.get $i)))))))
    (local.set $t2 (i32.add
      (i32.xor (i32.xor (i32.rotr (local.get $a) (i32.const 2)) (i32.rotr (local.get $a) (i32.const 13)))
        (i32.rotr (local.get $a) (i32.const 22)))
      (i32.xor (i32.xor (i32.and (local.get $a) (local.get $b)) (i32.and (local.get $a) (local.get $c)))
        (i32.and (local.get $b) (local.get $c)))))
    (local.set $h (local.get $g)) (local.set $g (local.get $f)) (local.set $f (local.get $e))
    (local.set $e (i32.add (local.get $d) (local.get $t1)))
    (local.set $d (local.get $c)) (local.set $c (local.get $b)) (local.set $b (local.get $a))
    (local.set $a (i32.add (local.get $t1) (local.get $t2)))
    (local.set $i (i32.add (local.get $i) (i32.const 4)))
    (br_if $round (i32.lt_u (local.get $i) (i32.const 256))))
  (i32.store (i32.const 0x23600) (i32.add (i32.load (i32.const 0x23600)) (local.get $a)))
  (i32.store (i32.const 0x23604) (i32.add (i32.load (i32.const 0x23604)) (local.get $b)))
  (i32.store (i32.const 0x23608) (i32.add (i32.load (i32.const 0x23608)) (local.get $c)))
  (i32.store (i32.const 0x2360c) (i32.add (i32.load (i32.const 0x2360c)) (local.get $d)))
  (i32.store (i32.const 0x23610) (i32.add (i32.load (i32.const 0x23610)) (local.get $e)))
  (i32.store (i32.const 0x23614) (i32.add (i32.load (i32.const 0x23614)) (local.get $f)))
  (i32.store (i32.const 0x23618) (i32.add (i32.load (i32.const 0x23618)) (local.get $g)))
  (i32.store (i32.const 0x2361c) (i32.add (i32.load (i32.const 0x2361c)) (local.get $h))))

;; SHA-256 of [$p, $p + $n): 32 digest bytes at $out.
(func $sha256 (param $p i32) (param $n i32) (param $out i32)
  (local $bits i64) (local $i i32) (local $last i32)
  (local.set $bits (i64.shl (i64.extend_i32_u (local.get $n)) (i64.const 3)))
  (memory.copy (i32.const 0x23600) (i32.const 0x21900) (i32.const 32))
  (block $short (loop $full
    (br_if $short (i32.lt_u (local.get $n) (i32.const 64)))
    (call $sha256_block (local.get $p))
    (local.set $p (i32.add (local.get $p) (i32.const 64)))
    (local.set $n (i32.sub (local.get $n) (i32.const 64)))
    (br $full)))
  ;; Tail, 0x80, zeros, 64-bit big-endian bit length: one block or two.
  (memory.fill (i32.const 0x23640) (i32.const 0) (i32.const 128))
  (memory.copy (i32.const 0x23640) (local.get $p) (local.get $n))
  (i32.store8 (i32.add (i32.const 0x23640) (local.get $n)) (i32.const 0x80))
  (local.set $last (select (i32.const 0x23680) (i32.const 0x23640) (i32.ge_u (local.get $n) (i32.const 56))))
  (i64.store offset=56 align=1 (local.get $last) (call $bswap64 (local.get $bits)))
  (call $sha256_block (i32.const 0x23640))
  (if (i32.ge_u (local.get $n) (i32.const 56)) (then (call $sha256_block (i32.const 0x23680))))
  (loop $emit
    (i32.store align=1 (i32.add (local.get $out) (local.get $i))
      (call $bswap32 (i32.load (i32.add (i32.const 0x23600) (local.get $i)))))
    (local.set $i (i32.add (local.get $i) (i32.const 4)))
    (br_if $emit (i32.lt_u (local.get $i) (i32.const 32)))))

;; The RIPEMD-160 round function for step $j (0..79).
(func $rmd_f (param $j i32) (param $x i32) (param $y i32) (param $z i32) (result i32)
  (local $k i32)
  (local.set $k (i32.shr_u (local.get $j) (i32.const 4)))
  (if (i32.eqz (local.get $k))
    (then (return (i32.xor (i32.xor (local.get $x) (local.get $y)) (local.get $z)))))
  (if (i32.eq (local.get $k) (i32.const 1))
    (then (return (i32.or (i32.and (local.get $x) (local.get $y))
      (i32.and (i32.xor (local.get $x) (i32.const -1)) (local.get $z))))))
  (if (i32.eq (local.get $k) (i32.const 2))
    (then (return (i32.xor (i32.or (local.get $x) (i32.xor (local.get $y) (i32.const -1))) (local.get $z)))))
  (if (i32.eq (local.get $k) (i32.const 3))
    (then (return (i32.or (i32.and (local.get $x) (local.get $z))
      (i32.and (local.get $y) (i32.xor (local.get $z) (i32.const -1)))))))
  (i32.xor (local.get $x) (i32.or (local.get $y) (i32.xor (local.get $z) (i32.const -1)))))

;; One RIPEMD-160 compression of the 64-byte block at $p into the state at 0x23600.
(func $rmd_block (param $p i32)
  (local $j i32) (local $t i32)
  (local $a i32) (local $b i32) (local $c i32) (local $d i32) (local $e i32)
  (local $a2 i32) (local $b2 i32) (local $c2 i32) (local $d2 i32) (local $e2 i32)
  (local.set $a (i32.load (i32.const 0x23600))) (local.set $b (i32.load (i32.const 0x23604)))
  (local.set $c (i32.load (i32.const 0x23608))) (local.set $d (i32.load (i32.const 0x2360c)))
  (local.set $e (i32.load (i32.const 0x23610)))
  (local.set $a2 (local.get $a)) (local.set $b2 (local.get $b)) (local.set $c2 (local.get $c))
  (local.set $d2 (local.get $d)) (local.set $e2 (local.get $e))
  (loop $step
    ;; left line
    (local.set $t (i32.add
      (i32.rotl
        (i32.add
          (i32.add (local.get $a) (call $rmd_f (local.get $j) (local.get $b) (local.get $c) (local.get $d)))
          (i32.add
            (i32.load align=1 (i32.add (local.get $p)
              (i32.shl (i32.load8_u (i32.add (i32.const 0x21a00) (local.get $j))) (i32.const 2))))
            (i32.load (i32.add (i32.const 0x21b40)
              (i32.shl (i32.shr_u (local.get $j) (i32.const 4)) (i32.const 2))))))
        (i32.load8_u (i32.add (i32.const 0x21aa0) (local.get $j))))
      (local.get $e)))
    (local.set $a (local.get $e)) (local.set $e (local.get $d))
    (local.set $d (i32.rotl (local.get $c) (i32.const 10)))
    (local.set $c (local.get $b)) (local.set $b (local.get $t))
    ;; right line: the round functions run in the opposite order
    (local.set $t (i32.add
      (i32.rotl
        (i32.add
          (i32.add (local.get $a2)
            (call $rmd_f (i32.sub (i32.const 79) (local.get $j)) (local.get $b2) (local.get $c2) (local.get $d2)))
          (i32.add
            (i32.load align=1 (i32.add (local.get $p)
              (i32.shl (i32.load8_u (i32.add (i32.const 0x21a50) (local.get $j))) (i32.const 2))))
            (i32.load (i32.add (i32.const 0x21b54)
              (i32.shl (i32.shr_u (local.get $j) (i32.const 4)) (i32.const 2))))))
        (i32.load8_u (i32.add (i32.const 0x21af0) (local.get $j))))
      (local.get $e2)))
    (local.set $a2 (local.get $e2)) (local.set $e2 (local.get $d2))
    (local.set $d2 (i32.rotl (local.get $c2) (i32.const 10)))
    (local.set $c2 (local.get $b2)) (local.set $b2 (local.get $t))
    (local.set $j (i32.add (local.get $j) (i32.const 1)))
    (br_if $step (i32.lt_u (local.get $j) (i32.const 80))))
  (local.set $t (i32.add (i32.add (i32.load (i32.const 0x23604)) (local.get $c)) (local.get $d2)))
  (i32.store (i32.const 0x23604) (i32.add (i32.add (i32.load (i32.const 0x23608)) (local.get $d)) (local.get $e2)))
  (i32.store (i32.const 0x23608) (i32.add (i32.add (i32.load (i32.const 0x2360c)) (local.get $e)) (local.get $a2)))
  (i32.store (i32.const 0x2360c) (i32.add (i32.add (i32.load (i32.const 0x23610)) (local.get $a)) (local.get $b2)))
  (i32.store (i32.const 0x23610) (i32.add (i32.add (i32.load (i32.const 0x23600)) (local.get $b)) (local.get $c2)))
  (i32.store (i32.const 0x23600) (local.get $t)))

;; RIPEMD-160 of [$p, $p + $n): 20 digest bytes at $out.
(func $ripemd160 (param $p i32) (param $n i32) (param $out i32)
  (local $bits i64) (local $last i32)
  (local.set $bits (i64.shl (i64.extend_i32_u (local.get $n)) (i64.const 3)))
  (memory.copy (i32.const 0x23600) (i32.const 0x21b68) (i32.const 20))
  (block $short (loop $full
    (br_if $short (i32.lt_u (local.get $n) (i32.const 64)))
    (call $rmd_block (local.get $p))
    (local.set $p (i32.add (local.get $p) (i32.const 64)))
    (local.set $n (i32.sub (local.get $n) (i32.const 64)))
    (br $full)))
  ;; Tail, 0x80, zeros, 64-bit little-endian bit length.
  (memory.fill (i32.const 0x23640) (i32.const 0) (i32.const 128))
  (memory.copy (i32.const 0x23640) (local.get $p) (local.get $n))
  (i32.store8 (i32.add (i32.const 0x23640) (local.get $n)) (i32.const 0x80))
  (local.set $last (select (i32.const 0x23680) (i32.const 0x23640) (i32.ge_u (local.get $n) (i32.const 56))))
  (i64.store offset=56 align=1 (local.get $last) (local.get $bits))
  (call $rmd_block (i32.const 0x23640))
  (if (i32.ge_u (local.get $n) (i32.const 56)) (then (call $rmd_block (i32.const 0x23680))))
  (memory.copy (local.get $out) (i32.const 0x23600) (i32.const 20)))
