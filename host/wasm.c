#define _GNU_SOURCE
#include "wasm.h"
#include <errno.h>
#include <stdarg.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static const char *const export_name[GW_EXPORT_COUNT] = {
#define X(name, sig) #name,
    GW_EXPORTS(X)
#undef X
};
static const char *const export_sig[GW_EXPORT_COUNT] = {
#define X(name, sig) sig,
    GW_EXPORTS(X)
#undef X
};

// ---- Engine ----
static wasm_engine_t *engine;
static pthread_once_t engine_once = PTHREAD_ONCE_INIT;

static void make_engine(void) {
  wasm_config_t *c = wasm_config_new();
  if (!c)
    abort();
  wasmtime_config_strategy_set(c, WASMTIME_STRATEGY_CRANELIFT);
  wasmtime_config_cranelift_opt_level_set(c, WASMTIME_OPT_LEVEL_SPEED);
  wasmtime_config_wasm_tail_call_set(c, true);
  wasmtime_config_wasm_simd_set(c, true);
  wasmtime_config_wasm_bulk_memory_set(c, true);
  wasmtime_config_wasm_multi_value_set(c, true);
  wasmtime_config_wasm_wide_arithmetic_set(c, true);
  // The C API validates max_wasm_stack <= async_stack_size even though no
  // async call is ever made; raise the latter so 512 MiB is accepted.
  wasmtime_config_async_stack_size_set(c, (size_t)513 << 20);
  wasmtime_config_max_wasm_stack_set(c, (size_t)512 << 20);
  // The core declares exactly 65536 pages (4 GiB). Reserve the whole 32-bit
  // space up front plus a 2 GiB guard so the memory never moves and Cranelift
  // elides bounds checks for every static offset below 2 GiB.
  wasmtime_config_memory_reservation_set(c, (uint64_t)1 << 32);
  wasmtime_config_memory_guard_size_set(c, (uint64_t)2 << 30);
  wasmtime_config_memory_reservation_for_growth_set(c, 0);
  wasmtime_config_memory_may_move_set(c, false);
  wasmtime_config_parallel_compilation_set(c, true);
  engine = wasm_engine_new_with_config(c);
  if (!engine) {
    fprintf(stderr, "wasmtime: engine configuration rejected\n");
    exit(1);
  }
}

wasm_engine_t *gw_engine(void) {
  pthread_once(&engine_once, make_engine);
  return engine;
}

// ---- Error reporting ----
static void name_print(FILE *f, const wasm_name_t *n) {
  if (!n || !n->size)
    return;
  size_t len = n->size;
  if (n->data[len - 1] == 0)
    len--;
  fprintf(f, "%.*s", (int)len, n->data);
}

// Report and consume an error and/or trap. Fills g->last_error when g given.
static void describe(GW *g, const char *what, wasmtime_error_t *err,
                     wasm_trap_t *trap) {
  wasm_name_t msg = {0};
  wasm_frame_vec_t frames = {0};
  if (err) {
    wasmtime_error_message(err, &msg);
    wasmtime_error_wasm_trace(err, &frames);
  } else if (trap) {
    wasm_trap_message(trap, &msg);
    wasm_trap_trace(trap, &frames);
  }
  size_t len = msg.size;
  if (len && msg.data[len - 1] == 0)
    len--;
  const char *mod = g ? g->name : "-";
  if (g)
    snprintf(g->last_error, sizeof(g->last_error), "%s: %.*s", what, (int)len,
             msg.data ? msg.data : "");
  wasmtime_trap_code_t code;
  if (trap && wasmtime_trap_code(trap, &code))
    fprintf(stderr, "wasm trap in %s() [%s] code=%u: %.*s\n", what, mod,
            (unsigned)code, (int)len, msg.data ? msg.data : "");
  else
    fprintf(stderr, "wasm %s in %s() [%s]: %.*s\n", trap ? "trap" : "error",
            what, mod, (int)len, msg.data ? msg.data : "");
  // Wasmtime's error text usually embeds the backtrace already; print our
  // own frame list only when it does not, capped at 32 frames.
  bool has_trace = msg.data && memmem(msg.data, len, "backtrace", 9);
  size_t shown = has_trace ? 0 : frames.size < 32 ? frames.size : 32;
  if (shown < frames.size && !has_trace)
    fprintf(stderr, "  (%zu frames, showing %zu)\n", frames.size, shown);
  for (size_t i = 0; i < shown; i++) {
    const wasm_frame_t *fr = frames.data[i];
    fprintf(stderr, "  #%zu func[%u] ", i, wasm_frame_func_index(fr));
    name_print(stderr, wasmtime_frame_func_name(fr));
    fprintf(stderr, " @0x%zx\n", wasm_frame_module_offset(fr));
  }
  if (frames.size)
    wasm_frame_vec_delete(&frames);
  if (msg.data)
    wasm_byte_vec_delete(&msg);
  if (err)
    wasmtime_error_delete(err);
  if (trap)
    wasm_trap_delete(trap);
}

