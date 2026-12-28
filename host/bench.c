// guillotine-wasm-bench: time one workload message call in the wasm core.
// Only bench_call() runs inside the timed region. Tracing uses a separate,
// instrumented module (guillotine_trace), so the timed loop never branches
// on tracing.
#define _GNU_SOURCE
#include "json.h"
#include "names.h"
#include <errno.h>
#include <inttypes.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>

static uint64_t now(void) {
  struct timespec t;
  if (clock_gettime(CLOCK_MONOTONIC, &t))
    abort();
  return (uint64_t)t.tv_sec * 1000000000ULL + (uint64_t)t.tv_nsec;
}
static int cmp_u64(const void *a, const void *b) {
  uint64_t x = *(const uint64_t *)a, y = *(const uint64_t *)b;
  return (x > y) - (x < y);
}

// Untimed runs before the first warm sample, the first of which is the
// reference result (guillotine-c: one reference run plus HOT_VISITS = 3).
enum { PRIME_RUNS = 4 };

typedef struct {
  char *name; // JSON-encoded workload name
  int fork;
  u256 caller, to, value, gas_price, nonce, chain, time, number, gaslimit,
      coinbase, basefee, prevrandao;
  int64_t limit;
  Buf input, al;
  uint32_t al_count;
  PreAcct *accts;
  size_t naccts;
} Workload;

typedef struct {
  int status;
  int64_t gas_used;
  Buf out;
} Res;

// Return a schema diagnostic on failure. The caller owns even partial results.
static const char *parse_workload(J *root, Workload *w) {
  bool bad = false;
  J *tx = get(root, "tx"), *b = get(root, "block"), *accts = get(root, "accounts");
  const char *fork = str(get(root, "hardfork"));
  if (!str(get(root, "name")))
    return "expected a string in name";
  if (!yyjson_is_obj(tx))
    return "expected an object in tx";
  if (!yyjson_is_obj(b))
    return "expected an object in block";
  if (!yyjson_is_arr(accts))
    return "expected an array in accounts";
  if (fork && !strcmp(fork, "CANCUN"))
    w->fork = Cancun;
  else if (fork && !strcmp(fork, "PRAGUE"))
    w->fork = Prague;
  else if (fork && !strcmp(fork, "OSAKA"))
    w->fork = Osaka;
  else
    return "expected CANCUN, PRAGUE or OSAKA in hardfork";
  if (!str(get(tx, "to")) || strlen(str(get(tx, "to"))) < 3)
    return "expected a destination address in tx.to";
  w->name = yyjson_val_write(get(root, "name"), 0, NULL);
  if (!w->name)
    return "could not encode name";
  w->caller = JNUM(tx, "caller", &bad);
  w->to = JNUM(tx, "to", &bad);
  w->value = JNUM(tx, "value", &bad);
  w->gas_price = JNUM(tx, "gas_price", &bad);
  w->nonce = JNUM(tx, "nonce", &bad);
  if (bad)
    return "invalid tx caller, to, value, gas_price or nonce";
  u256 limit = JNUM(tx, "gas_limit", &bad);
  if (bad || !u256_fits64(limit) || limit.w[0] > INT64_MAX)
    return "expected tx.gas_limit between 0 and 9223372036854775807";
  w->limit = (int64_t)limit.w[0];
  w->chain = JNUM(b, "chain_id", &bad);
  w->time = JNUM(b, "timestamp", &bad);
  w->number = JNUM(b, "number", &bad);
  w->gaslimit = JNUM(b, "gas_limit", &bad);
  w->coinbase = JNUM(b, "coinbase", &bad);
  w->basefee = JNUM(b, "basefee", &bad);
  w->prevrandao = JNUM(b, "prevrandao", &bad);
  if (bad)
    return "invalid numeric field in block";
  if (!jbytes(str(get(tx, "input")), &w->input))
    return "expected hex data in tx.input";
  J *list = get(tx, "access_list");
  w->al_count = yyjson_is_arr(list) ? encode_access_list(list, &w->al, &bad) : 0;
  if (bad)
    return "invalid tx.access_list";
  w->accts = calloc(countof(accts) + 1, sizeof(PreAcct));
  if (!w->accts)
    abort();
  EACH(accts, i, v) {
    if (!decode_account(&w->accts[w->naccts++], JNUM(v, "address", &bad), v) || bad)
      return "invalid entry in accounts";
  }
  return NULL;
}

