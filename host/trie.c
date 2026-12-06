// RLP, Merkle-Patricia trie and the post-state root built from the core's
// account and slot records in linear memory. Ported from guillotine-c trie.c.
#include "host.h"
#include "wasm.h"
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

void buf_reserve(Buf *b, size_t extra) {
  if (b->n + extra <= b->cap)
    return;
  size_t cap = b->cap ? b->cap : 64;
  while (cap < b->n + extra)
    cap *= 2;
  b->p = realloc(b->p, cap);
  if (!b->p)
    abort();
  b->cap = cap;
}

void buf_put(Buf *b, const void *p, size_t n) {
  buf_reserve(b, n);
  if (n)
    memcpy(b->p + b->n, p, n);
  b->n += n;
}

// ---- RLP ----
static void rlp_header(Buf *out, size_t n, bool list) {
  int base = list ? 192 : 128, k = 0;
  if (n >= 56)
    for (size_t x = n; x; x >>= 8)
      k++;
  buf_byte(out, (uint8_t)(base + (k ? 55 + k : (int)n)));
  for (int i = k - 1; i >= 0; i--)
    buf_byte(out, (uint8_t)(n >> (8 * i)));
}

void rlp_wrap(Buf *out, const uint8_t *p, size_t n, bool list) {
  if (!list && n == 1 && p[0] < 128) {
    buf_byte(out, p[0]);
    return;
  }
  rlp_header(out, n, list);
  buf_put(out, p, n);
}

void rlp_uint(Buf *out, u256 v) {
  uint8_t b[32];
  size_t n = u256_be_min(v, b);
  rlp_wrap(out, b, n, false);
}

bool rlp_item(const uint8_t **p, size_t *n, const uint8_t **out, size_t *outn,
              bool list) {
  if (!*n)
    return false;
  uint8_t tag = **p;
  if ((tag >= 192) != list)
    return false;
  size_t skip = tag < 128 ? 0 : 1,
         len = tag < 128 ? 1 : (size_t)(tag - (list ? 192 : 128));
  if (len >= 56) {
    size_t k = len - 55;
    if (k > 8 || *n <= k || !(*p)[1])
      return false;
    len = 0;
    for (size_t i = 0; i < k; i++)
      len = len << 8 | (*p)[1 + i];
    if (len < 56)
      return false;
    skip += k;
  }
  if (len > *n - skip)
    return false;
  *out = *p + skip;
  *outn = len;
  *p += skip + len;
  *n -= skip + len;
  return true;
}

// ---- Trie ----
static int nib(const TriePair *p, size_t i) {
  return (p->key[i / 2] >> (i % 2 ? 0 : 4)) & 15;
}
static size_t nlen(const TriePair *p) { return 2 * p->klen; }

static int pair_cmp(const void *a, const void *b) {
  const TriePair *x = a, *y = b;
  size_t n = x->klen < y->klen ? x->klen : y->klen;
  int c = n ? memcmp(x->key, y->key, n) : 0;
  if (c)
    return c;
  return (x->klen > y->klen) - (x->klen < y->klen);
}

// Hex-prefix encode nibbles [from, to) of p's key.
static void hp(Buf *out, const TriePair *p, size_t from, size_t to,
               bool leaf) {
  uint8_t key[70] = {0};
  size_t len = to - from;
  key[0] = (uint8_t)((leaf ? 32 : 0) + (len % 2 ? 16 : 0));
  for (size_t i = 0; i < len; i++) {
    size_t k = i + 2 - len % 2;
    key[k / 2] |= (uint8_t)(nib(p, from + i) << (k % 2 ? 0 : 4));
  }
  rlp_wrap(out, key, 1 + len / 2, false);
}

// Append the reference to a child node: inline if its encoding is under 32
// bytes, else the RLP string of its hash.
static void node(Buf *out, const TriePair *p, size_t n, size_t depth);
static void child(Buf *out, const TriePair *p, size_t n, size_t depth) {
  Buf enc = {0};
  node(&enc, p, n, depth);
  if (enc.n >= 32) {
    uint8_t h[32];
    keccak256(enc.p, enc.n, h);
    rlp_wrap(out, h, 32, false);
  } else
    buf_put(out, enc.p, enc.n);
  buf_free(&enc);
}

