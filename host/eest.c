// guillotine-wasm-eest: run EEST state-test fixtures against the wasm core.
// The host loads fixtures, checks transaction signatures and recovers
// EIP-7702 authorities; tx_run() in wasm validates and executes; the host
// then compares the error string, the state root and the logs hash.
#define _GNU_SOURCE
#include "json.h"
#include <ftw.h>
#include <pthread.h>
#include <stdatomic.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *forks[] = {
    "Frontier",          "Homestead", "TangerineWhistle", "SpuriousDragon",
    "Byzantium",         "Constantinople", "ConstantinopleFix", "Istanbul",
    "Berlin",            "London",    "Paris",            "Shanghai",
    "Cancun",            "Prague",    "Osaka"};

#define TX_ERRORS(X)                                                           \
  X(TYPE_4_TX_PRE_FORK)                                                        \
  X(TYPE_3_TX_PRE_FORK)                                                        \
  X(TYPE_2_TX_PRE_FORK)                                                        \
  X(TYPE_1_TX_PRE_FORK)                                                        \
  X(INVALID_CHAINID)                                                           \
  X(INVALID_SIGNATURE_VRS)                                                     \
  X(TYPE_4_TX_CONTRACT_CREATION)                                               \
  X(TYPE_4_EMPTY_AUTHORIZATION_LIST)                                           \
  X(TYPE_3_TX_CONTRACT_CREATION)                                               \
  X(GAS_LIMIT_EXCEEDS_MAXIMUM)                                                 \
  X(GAS_ALLOWANCE_EXCEEDED)                                                    \
  X(SENDER_NOT_EOA)                                                            \
  X(NONCE_MISMATCH_TOO_HIGH)                                                   \
  X(NONCE_MISMATCH_TOO_LOW)                                                    \
  X(NONCE_IS_MAX)                                                              \
  X(INITCODE_SIZE_EXCEEDED)                                                    \
  X(PRIORITY_GREATER_THAN_MAX_FEE_PER_GAS)                                     \
  X(INSUFFICIENT_MAX_FEE_PER_GAS)                                              \
  X(TYPE_3_TX_ZERO_BLOBS)                                                      \
  X(TYPE_3_TX_BLOB_COUNT_EXCEEDED)                                             \
  X(INSUFFICIENT_MAX_FEE_PER_BLOB_GAS)                                         \
  X(TYPE_3_TX_INVALID_BLOB_VERSIONED_HASH)                                     \
  X(INTRINSIC_GAS_TOO_LOW)                                                     \
  X(INTRINSIC_GAS_BELOW_FLOOR_GAS_COST)                                        \
  X(INSUFFICIENT_ACCOUNT_FUNDS)

static const char *const tx_error_name[TX_ERROR_COUNT] = {
    NULL,
#define X(n) "TransactionException." #n,
    TX_ERRORS(X)
#undef X
};
// Keep the table in lockstep with enum TxError in abi.h.
#define X(n) +1
_Static_assert(1 TX_ERRORS(X) == TX_ERROR_COUNT, "tx_error_name out of sync");
#undef X

static bool matches(const char *want, const char *ex) {
  if (!ex || !want)
    return ex == want;
  size_t len = strlen(ex);
  while (*want) {
    size_t n = strcspn(want, "|");
    if (n == len && !memcmp(want, ex, n))
      return true;
    want += n;
    if (*want)
      want++;
  }
  return false;
}