// ---- Module cache ----
static pthread_mutex_t cache_lock = PTHREAD_MUTEX_INITIALIZER;
static struct {
  char name[64];
  wasmtime_module_t *module;
} cache[8];
static int ncache;

static bool module_dir(char *out, size_t cap) {
  const char *env = getenv("GUILLOTINE_WASM_DIR");
  if (env && *env) {
    snprintf(out, cap, "%s", env);
    return true;
  }
  char exe[PATH_MAX];
  ssize_t n = readlink("/proc/self/exe", exe, sizeof(exe) - 1);
  if (n <= 0)
    return false;
  exe[n] = 0;
  char *slash = strrchr(exe, '/');
  if (slash)
    *slash = 0;
  snprintf(out, cap, "%s", exe);
  return true;
}

static uint8_t *read_file(const char *path, size_t *len) {
  FILE *f = fopen(path, "rb");
  if (!f)
    return NULL;
  uint8_t *p = NULL;
  if (fseek(f, 0, SEEK_END) == 0) {
    long n = ftell(f);
    if (n >= 0 && fseek(f, 0, SEEK_SET) == 0) {
      p = malloc(n ? (size_t)n : 1);
      if (p && fread(p, 1, (size_t)n, f) != (size_t)n) {
        free(p);
        p = NULL;
      }
      *len = (size_t)n;
    }
  }
  fclose(f);
  return p;
}

static wasmtime_module_t *compile_file(const char *path) {
  size_t len = 0;
  uint8_t *bytes = read_file(path, &len);
  if (!bytes) {
    fprintf(stderr, "%s: %s\n", path, strerror(errno));
    return NULL;
  }
  wasmtime_module_t *m = NULL;
  wasmtime_error_t *err = wasmtime_module_new(gw_engine(), bytes, len, &m);
  free(bytes);
  if (err) {
    describe(NULL, path, err, NULL);
    return NULL;
  }
  return m;
}

static wasmtime_module_t *find_module(const char *name) {
  char dir[PATH_MAX], wasm[PATH_MAX + 80], cwasm[PATH_MAX + 80];
  if (!module_dir(dir, sizeof(dir))) {
    fprintf(stderr, "cannot locate module directory\n");
    return NULL;
  }
  snprintf(wasm, sizeof(wasm), "%s/%s.wasm", dir, name);
  snprintf(cwasm, sizeof(cwasm), "%s/%s.cwasm", dir, name);
  struct stat sw, sc;
  bool has_wasm = !stat(wasm, &sw), has_cwasm = !stat(cwasm, &sc);
  if (has_cwasm && has_wasm && sc.st_mtime < sw.st_mtime) {
    fprintf(stderr, "note: %s is older than %s; compiling the .wasm\n", cwasm,
            wasm);
    has_cwasm = false;
  }
  if (has_cwasm) {
    wasmtime_module_t *m = NULL;
    wasmtime_error_t *err =
        wasmtime_module_deserialize_file(gw_engine(), cwasm, &m);
    if (!err)
      return m;
    describe(NULL, cwasm, err, NULL);
    fprintf(stderr, "note: falling back to %s\n", wasm);
  }
  if (!has_wasm) {
    fprintf(stderr, "module %s not found: neither %s nor %s\n", name, cwasm,
            wasm);
    return NULL;
  }
  return compile_file(wasm);
}

static wasmtime_module_t *get_module(const char *name) {
  pthread_mutex_lock(&cache_lock);
  wasmtime_module_t *m = NULL;
  for (int i = 0; i < ncache; i++)
    if (!strcmp(cache[i].name, name))
      m = cache[i].module;
  if (!m && ncache < (int)(sizeof(cache) / sizeof(cache[0]))) {
    m = find_module(name);
    if (m) {
      snprintf(cache[ncache].name, sizeof(cache[ncache].name), "%s", name);
      cache[ncache++].module = m;
    }
  }
  pthread_mutex_unlock(&cache_lock);
  return m;
}

