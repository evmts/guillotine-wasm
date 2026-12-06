// Host-side helpers shared by the EEST runner, the bench CLI and the tests.
// Nothing here implements EVM execution semantics.
#pragma once
#include "u256.h"
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <stdlib.h>

// ---- keccak.c: Keccak-256 for host duties (MPT, tx/auth hashing, ecrecover)
void keccak256(const void *data, size_t n, uint8_t out[32]);

// ---- Growable byte buffer ----
typedef struct {
  uint8_t *p;
  size_t n, cap;
} Buf;
void buf_reserve(Buf *b, size_t extra);
void buf_put(Buf *b, const void *p, size_t n);
static inline void buf_byte(Buf *b, uint8_t x) { buf_put(b, &x, 1); }
static inline void buf_free(Buf *b) {
  free(b->p);
  b->p = NULL;
  b->n = b->cap = 0;
}

// ---- trie.c: RLP ----
// Append the RLP encoding of a byte string or of a list whose concatenated
// payload is (p, n).
void rlp_wrap(Buf *out, const uint8_t *p, size_t n, bool list);
// Append the RLP encoding of an integer (minimal big-endian string).
void rlp_uint(Buf *out, u256 v);
// Decode one canonical RLP item from (*p, *n), advance past it. `list`
// selects which kind is expected. Returns false on malformed input.
bool rlp_item(const uint8_t **p, size_t *n, const uint8_t **out, size_t *outn,
              bool list);

// ---- trie.c: Merkle-Patricia trie over arbitrary byte keys ----
typedef struct {
  const uint8_t *key;
  size_t klen;
  const uint8_t *val; // raw value bytes, RLP-string-encoded in the leaf
  size_t vlen;
} TriePair;
// Sorts `pairs` in place. Keys must be unique. Empty input gives the empty
// trie root 56e81f17...b421.
void trie_root(TriePair *pairs, size_t n, uint8_t out[32]);
// RLP of an account leaf value: [nonce, balance, storage_root, code_hash].
void account_rlp(Buf *out, u256 nonce, u256 balance,
                 const uint8_t storage_root[32], const uint8_t code_hash[32]);
// keccak(rlp([from20, nonce])) & mask160: contract creation address.
u256 create_address(u256 from, u256 nonce);

// ---- pre.c: heavy precompiles (ids 1, 2, 5..17, 256) ----
// Returns the gas left, -1 on failure (all gas consumed), or -2 when `id` is
// not a host precompile. The output replaces out->n bytes from 0.
int64_t host_precompile(int fork, int id, const uint8_t *in, size_t n,
                        int64_t gas, Buf *out);
// secp256k1 public key recovery. Returns false on failure. addr is the
// 20-byte address as a u256.
bool ecrecover_addr(const uint8_t hash[32], int parity, u256 r, u256 s,
                    u256 *addr);
// secp256k1n / 2
extern const u256 SECP256K1_HALF_N;