static void put_env(GW *g, const Workload *w, int trace_mode) {
  gw_zero(g, ENV_BASE, TX_BASE - ENV_BASE);
  gw_wu256(g, ENV_ORIGIN, w->caller);
  gw_wu256(g, ENV_GASPRICE, w->gas_price);
  gw_wu256(g, ENV_COINBASE, w->coinbase);
  gw_wu256(g, ENV_TIMESTAMP, w->time);
  gw_wu256(g, ENV_NUMBER, w->number);
  gw_wu256(g, ENV_PREVRANDAO, w->prevrandao);
  gw_wu256(g, ENV_GASLIMIT, w->gaslimit);
  gw_wu256(g, ENV_CHAINID, w->chain);
  gw_wu256(g, ENV_BASEFEE, w->basefee);
  gw_wu256(g, ENV_BLOBBASEFEE, u256_u64(1)); // as guillotine-c bench
  gw_w32(g, ENV_FORK, (uint32_t)w->fork);
  // Step traces (1) and the raw op census (3) must see every logical opcode,
  // so they run Tier 0 only, as guillotine-c's instrumented passes do.
  gw_w32(g, ENV_TIER_MODE, trace_mode == 1 || trace_mode == 3 ? 1 : 0);
  gw_w32(g, ENV_BLOCKHASH_MODE, 0);
  gw_w32(g, ENV_TRACE_MODE, (uint32_t)trace_mode);
}

static bool put_tx(GW *g, const Workload *w) {
  gw_zero(g, TX_BASE, RES_BASE - TX_BASE);
  gw_w32(g, TX_TYPE, w->al_count ? 1 : 0);
  gw_w32(g, TX_FLAGS, 0);
  gw_wu256(g, TX_GAS_LIMIT, u256_u64((uint64_t)w->limit));
  gw_wu256(g, TX_NONCE, w->nonce);
  gw_wu256(g, TX_TO, w->to);
  gw_wu256(g, TX_VALUE, w->value);
  gw_wu256(g, TX_MAX_FEE, w->gas_price);
  gw_wu256(g, TX_TIP, w->gas_price);
  gw_wu256(g, TX_CHAIN_ID, w->chain);
  gw_wu256(g, TX_SENDER, w->caller);
  uint32_t data = IO_TX, list = (IO_TX + (uint32_t)w->input.n + 7) & ~7u;
  if (w->input.n + w->al.n + 8 > IO_TX_SIZE ||
      !gw_write(g, data, w->input.p, w->input.n) ||
      !gw_write(g, list, w->al.p, w->al.n))
    return false;
  gw_w32(g, TX_DATA_PTR, data);
  gw_w32(g, TX_DATA_LEN, (uint32_t)w->input.n);
  gw_w32(g, TX_AL_PTR, list);
  gw_w32(g, TX_AL_COUNT, w->al_count);
  return true;
}

// One execution. fresh: init() first (cold); else world_reset() (warm).
// *dt receives the bench_call() time only.
static bool run_once(GW *g, const Workload *w, bool fresh, int trace_mode,
                     Res *r, uint64_t *dt) {
  put_env(g, w, trace_mode);
  if (fresh ? !gw_init(g) : !gw_world_reset(g))
    return false;
  put_env(g, w, trace_mode);
  int64_t gas;
  if (!load_accounts(g, w->accts, w->naccts) || !put_tx(g, w) ||
      !gw_bench_prepare(g, &gas))
    return false;
  gw_zero(g, RES_BASE, 0x100);
  r->out.n = 0;
  if (gas < 0) {
    r->status = 0;
    r->gas_used = w->limit;
    *dt = 0;
    return true;
  }
  uint64_t start = now();
  bool ok = gw_bench_call(g, gas);
  *dt = now() - start;
  if (!ok)
    return false;
  r->status = (int)gw_r32(g, RES_STATUS);
  r->gas_used = (int64_t)gw_r64(g, RES_GAS_USED);
  uint32_t p = gw_r32(g, RES_OUT_PTR), n = gw_r32(g, RES_OUT_LEN);
  const uint8_t *o = gw_ptr(g, p, n);
  if (!o) {
    fprintf(stderr, "result output 0x%x+%u out of bounds\n", p, n);
    return false;
  }
  buf_put(&r->out, o, n);
  return true;
}

static bool same(const Res *a, const Res *b) {
  return a->status == b->status && a->gas_used == b->gas_used &&
         a->out.n == b->out.n && (!a->out.n || !memcmp(a->out.p, b->out.p, a->out.n));
}