int gw_aot(const char *in, const char *out) {
  wasmtime_module_t *m = compile_file(in);
  if (!m)
    return 1;
  wasm_byte_vec_t bytes;
  wasmtime_error_t *err = wasmtime_module_serialize(m, &bytes);
  wasmtime_module_delete(m);
  if (err) {
    describe(NULL, "serialize", err, NULL);
    return 1;
  }
  FILE *f = fopen(out, "wb");
  int rc = !f || fwrite(bytes.data, 1, bytes.size, f) != bytes.size;
  if (f && fclose(f))
    rc = 1;
  if (rc)
    perror(out);
  wasm_byte_vec_delete(&bytes);
  return rc;
}

// ---- Function types ----
static wasm_valtype_vec_t valtypes(const char *s, size_t n) {
  wasm_valtype_vec_t v;
  wasm_valtype_vec_new_uninitialized(&v, n);
  for (size_t i = 0; i < n; i++)
    v.data[i] = wasm_valtype_new(s[i] == 'I' ? WASM_I64 : WASM_I32);
  return v;
}

static wasm_functype_t *functype(const char *sig) {
  const char *colon = strchr(sig, ':');
  wasm_valtype_vec_t params = valtypes(sig, (size_t)(colon - sig));
  wasm_valtype_vec_t results = valtypes(colon + 1, strlen(colon + 1));
  return wasm_functype_new(&params, &results);
}

static void sig_of(const wasm_functype_t *ft, char *out, size_t cap) {
  size_t k = 0;
  const wasm_valtype_vec_t *vs[2] = {wasm_functype_params(ft),
                                     wasm_functype_results(ft)};
  for (int j = 0; j < 2; j++) {
    for (size_t i = 0; i < vs[j]->size && k + 2 < cap; i++) {
      wasm_valkind_t kind = wasm_valtype_kind(vs[j]->data[i]);
      out[k++] = kind == WASM_I32 ? 'i' : kind == WASM_I64 ? 'I' : '?';
    }
    if (!j && k + 2 < cap)
      out[k++] = ':';
  }
  out[k] = 0;
}

// ---- Imports ----
static wasm_trap_t *trapf(const char *fmt, ...)
    __attribute__((format(printf, 1, 2)));
static wasm_trap_t *trapf(const char *fmt, ...) {
  char buf[256];
  va_list ap;
  va_start(ap, fmt);
  vsnprintf(buf, sizeof(buf), fmt, ap);
  va_end(ap);
  return wasmtime_trap_new(buf, strlen(buf));
}

// precompile(id, in_ptr, in_len, gas: i64, out_ptr, out_cap) -> i64
static wasm_trap_t *imp_precompile(void *env, wasmtime_caller_t *caller,
                                   wasmtime_val_raw_t *a, size_t n) {
  (void)caller;
  (void)n;
  GW *g = env;
  int32_t id = a[0].i32;
  uint32_t in = (uint32_t)a[1].i32, len = (uint32_t)a[2].i32;
  int64_t gas = a[3].i64;
  uint32_t out = (uint32_t)a[4].i32, cap = (uint32_t)a[5].i32;
  const uint8_t *ip = gw_ptr(g, in, len);
  uint8_t *op = gw_ptr(g, out, cap);
  if (!ip || !op)
    return trapf("host.precompile: buffer out of bounds (in 0x%x+%u, out "
                 "0x%x+%u)",
                 in, len, out, cap);
  if (g->pre_counts && id >= 0 && id <= 256)
    g->pre_counts[id]++;
  int fork = (int)gw_r32(g, ENV_FORK);
  int64_t left = host_precompile(fork, id, ip, len, gas, &g->scratch);
  if (left == -2)
    return trapf("host.precompile: unsupported id %d", id);
  uint32_t outlen = 0;
  if (left >= 0) {
    if (g->scratch.n > cap)
      return trapf("host.precompile: id %d output %zu exceeds out_cap %u", id,
                   g->scratch.n, cap);
    outlen = (uint32_t)g->scratch.n;
    if (outlen)
      memcpy(op, g->scratch.p, outlen);
  }
  gw_w32(g, RES_PRE_LEN, outlen);
  a[0].i64 = left;
  return NULL;
}