// ---- Signatures ----
// Port of guillotine-c signed_by(): decode txbytes, rebuild the signing
// payload and check that the signature recovers the fixture's sender.
static bool signed_by(const char *txbytes, int type, u256 sender, int fork,
                      uint64_t chain) {
  Buf raw = {0}, sig = {0}, msg = {0};
  bool ok = false;
  if (!jbytes(txbytes, &raw))
    goto done;
  const uint8_t *p = raw.p, *fields, *tmp;
  size_t n = raw.n, fn, tn;
  if (type) {
    if (!n || *p != type)
      goto done;
    p++;
    n--;
  }
  if (!rlp_item(&p, &n, &fields, &fn, true) || n)
    goto done;
  const uint8_t *start = fields;
  int count = type == 0   ? 6
              : type == 1 ? 8
              : type == 2 ? 9
              : type == 3 ? 11
                          : 10;
  for (int i = 0; i < count; i++)
    if (!fn || !rlp_item(&fields, &fn, &tmp, &tn, *fields >= 192))
      goto done;
  size_t signing = (size_t)(fields - start);
  u256 vrs[3];
  for (int i = 0; i < 3; i++) {
    if (!rlp_item(&fields, &fn, &tmp, &tn, false) || tn > 32 ||
        (tn && !tmp[0]))
      goto done;
    vrs[i] = u256_from_be(tmp, tn);
  }
  if (fn)
    goto done;
  buf_put(&sig, start, signing);
  uint64_t v;
  if (!u256_fits64(vrs[0]))
    goto done;
  v = vrs[0].w[0];
  if (!type) {
    if (v == 27 || v == 28)
      v -= 27;
    else if (v >= 35 && fork >= Spurious) {
      v -= 35;
      if ((v >> 1) != chain)
        goto done;
      v &= 1;
      rlp_uint(&sig, u256_u64(chain));
      buf_byte(&sig, 0x80);
      buf_byte(&sig, 0x80);
    } else
      goto done;
  }
  if (v > 1 ||
      (fork >= Homestead && u256_cmp(vrs[2], SECP256K1_HALF_N) > 0))
    goto done;
  if (type)
    buf_byte(&msg, (uint8_t)type);
  rlp_wrap(&msg, sig.p, sig.n, true);
  uint8_t hash[32];
  keccak256(msg.p, msg.n, hash);
  u256 who;
  ok = !u256_is_zero(sender) && ecrecover_addr(hash, (int)v, vrs[1], vrs[2],
                                               &who) &&
       u256_eq(who, sender);
done:
  buf_free(&raw);
  buf_free(&sig);
  buf_free(&msg);
  return ok;
}

// ---- Run state ----
static char **paths;
static size_t files;
static const char *filter = "";
static int tier_mode;
static bool host_check;
static atomic_size_t cursor, passed, failed, errors;
static atomic_size_t n_files, n_tests, n_entries, n_traps, sig_ok,
    sig_bad_unexpected, auth_checked, auth_mismatch, root_checked, root_bad;

static int visit(const char *path, const struct stat *st, int type) {
  (void)st;
  size_t n = strlen(path);
  if (type == FTW_F && n > 5 && !strcmp(path + n - 5, ".json")) {
    if (files % 1024 == 0) {
      paths = realloc(paths, (files + 1024) * sizeof(char *));
      if (!paths)
        abort();
    }
    paths[files++] = strdup(path);
    if (!paths[files - 1])
      abort();
  }
  return 0;
}

typedef struct {
  PreAcct *accts;
  size_t n;
  bool bad, root_done;
  uint8_t root[32]; // host-computed pre-state root (--host-check)
} Pre;

static void pre_root(Pre *pre) {
  if (pre->root_done)
    return;
  TriePair *pairs = malloc((pre->n + 1) * sizeof(TriePair));
  uint8_t(*keys)[32] = malloc((pre->n + 1) * 32);
  Buf *vals = calloc(pre->n + 1, sizeof(Buf));
  for (size_t i = 0; i < pre->n; i++) {
    PreAcct *a = &pre->accts[i];
    TriePair *sp = malloc((a->nslots + 1) * sizeof(TriePair));
    uint8_t(*sk)[32] = malloc((a->nslots + 1) * 32);
    Buf *sv = calloc(a->nslots + 1, sizeof(Buf));
    size_t m = 0;
    for (size_t j = 0; j < a->nslots; j++) {
      if (u256_is_zero(a->slots[2 * j + 1]))
        continue;
      uint8_t kb[32];
      u256_to_be(a->slots[2 * j], kb);
      keccak256(kb, 32, sk[m]);
      rlp_uint(&sv[m], a->slots[2 * j + 1]);
      sp[m] = (TriePair){sk[m], 32, sv[m].p, sv[m].n};
      m++;
    }
    uint8_t sroot[32], chash[32], ab[32];
    trie_root(sp, m, sroot);
    keccak256(a->code.p, a->code.n, chash);
    u256_to_be(a->addr, ab);
    keccak256(ab + 12, 20, keys[i]);
    account_rlp(&vals[i], u256_u64(a->nonce), a->balance, sroot, chash);
    pairs[i] = (TriePair){keys[i], 32, vals[i].p, vals[i].n};
    for (size_t j = 0; j < a->nslots; j++)
      buf_free(&sv[j]);
    free(sp);
    free(sk);
    free(sv);
  }
  trie_root(pairs, pre->n, pre->root);
  for (size_t i = 0; i < pre->n; i++)
    buf_free(&vals[i]);
  free(pairs);
  free(keys);
  free(vals);
  pre->root_done = true;
}

