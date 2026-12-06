// Host Keccak-256, ported from guillotine-c core.c. Used only for host duties
// (MPT, transaction and authorization signing hashes, ecrecover addresses).
// The EVM's KECCAK256 opcode is implemented in wasm.
#include "host.h"
#include <string.h>

static inline uint64_t rol(uint64_t x, int k) {
  return k ? (x << k) | (x >> (64 - k)) : x;
}

static inline __attribute__((always_inline)) void
round_keccak(const uint64_t *restrict in, uint64_t *restrict out, uint64_t c[5],
             uint64_t rc) {
  uint64_t d[5];
  for (int i = 0; i < 5; i++)
    d[i] = c[(i + 4) % 5] ^ rol(c[(i + 1) % 5], 1);
  memset(c, 0, 5 * sizeof(*c));
#define L(i, k) rol(in[i] ^ d[(i) % 5], k)
#define ROW(y, a, b, e, f, g)                                                  \
  do {                                                                         \
    uint64_t row[5] = {a, b, e, f, g};                                         \
    for (int x = 0; x < 5; x++) {                                              \
      uint64_t v = row[x] ^ (~row[(x + 1) % 5] & row[(x + 2) % 5]);            \
      if ((y) == 0 && !x)                                                      \
        v ^= rc;                                                               \
      out[5 * (y) + x] = v;                                                    \
      c[x] ^= v;                                                               \
    }                                                                          \
  } while (0)
  ROW(0, L(0, 0), L(6, 44), L(12, 43), L(18, 21), L(24, 14));
  ROW(1, L(3, 28), L(9, 20), L(10, 3), L(16, 45), L(22, 61));
  ROW(2, L(1, 1), L(7, 6), L(13, 25), L(19, 8), L(20, 18));
  ROW(3, L(4, 27), L(5, 36), L(11, 10), L(17, 15), L(23, 56));
  ROW(4, L(2, 62), L(8, 55), L(14, 39), L(15, 41), L(21, 2));
#undef ROW
#undef L
}

static void permute(uint64_t *state) {
  static const uint64_t rc[24] = {
      0x0000000000000001, 0x0000000000008082, 0x800000000000808a,
      0x8000000080008000, 0x000000000000808b, 0x0000000080000001,
      0x8000000080008081, 0x8000000000008009, 0x000000000000008a,
      0x0000000000000088, 0x0000000080008009, 0x000000008000000a,
      0x000000008000808b, 0x800000000000008b, 0x8000000000008089,
      0x8000000000008003, 0x8000000000008002, 0x8000000000000080,
      0x000000000000800a, 0x800000008000000a, 0x8000000080008081,
      0x8000000000008080, 0x0000000080000001, 0x8000000080008008};
  uint64_t tmp[25], c[5];
  for (int i = 0; i < 5; i++)
    c[i] =
        state[i] ^ state[i + 5] ^ state[i + 10] ^ state[i + 15] ^ state[i + 20];
  for (int r = 0; r < 24; r += 2) {
    round_keccak(state, tmp, c, rc[r]);
    round_keccak(tmp, state, c, rc[r + 1]);
  }
}

void keccak256(const void *data, size_t n, uint8_t out[32]) {
  uint64_t s[25] = {0};
  uint8_t *b = (uint8_t *)s;
  const uint8_t *p = data;
  while (n >= 136) {
    for (int i = 0; i < 17; i++) {
      uint64_t lane;
      memcpy(&lane, p + 8 * i, 8);
      s[i] ^= lane;
    }
    permute(s);
    p += 136;
    n -= 136;
  }
  for (size_t i = 0; i < n; i++)
    b[i] ^= p[i];
  b[n] ^= 1;
  b[135] ^= 128;
  permute(s);
  memcpy(out, b, 32);
}