static void put_hex(FILE *f, const Buf *b) {
  fputs("0x", f);
  for (size_t i = 0; i < b->n; i++)
    fprintf(f, "%02x", b->p[i]);
}

// Prime an instance for warm sampling: init() plus PRIME_RUNS untimed runs.
// The first run is the reference. After it, bench_prime() gives every contract
// the transaction ran an (empty) schedule, as a node that has seen the code
// before would have; the remaining runs bring the regions the transaction
// executes past the compile threshold.
static bool prime(GW *g, const Workload *w, bool cold, int trace_mode,
                  Res *ref) {
  uint64_t dt;
  if (!run_once(g, w, true, trace_mode, ref, &dt))
    return false;
  if (!cold && !gw_bench_prime(g))
    return false;
  Res tmp = {0};
  bool ok = true;
  for (int i = 1; ok && !cold && i < PRIME_RUNS; i++)
    ok = run_once(g, w, false, trace_mode, &tmp, &dt);
  buf_free(&tmp.out);
  return ok;
}

// ---- --trace (EIP-3155 NDJSON) ----
typedef struct {
  FILE *f;
  uint64_t steps;
} Steps;

static void on_step(void *ctx, uint32_t pc, uint32_t op, int64_t gas,
                    int32_t cost, int32_t depth, const uint8_t *stack,
                    uint32_t n, const uint64_t top[4], uint32_t msize,
                    int64_t refund) {
  Steps *t = ctx;
  FILE *f = t->f;
  fprintf(f,
          "{\"step\":%" PRIu64 ",\"pc\":%" PRIu32 ",\"op\":%" PRIu32
          ",\"opName\":\"%s\",\"gas\":%" PRId64 ",\"gasCost\":%" PRId32
          ",\"depth\":%" PRId32 ",\"stack\":[",
          t->steps++, pc, op, op_name(op), gas, cost, depth + 1);
  char hex[67];
  for (uint32_t i = 0; i < n; i++) {
    u256 v;
    if (i + 1 == n)
      memcpy(v.w, top, 32);
    else
      v = u256_load_le(stack + 32 * (size_t)i);
    u256_to_hex(v, hex);
    fprintf(f, "%s\"%s\"", i ? "," : "", hex);
  }
  fprintf(f, "],\"memSize\":%" PRIu32 ",\"refund\":%" PRId64 ",\"tier\":0}\n",
          msize, refund);
}

// ---- --trace-profile ----
enum { FRAME_MAX = 1100 };
typedef struct {
  int on; // 0 off, 2 dispatch-profile pass, 3 raw pass (as ENV_TRACE_MODE)
  bool in_tier1[FRAME_MAX]; // per call frame; index 0 = outside any frame
  uint32_t depth;
  uint32_t recent, compiling;
  uint64_t compile_start;
  uint64_t total, dispatches, tier0, promotions, blocks, compile_ns, proofs;
  uint64_t ops[256], handlers[H_COUNT], pre[257];
  uint64_t *triples;
  uint32_t *keys;
  unsigned used, capacity;
} Prof;

static void record_op(Prof *p, unsigned op) {
  p->ops[op]++;
  p->recent = ((p->recent << 8) | op) & 0xffffff;
  if (p->total++ >= 2 && !p->triples[p->recent]++) {
    if (p->used == p->capacity) {
      p->capacity = p->capacity ? p->capacity * 2 : 256;
      p->keys = realloc(p->keys, p->capacity * sizeof(*p->keys));
      if (!p->keys)
        abort();
    }
    p->keys[p->used++] = p->recent;
  }
}