// ---- Block / transaction encoding ----
static void put_env(GW *g, J *env, int fork, bool *bad) {
  gw_zero(g, ENV_BASE, TX_BASE - ENV_BASE);
  gw_wu256(g, ENV_COINBASE, JNUM(env, "currentCoinbase", bad));
  gw_wu256(g, ENV_TIMESTAMP, JNUM(env, "currentTimestamp", bad));
  gw_wu256(g, ENV_NUMBER, JNUM(env, "currentNumber", bad));
  gw_wu256(g, ENV_PREVRANDAO,
           JNUM(env, fork >= Paris ? "currentRandom" : "currentDifficulty",
                bad));
  gw_wu256(g, ENV_GASLIMIT, JNUM(env, "currentGasLimit", bad));
  gw_wu256(g, ENV_CHAINID, u256_u64(1));
  if (fork >= London)
    gw_wu256(g, ENV_BASEFEE, JNUM(env, "currentBaseFee", bad));
  if (fork >= Cancun)
    gw_wu256(g, ENV_EXCESS_BLOB_GAS, JNUM(env, "currentExcessBlobGas", bad));
  gw_w32(g, ENV_FORK, (uint32_t)fork);
  gw_w32(g, ENV_TIER_MODE, (uint32_t)tier_mode);
  gw_w32(g, ENV_BLOCKHASH_MODE, 1);
  gw_w32(g, ENV_TRACE_MODE, 0);
}

// Append bytes to the TX scratch area, 8-byte aligned. Returns the offset.
static bool io_put(GW *g, uint32_t *cur, const void *p, size_t n,
                   uint32_t *where) {
  uint32_t at = (*cur + 7) & ~7u;
  if (n > IO_TX + IO_TX_SIZE - at || !gw_write(g, at, p, n))
    return false;
  *where = at;
  *cur = at + (uint32_t)n;
  return true;
}

typedef struct {
  Buf data, list, auths, blobs;
} Scratch;

