;; guillotine-wasm core. Hand-written WebAssembly text.
;;
;; scripts/build.sh concatenates src/*.wat in name order inside one (module ...).
;; Lines starting with ";;@T " are uncommented in the trace build
;; (build/guillotine_trace.wasm). Lines ending in ";;@N" are dropped from it.
;;
;; A U256 is four i64 limbs, least significant first. In memory a U256 is 32
;; bytes: limb i at byte offset 8*i, each limb little-endian.

;; Every opcode handler has this type and ends in a tail call to the next one.
;;   ip   address of the current 8-byte dispatch item {h:u16, a:u16, b:u32}
;;   sp   address of the slot the top word is spilled to on the next push
;;   gas  gas left
;;   t0..t3  the top stack word (undefined when the frame's stack is empty)
;; A frame holding n words keeps words 0..n-2 at sbase + 32*i, the top word in
;; t0..t3, and sp = sbase + 32*(n-1). An empty frame has sp = sbase - 32.
(type $h (func (param i32 i32 i64 i64 i64 i64 i64)))

(import "host" "precompile" (func $host_precompile
  (param i32 i32 i32 i64 i32 i32) (result i64)))
;;@T (import "host" "trace_step" (func $trace_step
;;@T   (param i32 i32 i64 i32 i32 i32 i32 i64 i64 i64 i64 i32 i64)))
;;@T (import "host" "prof" (func $prof (param i32 i32)))

(memory (export "memory") 65536 65536)
(table $T 512 512 funcref)

;; ---- Linear memory regions. verify/safety.py proves they are disjoint. ----
(global $ENV i32 (i32.const 0x00010000))
(global $TX i32 (i32.const 0x00010200))
(global $RES i32 (i32.const 0x00010400))
(global $STATIC_BASE i32 (i32.const 0x00020000))
(global $STATIC_END i32 (i32.const 0x00100000))
(global $CTX_BASE i32 (i32.const 0x00100000))
(global $CTX_END i32 (i32.const 0x00200000))
(global $STACK_BASE i32 (i32.const 0x00200000))
(global $STACK_END i32 (i32.const 0x02400000))
(global $IO_BASE i32 (i32.const 0x02400000))
(global $IO_END i32 (i32.const 0x04000000))
(global $AIDX_BASE i32 (i32.const 0x04000000))
(global $AIDX_END i32 (i32.const 0x05000000))
(global $ACCT_BASE i32 (i32.const 0x05000000))
(global $ACCT_END i32 (i32.const 0x10000000))
(global $SIDX_BASE i32 (i32.const 0x10000000))
(global $SIDX_END i32 (i32.const 0x12000000))
(global $SLOT_BASE i32 (i32.const 0x12000000))
(global $SLOT_END i32 (i32.const 0x30000000))
(global $JOURNAL_BASE i32 (i32.const 0x30000000))
(global $JOURNAL_END i32 (i32.const 0x40000000))
(global $LOGS_BASE i32 (i32.const 0x40000000))
(global $LOGS_END i32 (i32.const 0x48000000))
(global $RET_BASE i32 (i32.const 0x48000000))
(global $RET_END i32 (i32.const 0x50000000))
(global $PCODE_BASE i32 (i32.const 0x50000000))
(global $PCODE_END i32 (i32.const 0x70000000))
(global $TCODE_BASE i32 (i32.const 0x70000000))
(global $TCODE_END i32 (i32.const 0x80000000))
(global $MEM_BASE i32 (i32.const 0x80000000))
(global $MEM_END i32 (i32.const 0xffff0000))

;; ---- Static tables and scratch inside [STATIC_BASE, STATIC_END) ----
;; 0x20000 OPTAB    256 x 8: {need:u16, span:u16, cost:u16, delta:i16} for the active fork
;; 0x20800 TMP      two dispatch items: the Tier 0 opcode and H_T0NEXT
;; 0x20900 KECCAK_RC 24 x 8
;; 0x21000 OPBASE   256 x 8: {in:u8, out:u8, since:u8, pad, cost:u16, pad:u16}
;; 0x21800 SHA256_K 64 x 4
;; 0x21a00 RIPEMD tables
;; 0x22000 DIV scratch (see u256.wat)
;; 0x23000 hashing scratch (keccak state, small buffers)
;; 0x34000 slot memo 64 x 4: record pointers, cleared by world_reset
;; 0x30000 CCACHE   4096 x 4: code cache buckets
(global $OPTAB i32 (i32.const 0x20000))
(global $TMP i32 (i32.const 0x20800))

;; ---- Record layouts (host/abi.h mirrors these) ----
;; Account, 96 bytes: 0 addr, 32 balance, 64 nonce:i64, 72 code:i32, 76 exists:u8,
;;   77 warm:u8, 78 created:u8, 79 destroyed:u8, 80 touched:u8, 84 slots:i32
;; Slot, 144 bytes: 0 key, 32 value, 64 original, 96 transient, 128 acct:i32,
;;   132 warm:u8, 136 next:i32
;; Code object: 0 len:i32, 4 hashed:i32, 8 hash:U256, 40 heat:i32, 44 sched:i32,
;;   48 next:i32, 52 persistent:i32, 64 bytes..., then at least 64 zero bytes
;; Journal entry, 40 bytes: 0 addr:i32, 4 len:i32, 8 old bytes (up to 32)
;; Frame save area, 256 bytes at CTX_BASE + 256*index: see call.wat

;; ---- World state ----
(global $fork (mut i32) (i32.const 14))
(global $tier_mode (mut i32) (i32.const 0))
(global $acct_top (mut i32) (i32.const 0x05000000))
(global $aidx_cap (mut i32) (i32.const 1024))
(global $slot_top (mut i32) (i32.const 0x12000000))
(global $sidx_cap (mut i32) (i32.const 4096))
(global $jtop (mut i32) (i32.const 0x30000000))
(global $logs_len (mut i32) (i32.const 0))
(global $pcode_top (mut i32) (i32.const 0x50000000))
(global $tcode_top (mut i32) (i32.const 0x70000000))
(global $refund (mut i64) (i64.const 0))

;; ---- Result of the frame that just ended ----
;; $rs: 1 success, 0 failure (all gas consumed), -1 revert. $rg: gas left.
;; The output is RET_BASE[0, $ret_len). The same buffer is the return data of
;; the running frame: only one of the two is live at any time.
(global $rs (mut i32) (i32.const 0))
(global $rg (mut i64) (i64.const 0))
(global $ret_len (mut i32) (i32.const 0))

;; ---- Running frame. Saved to and restored from the frame save area around a
;; nested call, so handlers read them without indirection. ----
(global $fp (mut i32) (i32.const 0x00100000))  ;; this frame's save area
(global $code (mut i32) (i32.const 0))         ;; code bytes
(global $codelen (mut i32) (i32.const 0))
(global $cobj (mut i32) (i32.const 0))         ;; code object
(global $mem (mut i32) (i32.const 0x80000000)) ;; this frame's EVM memory
(global $msize (mut i32) (i32.const 0))        ;; bytes, a multiple of 32
(global $sbase (mut i32) (i32.const 0))        ;; this frame's first stack slot
(global $self (mut i32) (i32.const 0))         ;; account record
(global $input (mut i32) (i32.const 0))
(global $inlen (mut i32) (i32.const 0))
(global $depth (mut i32) (i32.const 0))
(global $ro (mut i32) (i32.const 0))
(global $pc (mut i32) (i32.const 0))           ;; Tier 0 program counter
(global $sched (mut i32) (i32.const 0))        ;; schedule, 0 while cold
(global $items (mut i32) (i32.const 0))
(global $map (mut i32) (i32.const 0))
(global $thresh (mut i32) (i32.const 0))

(func $die
  (global.set $rs (i32.const 0))
  (global.set $rg (i64.const 0))
  (global.set $ret_len (i32.const 0)))
