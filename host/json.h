// yyjson helpers shared by the EEST runner and the bench CLI.
#pragma once
#include "host.h"
#include "wasm.h"
#include <stdio.h>
#include <string.h>
#include <yyjson.h>

typedef yyjson_val J;
#define get yyjson_obj_get
#define at yyjson_arr_get
#define str yyjson_get_str
#define countof yyjson_arr_size
#define EACH(a, i, v)                                                          \
  size_t i, i##_max;                                                           \
  J *v;                                                                        \
  yyjson_arr_foreach(a, i, i##_max, v)
#define OBJECT(a, i, k, v)                                                     \
  size_t i, i##_max;                                                           \
  J *k, *v;                                                                    \
  yyjson_obj_foreach(a, i, i##_max, k, v)

// A JSON unsigned integer or a hex string (missing = 0). Sets *bad on a
// malformed value.
static inline u256 jnum(J *v, bool *bad) {
  if (yyjson_is_uint(v))
    return u256_u64(yyjson_get_uint(v));
  if (yyjson_is_sint(v)) {
    int64_t x = yyjson_get_sint(v);
    if (x >= 0)
      return u256_u64((uint64_t)x);
    *bad = true;
    return u256_u64(0);
  }
  u256 r;
  if (!u256_parse_hex(str(v), &r)) {
    *bad = true;
    return u256_u64(0);
  }
  return r;
}
#define JNUM(obj, key, bad) jnum(get(obj, key), bad)

// Decode a hex string into out (replacing its contents). An odd digit count
// gets a leading nibble, as in guillotine-c decode(). NULL decodes as empty.
static inline bool jbytes(const char *s, Buf *out) {
  out->n = 0;
  if (!s)
    return true;
  if (s[0] == '0' && (s[1] | 32) == 'x')
    s += 2;
  size_t n = strlen(s);
  buf_reserve(out, (n + 1) / 2 + 1);
  uint8_t *b = out->p;
  size_t i = 0;
  if (n % 2) {
    int d = u256_hexdigit(*s++);
    if (d < 0)
      return false;
    b[i++] = (uint8_t)d;
  }
  while (*s) {
    int hi = u256_hexdigit(s[0]), lo = u256_hexdigit(s[1]);
    if (hi < 0 || lo < 0)
      return false;
    b[i++] = (uint8_t)(hi * 16 + lo);
    s += 2;
  }
  out->n = i;
  return true;
}

// Append an access list (array of {address, storageKeys}) to `out` in the
// abi.h record layout: address U256, key count uint64, keys U256. Returns the
// number of address records.
static inline uint32_t encode_access_list(J *list, Buf *out, bool *bad) {
  uint32_t count = 0;
  EACH(list, i, v) {
    u256 addr = JNUM(v, "address", bad);
    J *keys = get(v, "storageKeys");
    if (!keys)
      keys = get(v, "storage_keys");
    uint64_t nkeys = countof(keys);
    uint8_t rec[40];
    u256_store_le(rec, addr);
    memcpy(rec + 32, &nkeys, 8);
    buf_put(out, rec, 40);
    EACH(keys, j, k) {
      uint8_t w[32];
      u256_store_le(w, jnum(k, bad));
      buf_put(out, w, 32);
    }
    count++;
  }
  return count;
}

// Pre-state account, decoded once and loaded into wasm many times.
typedef struct {
  u256 addr, balance;
  uint64_t nonce;
  Buf code;
  size_t nslots;
  u256 *slots; // key, value pairs
} PreAcct;

static inline bool decode_account(PreAcct *a, u256 addr, J *obj) {
  bool bad = false;
  memset(a, 0, sizeof(*a));
  a->addr = addr;
  a->balance = JNUM(obj, "balance", &bad);
  u256 nonce = JNUM(obj, "nonce", &bad);
  a->nonce = nonce.w[0];
  if (!u256_fits64(nonce))
    bad = true;
  if (!jbytes(str(get(obj, "code")), &a->code))
    bad = true;
  J *storage = get(obj, "storage");
  size_t n = yyjson_is_obj(storage) ? yyjson_obj_size(storage)
                                    : yyjson_arr_size(storage);
  a->slots = malloc((2 * n + 1) * sizeof(u256));
  if (!a->slots)
    abort();
  if (yyjson_is_obj(storage)) {
    OBJECT(storage, i, k, v) {
      a->slots[2 * a->nslots] = jnum(k, &bad);
      a->slots[2 * a->nslots + 1] = jnum(v, &bad);
      a->nslots++;
    }
  } else {
    EACH(storage, i, v) {
      a->slots[2 * a->nslots] = jnum(at(v, 0), &bad);
      a->slots[2 * a->nslots + 1] = jnum(at(v, 1), &bad);
      a->nslots++;
    }
  }
  return !bad;
}

static inline void free_account(PreAcct *a) {
  buf_free(&a->code);
  free(a->slots);
}

// Load pre-state accounts with acct_load/slot_load. The core copies the
// address, balance and code, so the IO_LOAD scratch is reused per account.
// Returns false on a trap or if a code blob does not fit the scratch.
static inline bool load_accounts(GW *g, const PreAcct *accts, size_t n) {
  for (size_t i = 0; i < n; i++) {
    const PreAcct *a = &accts[i];
    if (a->code.n > IO_LOAD_CODE_MAX) {
      fprintf(stderr, "code of %zu bytes exceeds the load scratch\n",
              a->code.n);
      return false;
    }
    gw_wu256(g, IO_LOAD_ADDR, a->addr);
    gw_wu256(g, IO_LOAD_BALANCE, a->balance);
    if (!gw_write(g, IO_LOAD_CODE, a->code.p, a->code.n))
      return false;
    uint32_t acct;
    if (!gw_acct_load(g, IO_LOAD_ADDR, IO_LOAD_BALANCE, a->nonce,
                      a->code.n ? IO_LOAD_CODE : 0, (uint32_t)a->code.n,
                      &acct))
      return false;
    for (size_t j = 0; j < a->nslots; j++) {
      gw_wu256(g, IO_LOAD_KEY, a->slots[2 * j]);
      gw_wu256(g, IO_LOAD_VALUE, a->slots[2 * j + 1]);
      if (!gw_slot_load(g, acct, IO_LOAD_KEY, IO_LOAD_VALUE))
        return false;
    }
  }
  return true;
}