// Fill the TX block. Returns false on a malformed fixture or overflow.
static bool put_tx(GW *g, Scratch *s, J *tx, J *post, int fork) {
  bool bad = false;
  J *idx = get(post, "indexes");
  size_t di = (size_t)JNUM(idx, "data", &bad).w[0];
  if (!jbytes(str(at(get(tx, "data"), di)), &s->data))
    return false;
  J *list = at(get(tx, "accessLists"), di), *auth = get(tx, "authorizationList"),
    *blobs = get(tx, "blobVersionedHashes");
  int type = auth                      ? 4
             : blobs                   ? 3
             : get(tx, "maxFeePerGas") ? 2
             : yyjson_is_arr(list)     ? 1
                                       : 0;
  const char *to = str(get(tx, "to"));
  bool create = !to || strlen(to) < 3;
  u256 sender = JNUM(tx, "sender", &bad);
  uint32_t flags = 0;
  if (create)
    flags |= TXF_CREATE;
  if (get(tx, "chainId"))
    flags |= TXF_HAS_CHAIN_ID;
  if (signed_by(str(get(post, "txbytes")), type, sender, fork, 1)) {
    flags |= TXF_SIG_OK;
    sig_ok++;
  } else if (!str(get(post, "expectException")))
    sig_bad_unexpected++;
  if (auth)
    flags |= TXF_HAS_AUTH;
  if (blobs)
    flags |= TXF_HAS_BLOBS;

  gw_zero(g, TX_BASE, RES_BASE - TX_BASE);
  gw_w32(g, TX_TYPE, (uint32_t)type);
  gw_w32(g, TX_FLAGS, flags);
  gw_wu256(g, TX_GAS_LIMIT,
           jnum(at(get(tx, "gasLimit"), (size_t)JNUM(idx, "gas", &bad).w[0]),
                &bad));
  gw_wu256(g, TX_NONCE, JNUM(tx, "nonce", &bad));
  gw_wu256(g, TX_TO, create ? u256_u64(0) : JNUM(tx, "to", &bad));
  gw_wu256(g, TX_VALUE,
           jnum(at(get(tx, "value"), (size_t)JNUM(idx, "value", &bad).w[0]),
                &bad));
  u256 max = JNUM(tx, type >= 2 ? "maxFeePerGas" : "gasPrice", &bad);
  gw_wu256(g, TX_MAX_FEE, max);
  gw_wu256(g, TX_TIP, type >= 2 ? JNUM(tx, "maxPriorityFeePerGas", &bad) : max);
  gw_wu256(g, TX_MAX_BLOB_FEE, JNUM(tx, "maxFeePerBlobGas", &bad));
  gw_wu256(g, TX_CHAIN_ID, JNUM(tx, "chainId", &bad));
  gw_wu256(g, TX_SENDER, sender);
  gw_wu256(g, ENV_ORIGIN, sender);

  uint32_t cur = IO_TX, where;
  if (!io_put(g, &cur, s->data.p, s->data.n, &where))
    return false;
  gw_w32(g, TX_DATA_PTR, where);
  gw_w32(g, TX_DATA_LEN, (uint32_t)s->data.n);

  s->list.n = 0;
  uint32_t count = yyjson_is_arr(list) ? encode_access_list(list, &s->list, &bad)
                                       : 0;
  if (!io_put(g, &cur, s->list.p, s->list.n, &where))
    return false;
  gw_w32(g, TX_AL_PTR, where);
  gw_w32(g, TX_AL_COUNT, count);

  s->auths.n = 0;
  EACH(auth, ai, v) {
    uint8_t rec[AUTH_SIZE] = {0};
    u256 chain = JNUM(v, "chainId", &bad), nonce = JNUM(v, "nonce", &bad),
         addr = JNUM(v, "address", &bad), r = JNUM(v, "r", &bad),
         sv = JNUM(v, "s", &bad), y = JNUM(v, "v", &bad), signer = {{0}};
    bool nonce_ok = u256_fits64(nonce) && nonce.w[0] != UINT64_MAX;
    bool valid = nonce_ok && u256_fits64(y) && y.w[0] <= 1 &&
                 u256_cmp(sv, SECP256K1_HALF_N) <= 0;
    if (valid) {
      // keccak(0x05 || rlp([chain_id, address, nonce]))
      Buf body = {0}, m = {0};
      uint8_t ab[32], h[32];
      rlp_uint(&body, chain);
      u256_to_be(addr, ab);
      rlp_wrap(&body, ab + 12, 20, false);
      rlp_uint(&body, nonce);
      buf_byte(&m, 0x05);
      rlp_wrap(&m, body.p, body.n, true);
      keccak256(m.p, m.n, h);
      valid = ecrecover_addr(h, (int)y.w[0], r, sv, &signer) &&
              !u256_is_zero(signer);
      buf_free(&body);
      buf_free(&m);
      J *want = get(v, "signer");
      if (valid && want) {
        auth_checked++;
        if (!u256_eq(jnum(want, &bad), signer))
          auth_mismatch++;
      }
    }
    uint64_t n64 = u256_fits64(nonce) ? nonce.w[0] : UINT64_MAX;
    uint32_t ok32 = valid;
    u256_store_le(rec + AUTH_CHAIN_ID, chain);
    u256_store_le(rec + AUTH_ADDRESS, addr);
    u256_store_le(rec + AUTH_SIGNER, signer);
    memcpy(rec + AUTH_NONCE, &n64, 8);
    memcpy(rec + AUTH_VALID, &ok32, 4);
    buf_put(&s->auths, rec, AUTH_SIZE);
  }
  if (!io_put(g, &cur, s->auths.p, s->auths.n, &where))
    return false;
  gw_w32(g, TX_AUTH_PTR, where);
  gw_w32(g, TX_AUTH_COUNT, (uint32_t)countof(auth));

  s->blobs.n = 0;
  EACH(blobs, bi, bv) {
    uint8_t w[32];
    u256_store_le(w, jnum(bv, &bad));
    buf_put(&s->blobs, w, 32);
  }
  if (!io_put(g, &cur, s->blobs.p, s->blobs.n, &where))
    return false;
  gw_w32(g, TX_BLOB_PTR, where);
  gw_w32(g, TX_BLOB_COUNT, (uint32_t)countof(blobs));
  return !bad;
}