static void on_prof(void *ctx, int32_t kind, int32_t id) {
  Prof *p = ctx;
  // The raw pass contributes only logical opcodes; the dispatch pass
  // everything else. Each event is then counted exactly once.
  if (!p->on || (p->on == 3) != (kind == 0))
    return;
  switch (kind) {
  case 0: // logical opcode (raw pass)
    record_op(p, (unsigned)id & 255);
    break;
  case 1: // scheduled dispatch of handler id (incl. BEGIN and FALL items)
    p->dispatches++;
    if (id >= 0 && id < H_COUNT)
      p->handlers[id]++;
    // A frame's first scheduled dispatch, or one after a Tier 0 op in the
    // same frame, is a promotion (guillotine-c in_tier1 rule).
    if (!p->in_tier1[p->depth]) {
      p->promotions++;
      p->in_tier1[p->depth] = true;
    }
    break;
  case 2: // Tier 0 opcode dispatch
    p->dispatches++;
    p->tier0++;
    p->in_tier1[p->depth] = false;
    break;
  case 3: // superseded by the frame-stack rule above
    break;
  case 4:
    p->blocks++;
    break;
  case 5:
    p->proofs++;
    break;
  case 6:
    if (!p->compiling++)
      p->compile_start = now();
    break;
  case 7:
    if (p->compiling && !--p->compiling)
      p->compile_ns += now() - p->compile_start;
    break;
  case 8: // frame enter
    if (p->depth + 1 < FRAME_MAX)
      p->depth++;
    p->in_tier1[p->depth] = false;
    break;
  case 9: // frame exit
    if (p->depth)
      p->depth--;
    break;
  case 10: // precompile call (all ids, including 3 and 4 run in wasm)
    if (id >= 0 && id <= 256)
      p->pre[id]++;
    break;
  default:
    break;
  }
}

enum { RANK_OPS, RANK_FUSIONS, RANK_TRIGRAMS };
static void ranking(FILE *f, Prof *p, int kind) {
  enum { LIMIT = 20 };
  const uint64_t *counts = kind == RANK_OPS       ? p->ops
                           : kind == RANK_FUSIONS ? p->handlers
                                                  : p->triples;
  unsigned top[LIMIT], used = 0;
  unsigned size = kind == RANK_OPS       ? 256
                  : kind == RANK_FUSIONS ? H_COUNT
                                         : p->used;
  for (unsigned k = 0; k < size; k++) {
    unsigned i = kind == RANK_TRIGRAMS ? p->keys[k] : k;
    if (!counts[i] || (kind == RANK_FUSIONS && !fusion_name[i]))
      continue;
    unsigned j = used;
    while (j && counts[top[j - 1]] < counts[i]) {
      if (j < LIMIT)
        top[j] = top[j - 1];
      j--;
    }
    if (j < LIMIT)
      top[j] = i;
    if (used < LIMIT)
      used++;
  }
  fputc('[', f);
  for (unsigned j = 0; j < used; j++) {
    unsigned i = top[j];
    fprintf(f, "%s[\"", j ? "," : "");
    if (kind == RANK_OPS)
      fputs(op_name(i), f);
    else if (kind == RANK_FUSIONS)
      fputs(fusion_name[i], f);
    else
      fprintf(f, "%s,%s,%s", op_name((i >> 16) & 255), op_name((i >> 8) & 255),
              op_name(i & 255));
    fprintf(f, "\",%" PRIu64 "]", counts[i]);
  }
  fputc(']', f);
}

static void head(FILE *f, const Workload *w, const Res *r) {
  fprintf(f,
          "\"engine\":\"guillotine-wasm\",\"workload\":%s,\"success\":%s,"
          "\"gas_used\":%" PRId64 ",\"output_hex\":\"",
          w->name, r->status == 1 ? "true" : "false", r->gas_used);
  put_hex(f, &r->out);
  fputc('"', f);
}

static int run_trace(FILE *out, const Workload *w) {
  GW *t = gw_open("guillotine_trace");
  if (!t)
    return 1;
  Steps steps = {out, 0};
  t->hooks = (GwHooks){.step = on_step, .ctx = &steps};
  Res r = {0};
  uint64_t dt;
  int rc = 0;
  if (!run_once(t, w, true, 1, &r, &dt))
    rc = 1;
  else {
    fputs("{\"summary\":true,", out);
    head(out, w, &r);
    fprintf(out, ",\"steps\":%" PRIu64 "}\n", steps.steps);
  }
  buf_free(&r.out);
  gw_close(t);
  return rc;
}

