// Wasmtime embedding of the guillotine-wasm core.
//
// One process-wide engine; modules are compiled (or deserialized from .cwasm)
// once per process and shared; every GW owns its own store, linker and
// instance, so use one GW per thread. All wasm must run on a thread created
// with gw_thread_create() (1 GiB native stack): EVM call depth 1024 recurses
// natively inside wasm.
//
// Every export wrapper returns false if the call trapped. The trap has then
// already been reported on stderr (message, trap code, wasm backtrace) and the
// instance rebuilt from scratch, which invalidates any pointer previously
// returned by gw_ptr(). g->last_error keeps the message.
#pragma once
#include "abi.h"
#include "host.h"
#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <wasmtime.h>

// Exports: name and signature ("params:results", i = i32, I = i64).
#define GW_EXPORTS(X)                                                          \
  X(init, ":")                                                                 \
  X(world_reset, ":")                                                          \
  X(env_blobfee, ":")                                                          \
  X(acct_load, "iiIii:i")                                                      \
  X(slot_load, "iii:")                                                         \
  X(tx_run, ":i")                                                              \
  X(bench_prepare, ":I")                                                       \
  X(bench_call, "I:")                                                          \
  X(bench_prime, ":")                                                          \
  X(keccak256, "iii:")                                                         \
  X(acct_count, ":i")                                                          \
  X(acct_at, "i:i")                                                            \
  X(slot_count, ":i")                                                          \
  X(slot_at, "i:i")                                                            \
  X(acct_code_hash, "ii:")                                                     \
  X(t_op, "iiiii:")

enum {
#define X(name, sig) GW_##name,
  GW_EXPORTS(X)
#undef X
      GW_EXPORT_COUNT
};

// Host scratch layout inside [IO_BASE, IO_BASE + IO_SIZE). Host-defined; the
// core only follows the pointers the host writes into the TX block.
#define IO_TX IO_BASE                    // calldata, access list, auths, blob hashes
#define IO_TX_SIZE 0x01000000u           // 16 MiB
#define IO_LOAD (IO_BASE + IO_TX_SIZE)   // acct_load/slot_load argument scratch
#define IO_LOAD_ADDR (IO_LOAD + 0x00)    // U256
#define IO_LOAD_BALANCE (IO_LOAD + 0x20) // U256
#define IO_LOAD_KEY (IO_LOAD + 0x40)     // U256
#define IO_LOAD_VALUE (IO_LOAD + 0x60)   // U256
#define IO_LOAD_CODE (IO_LOAD + 0x80)    // code bytes
#define IO_OUT (IO_BASE + IO_SIZE - 0x40) // 64-byte export output (hashes)
#define IO_LOAD_CODE_MAX (IO_OUT - IO_LOAD_CODE)

// Trace-module callbacks. `stack` points at n-1 U256 records (bottom first);
// `top` is the top word as four little-endian limbs. depth is 0-based.
typedef struct {
  void (*step)(void *ctx, uint32_t pc, uint32_t op, int64_t gas, int32_t cost,
               int32_t depth, const uint8_t *stack, uint32_t n,
               const uint64_t top[4], uint32_t msize, int64_t refund);
  void (*prof)(void *ctx, int32_t kind, int32_t id);
  void *ctx;
} GwHooks;

typedef struct GW {
  char name[64];
  wasmtime_module_t *module; // shared, owned by the process-wide cache
  wasmtime_linker_t *linker;
  wasmtime_store_t *store;
  wasmtime_context_t *cx;
  wasmtime_instance_t inst;
  wasmtime_memory_t mem;
  uint8_t *base;
  uint64_t size;
  wasmtime_func_t fn[GW_EXPORT_COUNT];
  bool has[GW_EXPORT_COUNT];
  // Optional: when non-NULL the precompile import increments
  // pre_counts[id] (id <= 256) per call.
  uint64_t *pre_counts;
  GwHooks hooks;
  Buf scratch; // precompile output buffer
  uint64_t traps;
  char last_error[1024];
} GW;

// Open an instance of module `name` ("guillotine" or "guillotine_trace").
// Looks for <dir>/<name>.cwasm, else <dir>/<name>.wasm, where dir is
// $GUILLOTINE_WASM_DIR or the executable's directory. A .cwasm older than
// the sibling .wasm is ignored. Returns NULL (with a message) on failure.
GW *gw_open(const char *name);
void gw_close(GW *g);
// Drop the store and instantiate afresh. Returns false on failure.
bool gw_rebuild(GW *g);
// Compile `in_wasm` with the engine configuration and serialize to `out`.
int gw_aot(const char *in_wasm, const char *out_cwasm);
// Engine (process-wide, created on first use).
wasm_engine_t *gw_engine(void);

// Run fn(arg) on a new thread with a 1 GiB native stack.
int gw_thread_create(pthread_t *t, void *(*fn)(void *), void *arg);
// Convenience: run on a big-stack thread and join. Returns fn's result.
void *gw_run_big_stack(void *(*fn)(void *), void *arg);

// ---- Bounds-checked linear memory access ----
static inline uint8_t *gw_ptr(GW *g, uint64_t off, uint64_t len) {
  if (off > g->size || len > g->size - off)
    return NULL;
  return g->base + off;
}
bool gw_write(GW *g, uint32_t off, const void *src, size_t len);
bool gw_read(GW *g, uint32_t off, void *dst, size_t len);
bool gw_zero(GW *g, uint32_t off, size_t len);
// Fixed-width helpers abort() on out-of-bounds: their offsets come from
// abi.h constants, so a failure is a host bug.
void gw_w32(GW *g, uint32_t off, uint32_t v);
void gw_w64(GW *g, uint32_t off, uint64_t v);
uint32_t gw_r32(GW *g, uint32_t off);
uint64_t gw_r64(GW *g, uint32_t off);
void gw_wu256(GW *g, uint32_t off, u256 v);
u256 gw_ru256(GW *g, uint32_t off);