static void fail_line(int fork, const char *name, size_t index, int state,
                      int logs, const char *got, const char *want) {
  failed++;
  fprintf(stderr, "FAIL %s %s #%zu state=%d logs=%d got=%s expected=%s\n",
          forks[fork], name, index, state, logs, got ? got : "valid",
          want ? want : "valid");
}

static void run(GW *g, Scratch *s, J *t, Pre *pre, J *p, int fork,
                const char *name, size_t index) {
  n_entries++;
  bool bad = false;
  const char *want = str(get(p, "expectException"));
  u256 hash = JNUM(p, "hash", &bad), logs = JNUM(p, "logs", &bad);
  if (host_check && want) {
    pre_root(pre);
    root_checked++;
    if (!u256_eq(u256_from_be(pre->root, 32), hash)) {
      root_bad++;
      fprintf(stderr, "HOSTROOT %s %s #%zu pre-state root mismatch\n",
              forks[fork], name, index);
    }
  }
  J *env = get(t, "env");
  put_env(g, env, fork, &bad);
  gw_zero(g, RES_BASE, 0x100);
  if (!gw_init(g))
    goto trap;
  put_env(g, env, fork, &bad); // init() may reset the block; restore it
  if (fork >= Cancun && !gw_env_blobfee(g))
    goto trap;
  if (!load_accounts(g, pre->accts, pre->n))
    goto trap;
  if (!put_tx(g, s, get(t, "transaction"), p, fork) || bad) {
    errors++;
    fprintf(stderr, "ERROR %s %s #%zu: malformed or oversized transaction\n",
            forks[fork], name, index);
    return;
  }
  int32_t err;
  if (!gw_tx_run(g, &err))
    goto trap;
  const char *ex = err >= 0 && err < TX_ERROR_COUNT
                       ? tx_error_name[err]
                       : "TransactionException.UNKNOWN_TX_ERROR";
  uint8_t root[32], lh[32];
  if (!gw_state_root(g, fork, root) || !gw_logs_hash(g, lh))
    goto trap;
  bool state = u256_eq(u256_from_be(root, 32), hash),
       log = u256_eq(u256_from_be(lh, 32), logs), exception = matches(want, ex);
  if (state && log && exception)
    passed++;
  else
    fail_line(fork, name, index, state, log, ex, want);
  return;
trap:
  n_traps++;
  fail_line(fork, name, index, 0, 0, "TRAP", want);
}