static int run_profile(FILE *out, const Workload *w, const char *mode,
                       bool cold) {
  // 1. Real speed with the normal module, primed like a bench sample.
  GW *g = gw_open("guillotine");
  if (!g)
    return 1;
  Res timed = {0}, ref = {0}, prof_r = {0}, raw_r = {0};
  uint64_t wall = 0;
  int rc = 0;
  bool ran = false;
  if (!(cold ? run_once(g, w, true, 0, &timed, &wall)
             : prime(g, w, false, 0, &ref) &&
                   run_once(g, w, false, 0, &timed, &wall)))
    rc = 1;
  gw_close(g);
  // 2. Dispatch profile with the trace module, primed identically.
  Prof *p = calloc(1, sizeof(Prof));
  if (!p || !(p->triples = calloc((size_t)1 << 24, sizeof(uint64_t))))
    abort();
  GW *t = rc ? NULL : gw_open("guillotine_trace");
  if (!t)
    rc = 1;
  uint64_t dt;
  if (!rc) {
    t->hooks = (GwHooks){.prof = on_prof, .ctx = p};
    if (!cold && !prime(t, w, false, 2, &ref))
      rc = 1;
    p->on = 2;
    if (!rc && !run_once(t, w, cold, 2, &prof_r, &dt))
      rc = 1;
    // 3. Raw pass: every logical opcode, cold.
    p->on = 3;
    p->depth = 0;
    if (!rc && !run_once(t, w, true, 3, &raw_r, &dt))
      rc = 1;
    p->on = 0;
    ran = !rc;
    if (ran && (!same(&raw_r, &prof_r) || !same(&timed, &prof_r))) {
      fprintf(stderr, "inconsistent profile execution\n");
      rc = 1;
    }
  }
  if (ran) {
    fprintf(out, "{\"schema_version\":1,\"mode\":\"%s\",", mode);
    head(out, w, &prof_r);
#define FIELD(k, v) fprintf(out, ",\"" #k "\":%" PRIu64, (uint64_t)(v))
    FIELD(wall_ns, wall);
    FIELD(total_evm_ops, p->total);
    FIELD(total_dispatches, p->dispatches);
    FIELD(tier0_ops, p->tier0);
    FIELD(tier1_ops, p->total > p->tier0 ? p->total - p->tier0 : 0);
    FIELD(tier_promotions, p->promotions);
    FIELD(blocks_compiled, p->blocks);
    FIELD(compile_ns, p->compile_ns);
    FIELD(jumpdest_proofs, p->proofs);
    uint64_t *o = p->ops;
    FIELD(sload_count, o[0x54]);
    FIELD(sstore_count, o[0x55]);
    FIELD(tload_count, o[0x5c]);
    FIELD(tstore_count, o[0x5d]);
    FIELD(keccak_count, o[0x20]);
    FIELD(call_count, o[0xf1] + o[0xf2] + o[0xf4] + o[0xfa]);
    FIELD(create_count, o[0xf0] + o[0xf5]);
    FIELD(log_count, o[0xa0] + o[0xa1] + o[0xa2] + o[0xa3] + o[0xa4]);
#undef FIELD
    fputs(",\"precompile_calls\":{", out);
    for (int i = 1; i <= 256; i++)
      if (i <= 17 || i == 256)
        fprintf(out, "%s\"0x%02x\":%" PRIu64, i == 1 ? "" : ",", i, p->pre[i]);
    fputs("},\"top_opcodes\":", out);
    ranking(out, p, RANK_OPS);
    fputs(",\"top_fusions\":", out);
    ranking(out, p, RANK_FUSIONS);
    fputs(",\"top_trigrams\":", out);
    ranking(out, p, RANK_TRIGRAMS);
    fputs("}\n", out);
  }
  gw_close(t);
  free(p->keys);
  free(p->triples);
  free(p);
  buf_free(&timed.out);
  buf_free(&ref.out);
  buf_free(&prof_r.out);
  buf_free(&raw_r.out);
  return rc;
}

typedef struct {
  const Workload *w;
  const char *mode, *destination;
  bool cold, profile;
  long min, max, warm, target;
  int rc;
} Job;

static int bench(const Job *j) {
  const Workload *w = j->w;
  GW *g = gw_open("guillotine");
  if (!g)
    return 1;
  Res ref = {0}, r = {0};
  if (!prime(g, w, j->cold, 0, &ref)) {
    fprintf(stderr, "reference run failed\n");
    return 1;
  }
  uint64_t *samples = calloc((size_t)j->max, sizeof(*samples));
  if (!samples)
    abort();
  long n = 0;
  uint64_t total = 0;
  for (long i = -j->warm; i < j->max; i++) {
    uint64_t dt;
    if (!run_once(g, w, j->cold, 0, &r, &dt) || !same(&r, &ref)) {
      fprintf(stderr, "inconsistent execution\n");
      return 1;
    }
    if (i >= 0) {
      samples[n++] = dt;
      total += dt;
      if (n >= j->min && total >= (uint64_t)j->target * 1000000)
        break;
    }
  }
  qsort(samples, (size_t)n, sizeof(*samples), cmp_u64);
  printf("{\"status\":\"ok\",\"engine\":\"guillotine-wasm\",\"mode\":\"%s\","
         "\"workload\":%s,\"success\":%s,\"gas_used\":%lld,\"output_hex\":\"",
         j->mode, w->name, ref.status == 1 ? "true" : "false",
         (long long)ref.gas_used);
  put_hex(stdout, &ref.out);
  printf("\",\"median_ns\":%.1f,\"mean_ns\":%.2f,\"p95_ns\":%llu,\"samples\":%"
         "ld}\n",
         (samples[n / 2] + samples[(n - 1) / 2]) / 2.0, (double)total / n,
         (unsigned long long)samples[(95 * n - 1) / 100], n);
  free(samples);
  buf_free(&ref.out);
  buf_free(&r.out);
  gw_close(g);
  return 0;
}