static void node(Buf *out, const TriePair *p, size_t n, size_t depth) {
  Buf body = {0};
  const TriePair *last = p + n - 1;
  if (n == 1) {
    hp(&body, p, depth, nlen(p), true);
    rlp_wrap(&body, p->val, p->vlen, false);
  } else {
    size_t end = depth;
    while (end < nlen(p) && end < nlen(last) && nib(p, end) == nib(last, end))
      end++;
    if (end > depth) {
      hp(&body, p, depth, end, false);
      child(&body, p, n, end);
    } else {
      size_t i = 0;
      const TriePair *value = NULL;
      if (nlen(p) == depth)
        value = p, i = 1;
      for (int j = 0; j < 16; j++) {
        size_t start = i;
        while (i < n && nib(p + i, depth) == j)
          i++;
        if (i > start)
          child(&body, p + start, i - start, depth + 1);
        else
          buf_byte(&body, 0x80);
      }
      if (value)
        rlp_wrap(&body, value->val, value->vlen, false);
      else
        buf_byte(&body, 0x80);
    }
  }
  rlp_wrap(out, body.p, body.n, true);
  buf_free(&body);
}

void trie_root(TriePair *pairs, size_t n, uint8_t out[32]) {
  if (!n) {
    keccak256("\x80", 1, out);
    return;
  }
  qsort(pairs, n, sizeof(*pairs), pair_cmp);
  Buf enc = {0};
  node(&enc, pairs, n, 0);
  keccak256(enc.p, enc.n, out);
  buf_free(&enc);
}

void account_rlp(Buf *out, u256 nonce, u256 balance,
                 const uint8_t storage_root[32], const uint8_t code_hash[32]) {
  Buf body = {0};
  rlp_uint(&body, nonce);
  rlp_uint(&body, balance);
  rlp_wrap(&body, storage_root, 32, false);
  rlp_wrap(&body, code_hash, 32, false);
  rlp_wrap(out, body.p, body.n, true);
  buf_free(&body);
}

u256 create_address(u256 from, u256 nonce) {
  uint8_t a[32], h[32];
  u256_to_be(from, a);
  Buf body = {0}, enc = {0};
  rlp_wrap(&body, a + 12, 20, false);
  rlp_uint(&body, nonce);
  rlp_wrap(&enc, body.p, body.n, true);
  keccak256(enc.p, enc.n, h);
  buf_free(&body);
  buf_free(&enc);
  return u256_mask160(u256_from_be(h, 32));
}

// ---- State root from wasm records ----
typedef struct {
  uint32_t acct, slot;
} SlotRef;
static int ref_cmp(const void *a, const void *b) {
  const SlotRef *x = a, *y = b;
  return (x->acct > y->acct) - (x->acct < y->acct);
}

static bool bad_record(const char *what, uint32_t p) {
  fprintf(stderr, "state root: %s record 0x%x out of bounds\n", what, p);
  return false;
}