// ---- Typed export wrappers (false = trapped) ----
bool gw_call_export(GW *g, int which, wasmtime_val_raw_t *io, size_t n);
static inline bool gw_init(GW *g) { return gw_call_export(g, GW_init, NULL, 0); }
static inline bool gw_world_reset(GW *g) {
  return gw_call_export(g, GW_world_reset, NULL, 0);
}
static inline bool gw_env_blobfee(GW *g) {
  return gw_call_export(g, GW_env_blobfee, NULL, 0);
}
static inline bool gw_acct_load(GW *g, uint32_t addr, uint32_t balance,
                                uint64_t nonce, uint32_t code, uint32_t len,
                                uint32_t *acct) {
  wasmtime_val_raw_t v[5];
  v[0].i32 = (int32_t)addr;
  v[1].i32 = (int32_t)balance;
  v[2].i64 = (int64_t)nonce;
  v[3].i32 = (int32_t)code;
  v[4].i32 = (int32_t)len;
  if (!gw_call_export(g, GW_acct_load, v, 5))
    return false;
  *acct = (uint32_t)v[0].i32;
  return true;
}
static inline bool gw_slot_load(GW *g, uint32_t acct, uint32_t key,
                                uint32_t value) {
  wasmtime_val_raw_t v[3];
  v[0].i32 = (int32_t)acct;
  v[1].i32 = (int32_t)key;
  v[2].i32 = (int32_t)value;
  return gw_call_export(g, GW_slot_load, v, 3);
}
static inline bool gw_tx_run(GW *g, int32_t *err) {
  wasmtime_val_raw_t v[1];
  if (!gw_call_export(g, GW_tx_run, v, 1))
    return false;
  *err = v[0].i32;
  return true;
}
static inline bool gw_bench_prepare(GW *g, int64_t *gas) {
  wasmtime_val_raw_t v[1];
  if (!gw_call_export(g, GW_bench_prepare, v, 1))
    return false;
  *gas = v[0].i64;
  return true;
}
static inline bool gw_bench_call(GW *g, int64_t gas) {
  wasmtime_val_raw_t v[1];
  v[0].i64 = gas;
  return gw_call_export(g, GW_bench_call, v, 1);
}
static inline bool gw_bench_prime(GW *g) {
  return gw_call_export(g, GW_bench_prime, NULL, 0);
}
static inline bool gw_keccak256(GW *g, uint32_t p, uint32_t n, uint32_t out) {
  wasmtime_val_raw_t v[3];
  v[0].i32 = (int32_t)p;
  v[1].i32 = (int32_t)n;
  v[2].i32 = (int32_t)out;
  return gw_call_export(g, GW_keccak256, v, 3);
}
static inline bool gw_count(GW *g, int which, uint32_t *n) {
  wasmtime_val_raw_t v[1];
  if (!gw_call_export(g, which, v, 1))
    return false;
  *n = (uint32_t)v[0].i32;
  return true;
}
static inline bool gw_acct_count(GW *g, uint32_t *n) {
  return gw_count(g, GW_acct_count, n);
}
static inline bool gw_slot_count(GW *g, uint32_t *n) {
  return gw_count(g, GW_slot_count, n);
}
static inline bool gw_at(GW *g, int which, uint32_t i, uint32_t *p) {
  wasmtime_val_raw_t v[1];
  v[0].i32 = (int32_t)i;
  if (!gw_call_export(g, which, v, 1))
    return false;
  *p = (uint32_t)v[0].i32;
  return true;
}
static inline bool gw_acct_at(GW *g, uint32_t i, uint32_t *p) {
  return gw_at(g, GW_acct_at, i, p);
}
static inline bool gw_slot_at(GW *g, uint32_t i, uint32_t *p) {
  return gw_at(g, GW_slot_at, i, p);
}
static inline bool gw_acct_code_hash(GW *g, uint32_t acct, uint32_t out) {
  wasmtime_val_raw_t v[2];
  v[0].i32 = (int32_t)acct;
  v[1].i32 = (int32_t)out;
  return gw_call_export(g, GW_acct_code_hash, v, 2);
}
static inline bool gw_t_op(GW *g, int32_t op, uint32_t a, uint32_t b,
                           uint32_t c, uint32_t out) {
  wasmtime_val_raw_t v[5];
  v[0].i32 = op;
  v[1].i32 = (int32_t)a;
  v[2].i32 = (int32_t)b;
  v[3].i32 = (int32_t)c;
  v[4].i32 = (int32_t)out;
  return gw_call_export(g, GW_t_op, v, 5);
}
// Call any export by name (for tests / stub-only exports). `io` holds the
// arguments on entry and the results on return; n >= max(params, results).
// Returns false on a trap or if the export is missing.
bool gw_call_named(GW *g, const char *name, wasmtime_val_raw_t *io, size_t n);

// ---- State root / logs hash (trie.c) ----
// Build the post-state root from the core's account and slot records.
// Returns false on a trap or an out-of-bounds record pointer.
bool gw_state_root(GW *g, int fork, uint8_t out[32]);
// keccak(rlp_list(RES_LOGS_PTR..+RES_LOGS_LEN)).
bool gw_logs_hash(GW *g, uint8_t out[32]);