static void *worker(void *arg) {
  (void)arg;
  GW *g = gw_open("guillotine");
  if (!g) {
    errors++;
    return NULL;
  }
  Scratch s = {0};
  for (;;) {
    size_t x = cursor++;
    if (x >= files)
      break;
    yyjson_read_err err;
    yyjson_doc *doc = yyjson_read_file(paths[x], 0, NULL, &err);
    if (!doc) {
      fprintf(stderr, "%s: %s\n", paths[x], err.msg);
      errors++;
      continue;
    }
    n_files++;
    OBJECT(yyjson_doc_get_root(doc), i, key, t) {
      const char *name = str(key);
      if (!strstr(name, filter) && !strstr(paths[x], filter))
        continue;
      n_tests++;
      Pre pre = {0};
      J *alloc = get(t, "pre");
      pre.accts = calloc(yyjson_obj_size(alloc) + 1, sizeof(PreAcct));
      if (!pre.accts)
        abort();
      OBJECT(alloc, j, k, v) {
        bool bad = false;
        u256 addr = jnum(k, &bad);
        if (!decode_account(&pre.accts[pre.n++], addr, v) || bad)
          pre.bad = true;
      }
      if (pre.bad) {
        errors++;
        fprintf(stderr, "%s %s: malformed pre-state\n", paths[x], name);
      } else {
        OBJECT(get(t, "post"), j2, k2, posts) {
          if (!strcmp(str(k2), "Amsterdam"))
            continue;
          int h = 0;
          while (h <= Osaka && strcmp(str(k2), forks[h]))
            h++;
          if (h > Osaka) {
            errors++;
            fprintf(stderr, "unknown fork %s\n", str(k2));
            continue;
          }
          EACH(posts, l, p) { run(g, &s, t, &pre, p, h, name, l); }
        }
      }
      for (size_t j = 0; j < pre.n; j++)
        free_account(&pre.accts[j]);
      free(pre.accts);
    }
    yyjson_doc_free(doc);
  }
  buf_free(&s.data);
  buf_free(&s.list);
  buf_free(&s.auths);
  buf_free(&s.blobs);
  gw_close(g);
  return NULL;
}

static int usage(void) {
  fprintf(stderr, "usage: guillotine-wasm-eest --dir <path> [--filter <substr>] "
                  "[--threads N] [--tier adaptive|0|1] [--host-check]\n");
  return 2;
}

int main(int argc, char **argv) {
  const char *dir = NULL;
  int n = 4;
  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--host-check")) {
      host_check = true;
      continue;
    }
    if (i + 1 >= argc)
      return usage();
    const char *k = argv[i], *v = argv[++i];
    if (!strcmp(k, "--dir"))
      dir = v;
    else if (!strcmp(k, "--threads"))
      n = atoi(v);
    else if (!strcmp(k, "--filter"))
      filter = v;
    else if (!strcmp(k, "--tier")) {
      if (!strcmp(v, "adaptive"))
        tier_mode = 0;
      else if (!strcmp(v, "0"))
        tier_mode = 1;
      else if (!strcmp(v, "1"))
        tier_mode = 2;
      else
        return usage();
    } else
      return usage();
  }
  if (!dir || n < 1 || n > 256 || ftw(dir, visit, 32))
    return usage();
  pthread_t ids[256];
  for (int i = 0; i < n; i++)
    if (gw_thread_create(ids + i, worker, NULL))
      return 2;
  for (int i = 0; i < n; i++)
    if (pthread_join(ids[i], NULL))
      return 2;
  for (size_t i = 0; i < files; i++)
    free(paths[i]);
  free(paths);
  fprintf(stderr,
          "EEST STATS: files=%zu parsed=%zu tests=%zu entries=%zu traps=%zu "
          "errors=%zu sig_ok=%zu sig_bad_unexpected=%zu auth_checked=%zu "
          "auth_mismatch=%zu",
          files, (size_t)n_files, (size_t)n_tests, (size_t)n_entries,
          (size_t)n_traps, (size_t)errors, (size_t)sig_ok,
          (size_t)sig_bad_unexpected, (size_t)auth_checked,
          (size_t)auth_mismatch);
  if (host_check)
    fprintf(stderr, " host_root_checked=%zu host_root_bad=%zu",
            (size_t)root_checked, (size_t)root_bad);
  fputc('\n', stderr);
  printf("EEST SUMMARY: passed=%zu failed=%zu total=%zu\n", (size_t)passed,
         (size_t)failed, passed + failed);
  return errors || failed || !passed;
}