bool gw_state_root(GW *g, int fork, uint8_t out[32]) {
  uint32_t na, ns;
  if (!gw_acct_count(g, &na) || !gw_slot_count(g, &ns))
    return false;
  SlotRef *refs = malloc((ns + 1) * sizeof(SlotRef));
  TriePair *accts = malloc((na + 1) * sizeof(TriePair));
  uint8_t(*akeys)[32] = malloc((na + 1) * 32);
  Buf *avals = calloc(na + 1, sizeof(Buf));
  uint8_t(*skeys)[32] = malloc((ns + 1) * 32);
  Buf *svals = calloc(ns + 1, sizeof(Buf));
  TriePair *spairs = malloc((ns + 1) * sizeof(TriePair));
  if (!refs || !accts || !akeys || !avals || !skeys || !svals || !spairs)
    abort();
  bool ok = true;
  size_t nrefs = 0, nacct = 0;
  for (uint32_t i = 0; ok && i < ns; i++) {
    uint32_t s;
    if (!gw_slot_at(g, i, &s)) {
      ok = false;
      break;
    }
    if (!gw_ptr(g, s, S_SIZE)) {
      ok = bad_record("slot", s);
      break;
    }
    refs[nrefs++] = (SlotRef){gw_r32(g, s + S_ACCT), s};
  }
  if (ok)
    qsort(refs, nrefs, sizeof(*refs), ref_cmp);
  for (uint32_t i = 0; ok && i < na; i++) {
    uint32_t a;
    if (!gw_acct_at(g, i, &a)) {
      ok = false;
      break;
    }
    const uint8_t *r = gw_ptr(g, a, A_SIZE);
    if (!r) {
      ok = bad_record("account", a);
      break;
    }
    u256 balance = u256_load_le(r + A_BALANCE);
    uint64_t nonce;
    uint32_t code;
    memcpy(&nonce, r + A_NONCE, 8);
    memcpy(&code, r + A_CODE, 4);
    uint32_t codelen = 0;
    if (code) {
      if (!gw_ptr(g, code, C_BYTES)) {
        ok = bad_record("code", code);
        break;
      }
      codelen = gw_r32(g, code + C_LEN);
    }
    if (!r[A_EXISTS] || r[A_DESTROYED] ||
        (fork >= Spurious && r[A_TOUCHED] && !nonce && u256_is_zero(balance) &&
         !codelen))
      continue;
    // Storage trie: this account's slots with a nonzero value.
    SlotRef key = {a, 0};
    SlotRef *lo = refs, *hi = refs + nrefs;
    while (lo < hi) {
      SlotRef *mid = lo + (hi - lo) / 2;
      if (mid->acct < key.acct)
        lo = mid + 1;
      else
        hi = mid;
    }
    size_t m = 0;
    for (SlotRef *s = lo; s < refs + nrefs && s->acct == a; s++) {
      const uint8_t *sr = g->base + s->slot;
      u256 v = u256_load_le(sr + S_VALUE);
      if (u256_is_zero(v))
        continue;
      uint8_t kb[32];
      u256_to_be(u256_load_le(sr + S_KEY), kb);
      keccak256(kb, 32, skeys[m]);
      svals[m].n = 0;
      rlp_uint(&svals[m], v);
      spairs[m] = (TriePair){skeys[m], 32, svals[m].p, svals[m].n};
      m++;
    }
    uint8_t sroot[32], chash[32];
    trie_root(spairs, m, sroot);
    if (!gw_acct_code_hash(g, a, IO_OUT) || !gw_read(g, IO_OUT, chash, 32)) {
      ok = false;
      break;
    }
    r = g->base + a;
    uint8_t ab[32];
    u256_to_be(u256_load_le(r + A_ADDR), ab);
    keccak256(ab + 12, 20, akeys[nacct]);
    avals[nacct].n = 0;
    account_rlp(&avals[nacct], u256_u64(nonce), balance, sroot, chash);
    accts[nacct] =
        (TriePair){akeys[nacct], 32, avals[nacct].p, avals[nacct].n};
    nacct++;
  }
  if (ok)
    trie_root(accts, nacct, out);
  for (uint32_t i = 0; i <= na; i++)
    buf_free(&avals[i]);
  for (uint32_t i = 0; i <= ns; i++)
    buf_free(&svals[i]);
  free(refs);
  free(accts);
  free(akeys);
  free(avals);
  free(skeys);
  free(svals);
  free(spairs);
  return ok;
}

bool gw_logs_hash(GW *g, uint8_t out[32]) {
  uint32_t p = gw_r32(g, RES_LOGS_PTR), n = gw_r32(g, RES_LOGS_LEN);
  const uint8_t *logs = gw_ptr(g, p, n);
  if (!logs) {
    fprintf(stderr, "logs 0x%x+%u out of bounds\n", p, n);
    return false;
  }
  Buf enc = {0};
  rlp_wrap(&enc, logs, n, true);
  keccak256(enc.p, enc.n, out);
  buf_free(&enc);
  return true;
}