// trace_step(pc, op, gas: i64, cost, depth, stack, n, t0..t3: i64, msize,
//            refund: i64)
static wasm_trap_t *imp_trace_step(void *env, wasmtime_caller_t *caller,
                                   wasmtime_val_raw_t *a, size_t n) {
  (void)caller;
  (void)n;
  GW *g = env;
  uint32_t words = (uint32_t)a[6].i32, stack = (uint32_t)a[5].i32;
  const uint8_t *sp = NULL;
  if (words > 1) {
    sp = gw_ptr(g, stack, (uint64_t)(words - 1) * 32);
    if (!sp || words > 1025)
      return trapf("host.trace_step: bad stack 0x%x n=%u", stack, words);
  }
  uint64_t top[4] = {(uint64_t)a[7].i64, (uint64_t)a[8].i64,
                     (uint64_t)a[9].i64, (uint64_t)a[10].i64};
  if (g->hooks.step)
    g->hooks.step(g->hooks.ctx, (uint32_t)a[0].i32, (uint32_t)a[1].i32,
                  a[2].i64, a[3].i32, a[4].i32, sp, words, top,
                  (uint32_t)a[11].i32, a[12].i64);
  return NULL;
}

static wasm_trap_t *imp_prof(void *env, wasmtime_caller_t *caller,
                             wasmtime_val_raw_t *a, size_t n) {
  (void)caller;
  (void)n;
  GW *g = env;
  if (g->hooks.prof)
    g->hooks.prof(g->hooks.ctx, a[0].i32, a[1].i32);
  return NULL;
}

static bool define(GW *g, const char *name, const char *sig,
                   wasmtime_func_unchecked_callback_t cb) {
  wasm_functype_t *ft = functype(sig);
  wasmtime_error_t *err = wasmtime_linker_define_func_unchecked(
      g->linker, "host", 4, name, strlen(name), ft, cb, g, NULL);
  wasm_functype_delete(ft);
  if (err) {
    describe(g, name, err, NULL);
    return false;
  }
  return true;
}

// ---- Instances ----
static bool instantiate(GW *g, bool warn) {
  g->store = wasmtime_store_new(gw_engine(), g, NULL);
  g->cx = wasmtime_store_context(g->store);
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *err =
      wasmtime_linker_instantiate(g->linker, g->cx, g->module, &g->inst, &trap);
  if (err || trap) {
    describe(g, "instantiate", err, trap);
    return false;
  }
  wasmtime_extern_t item;
  if (!wasmtime_instance_export_get(g->cx, &g->inst, "memory", 6, &item) ||
      item.kind != WASMTIME_EXTERN_MEMORY) {
    fprintf(stderr, "%s: no exported memory \"memory\"\n", g->name);
    return false;
  }
  g->mem = item.of.memory;
  g->base = wasmtime_memory_data(g->cx, &g->mem);
  g->size = wasmtime_memory_data_size(g->cx, &g->mem);
  if (g->size < (uint64_t)IO_BASE + IO_SIZE) {
    fprintf(stderr, "%s: memory is %llu bytes; the ABI needs at least 0x%x\n",
            g->name, (unsigned long long)g->size, IO_BASE + IO_SIZE);
    return false;
  }
  for (int i = 0; i < GW_EXPORT_COUNT; i++) {
    const char *nm = export_name[i];
    g->has[i] = false;
    if (!wasmtime_instance_export_get(g->cx, &g->inst, nm, strlen(nm), &item)) {
      if (warn)
        fprintf(stderr, "warning: %s lacks export %s\n", g->name, nm);
      continue;
    }
    if (item.kind != WASMTIME_EXTERN_FUNC) {
      fprintf(stderr, "%s: export %s is not a function\n", g->name, nm);
      return false;
    }
    wasm_functype_t *ft = wasmtime_func_type(g->cx, &item.of.func);
    char sig[64];
    sig_of(ft, sig, sizeof(sig));
    wasm_functype_delete(ft);
    if (strcmp(sig, export_sig[i])) {
      fprintf(stderr, "%s: export %s has type %s, the ABI says %s\n", g->name,
              nm, sig, export_sig[i]);
      return false;
    }
    g->fn[i] = item.of.func;
    g->has[i] = true;
  }
  return true;
}

GW *gw_open(const char *name) {
  GW *g = calloc(1, sizeof(GW));
  if (!g)
    abort();
  snprintf(g->name, sizeof(g->name), "%s", name);
  g->module = get_module(name);
  if (!g->module) {
    free(g);
    return NULL;
  }
  g->linker = wasmtime_linker_new(gw_engine());
  if (!define(g, "precompile", "iiiIii:I", imp_precompile) ||
      !define(g, "trace_step", "iiIiiiiIIIIiI:", imp_trace_step) ||
      !define(g, "prof", "ii:", imp_prof) || !instantiate(g, true)) {
    gw_close(g);
    return NULL;
  }
  return g;
}

bool gw_rebuild(GW *g) {
  if (g->store)
    wasmtime_store_delete(g->store);
  g->store = NULL;
  g->cx = NULL;
  g->base = NULL;
  g->size = 0;
  return instantiate(g, false);
}

