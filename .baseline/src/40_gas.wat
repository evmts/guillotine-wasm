;; ---- Gas formulas ----
;; verify/prove_gas.py proves the memory formulas exact and overflow-free for
;; every reachable argument.

;; Words needed for $n bytes: ceil(n / 32). n < 2^34.
(func $words (param $n i64) (result i64)
  (i64.shr_u (i64.add (local.get $n) (i64.const 31)) (i64.const 5)))

;; Total memory gas for $w words: 3w + floor(w^2 / 512). w < 2^29.
(func $mem_cost (param $w i64) (result i64)
  (i64.add (i64.mul (local.get $w) (i64.const 3))
    (i64.shr_u (i64.mul (local.get $w) (local.get $w)) (i64.const 9))))