static void *job_main(void *arg) {
  Job *j = arg;
  if (j->destination) {
    FILE *out = !strcmp(j->destination, "-") ? stdout
                                              : fopen(j->destination, "w");
    if (!out) {
      perror(j->destination);
      j->rc = 1;
      return NULL;
    }
    static char big[1 << 20];
    setvbuf(out, big, _IOFBF, sizeof(big));
    j->rc = j->profile ? run_profile(out, j->w, j->mode, j->cold)
                       : run_trace(out, j->w);
    if (fflush(out) || ferror(out))
      j->rc = 1;
    if (out != stdout && fclose(out))
      j->rc = 1;
    return NULL;
  }
  j->rc = bench(j);
  return NULL;
}

int main(int argc, char **argv) {
  if (argc == 4 && !strcmp(argv[1], "--aot"))
    return gw_aot(argv[2], argv[3]);
  Job j = {.mode = "warm", .min = 15, .max = 200, .warm = 20, .target = 1500};
  const char *path = NULL;
  for (int i = 1; i < argc; i += 2) {
    if (i + 1 >= argc)
      return 2;
    char *k = argv[i], *v = argv[i + 1];
    if (!strcmp(k, "--workload"))
      path = v;
    else if (!strcmp(k, "--trace") || !strcmp(k, "--trace-profile")) {
      if (j.destination)
        return 2;
      j.destination = v;
      j.profile = !strcmp(k, "--trace-profile");
    } else if (!strcmp(k, "--engine")) {
      if (strcmp(v, "guillotine-wasm"))
        return 2;
    } else if (!strcmp(k, "--mode"))
      j.mode = v;
    else {
      char *end;
      errno = 0;
      long x = strtol(v, &end, 10);
      if (errno || *end || end == v || x < 0 || x > 10000000)
        return 2;
      if (!strcmp(k, "--warmup"))
        j.warm = x;
      else if (!strcmp(k, "--min-samples"))
        j.min = x;
      else if (!strcmp(k, "--max-samples"))
        j.max = x;
      else if (!strcmp(k, "--target-ms"))
        j.target = x;
      else
        return 2;
    }
  }
  j.cold = !strcmp(j.mode, "cold");
  if (!path || (!j.cold && strcmp(j.mode, "warm")) || j.min < 1 ||
      j.max < j.min)
    return 2;
  yyjson_read_err err;
  yyjson_doc *doc = yyjson_read_file(path, 0, NULL, &err);
  if (!doc) {
    if (err.code == YYJSON_READ_ERROR_FILE_OPEN)
      fprintf(stderr, "Cannot open workload '%s' (%s)\n", path, err.msg);
    else if (err.code == YYJSON_READ_ERROR_FILE_READ)
      fprintf(stderr, "Cannot read workload '%s' (%s)\n", path, err.msg);
    else
      fprintf(stderr, "Invalid JSON in workload '%s' at byte %zu (%s)\n",
              path, err.pos, err.msg);
    return 2;
  }
  Workload w = {0};
  const char *problem = parse_workload(yyjson_doc_get_root(doc), &w);
  if (problem) {
    fprintf(stderr, "Invalid workload schema in '%s' (%s)\n", path, problem);
    j.rc = 2;
  } else {
    j.w = &w;
    gw_run_big_stack(job_main, &j);
  }
  for (size_t i = 0; i < w.naccts; i++)
    free_account(&w.accts[i]);
  free(w.accts);
  buf_free(&w.input);
  buf_free(&w.al);
  free(w.name);
  yyjson_doc_free(doc);
  return j.rc;
}