void gw_close(GW *g) {
  if (!g)
    return;
  if (g->store)
    wasmtime_store_delete(g->store);
  if (g->linker)
    wasmtime_linker_delete(g->linker);
  buf_free(&g->scratch);
  free(g);
}

static bool failed_call(GW *g, const char *what, wasmtime_error_t *err,
                        wasm_trap_t *trap) {
  describe(g, what, err, trap);
  g->traps++;
  if (!gw_rebuild(g)) {
    fprintf(stderr, "fatal: cannot rebuild %s after a trap\n", g->name);
    exit(1);
  }
  return false;
}

bool gw_call_export(GW *g, int which, wasmtime_val_raw_t *io, size_t n) {
  wasmtime_val_raw_t dummy[1];
  if (__builtin_expect(!g->has[which], 0)) {
    snprintf(g->last_error, sizeof(g->last_error), "missing export %s",
             export_name[which]);
    fprintf(stderr, "%s: missing export %s\n", g->name, export_name[which]);
    return false;
  }
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *err = wasmtime_func_call_unchecked(
      g->cx, &g->fn[which], io ? io : dummy, io ? n : 0, &trap);
  if (__builtin_expect(err || trap, 0))
    return failed_call(g, export_name[which], err, trap);
  return true;
}

bool gw_call_named(GW *g, const char *name, wasmtime_val_raw_t *io, size_t n) {
  wasmtime_extern_t item;
  if (!wasmtime_instance_export_get(g->cx, &g->inst, name, strlen(name),
                                    &item) ||
      item.kind != WASMTIME_EXTERN_FUNC) {
    snprintf(g->last_error, sizeof(g->last_error), "missing export %s", name);
    return false;
  }
  wasmtime_val_raw_t dummy[1];
  wasm_trap_t *trap = NULL;
  wasmtime_error_t *err = wasmtime_func_call_unchecked(
      g->cx, &item.of.func, io ? io : dummy, io ? n : 0, &trap);
  if (err || trap)
    return failed_call(g, name, err, trap);
  return true;
}

// ---- Memory helpers ----
bool gw_write(GW *g, uint32_t off, const void *src, size_t len) {
  uint8_t *p = gw_ptr(g, off, len);
  if (!p)
    return false;
  if (len)
    memcpy(p, src, len);
  return true;
}
bool gw_read(GW *g, uint32_t off, void *dst, size_t len) {
  uint8_t *p = gw_ptr(g, off, len);
  if (!p)
    return false;
  if (len)
    memcpy(dst, p, len);
  return true;
}
bool gw_zero(GW *g, uint32_t off, size_t len) {
  uint8_t *p = gw_ptr(g, off, len);
  if (!p)
    return false;
  memset(p, 0, len);
  return true;
}
static uint8_t *must(GW *g, uint32_t off, size_t len) {
  uint8_t *p = gw_ptr(g, off, len);
  if (!p) {
    fprintf(stderr, "host bug: access 0x%x+%zu outside linear memory\n", off,
            len);
    abort();
  }
  return p;
}
void gw_w32(GW *g, uint32_t off, uint32_t v) { memcpy(must(g, off, 4), &v, 4); }
void gw_w64(GW *g, uint32_t off, uint64_t v) { memcpy(must(g, off, 8), &v, 8); }
uint32_t gw_r32(GW *g, uint32_t off) {
  uint32_t v;
  memcpy(&v, must(g, off, 4), 4);
  return v;
}
uint64_t gw_r64(GW *g, uint32_t off) {
  uint64_t v;
  memcpy(&v, must(g, off, 8), 8);
  return v;
}
void gw_wu256(GW *g, uint32_t off, u256 v) { u256_store_le(must(g, off, 32), v); }
u256 gw_ru256(GW *g, uint32_t off) { return u256_load_le(must(g, off, 32)); }

// ---- Threads ----
int gw_thread_create(pthread_t *t, void *(*fn)(void *), void *arg) {
  pthread_attr_t attr;
  if (pthread_attr_init(&attr))
    return -1;
  int rc = pthread_attr_setstacksize(&attr, (size_t)1 << 30);
  if (!rc)
    rc = pthread_create(t, &attr, fn, arg);
  pthread_attr_destroy(&attr);
  return rc;
}

void *gw_run_big_stack(void *(*fn)(void *), void *arg) {
  pthread_t t;
  void *ret = NULL;
  if (gw_thread_create(&t, fn, arg) || pthread_join(t, &ret)) {
    fprintf(stderr, "cannot start a 1 GiB-stack thread\n");
    exit(1);
  }
  return ret;
}
