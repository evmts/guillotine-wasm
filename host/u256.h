// Minimal 256-bit helpers for the host: parsing, comparison and byte-order
// conversion only. No EVM arithmetic lives here.
//
// Layout matches abi.h: four little-endian uint64 limbs, least significant
// limb first, so a u256 can be memcpy'd straight into wasm linear memory.
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#include <string.h>

typedef struct {
  uint64_t w[4];
} u256;

static inline u256 u256_u64(uint64_t x) { return (u256){{x, 0, 0, 0}}; }
static inline bool u256_is_zero(u256 a) {
  return !(a.w[0] | a.w[1] | a.w[2] | a.w[3]);
}
static inline bool u256_fits64(u256 a) { return !(a.w[1] | a.w[2] | a.w[3]); }
static inline int u256_cmp(u256 a, u256 b) {
  for (int i = 3; i >= 0; i--)
    if (a.w[i] != b.w[i])
      return a.w[i] < b.w[i] ? -1 : 1;
  return 0;
}
static inline bool u256_eq(u256 a, u256 b) { return !u256_cmp(a, b); }

static inline int u256_hexdigit(char c) {
  if (c >= '0' && c <= '9')
    return c - '0';
  c |= 32;
  if (c >= 'a' && c <= 'f')
    return c - 'a' + 10;
  return -1;
}

// Parse "0x..." or bare hex. NULL and "0x" parse as zero. Values wider than
// 256 bits wrap modulo 2^256, exactly like guillotine-c's hex(). Returns false
// on a non-hex digit.
static inline bool u256_parse_hex(const char *s, u256 *out) {
  u256 v = {{0, 0, 0, 0}};
  if (s) {
    if (s[0] == '0' && (s[1] | 32) == 'x')
      s += 2;
    for (; *s; s++) {
      int d = u256_hexdigit(*s);
      if (d < 0)
        return false;
      v.w[3] = v.w[3] << 4 | v.w[2] >> 60;
      v.w[2] = v.w[2] << 4 | v.w[1] >> 60;
      v.w[1] = v.w[1] << 4 | v.w[0] >> 60;
      v.w[0] = v.w[0] << 4 | (uint64_t)d;
    }
  }
  *out = v;
  return true;
}

static inline void u256_to_be(u256 a, uint8_t out[32]) {
  for (int i = 0; i < 4; i++) {
    uint64_t limb = a.w[3 - i];
    for (int j = 0; j < 8; j++)
      out[8 * i + j] = (uint8_t)(limb >> (56 - 8 * j));
  }
}

// Big-endian bytes, n <= 32, right-aligned (n < 32 zero-extends).
static inline u256 u256_from_be(const uint8_t *p, size_t n) {
  uint8_t b[32] = {0};
  if (n > 32) {
    p += n - 32;
    n = 32;
  }
  if (n)
    memcpy(b + 32 - n, p, n);
  u256 v;
  for (int i = 0; i < 4; i++) {
    uint64_t limb = 0;
    for (int j = 0; j < 8; j++)
      limb = limb << 8 | b[8 * i + j];
    v.w[3 - i] = limb;
  }
  return v;
}

// Write the minimal big-endian encoding (no leading zero bytes; zero is
// empty) and return its length.
static inline size_t u256_be_min(u256 a, uint8_t out[32]) {
  uint8_t b[32];
  u256_to_be(a, b);
  size_t i = 0;
  while (i < 32 && !b[i])
    i++;
  memcpy(out, b + i, 32 - i);
  return 32 - i;
}

// Canonical trace hex: lowercase "0x..." without leading zeros, "0x0" for 0.
// buf needs 67 bytes. Returns the string length.
static inline int u256_to_hex(u256 a, char *buf) {
  static const char digits[] = "0123456789abcdef";
  int n = 0, started = 0;
  buf[n++] = '0';
  buf[n++] = 'x';
  for (int i = 3; i >= 0; i--)
    for (int s = 60; s >= 0; s -= 4) {
      int d = (int)(a.w[i] >> s) & 15;
      if (d || started) {
        started = 1;
        buf[n++] = digits[d];
      }
    }
  if (!started)
    buf[n++] = '0';
  buf[n] = 0;
  return n;
}

// ABI layout load/store (little-endian limbs; the host is little-endian).
static inline void u256_store_le(uint8_t *p, u256 a) { memcpy(p, &a, 32); }
static inline u256 u256_load_le(const uint8_t *p) {
  u256 a;
  memcpy(&a, p, 32);
  return a;
}
static inline u256 u256_mask160(u256 a) {
  a.w[2] &= 0xffffffffu;
  a.w[3] = 0;
  return a;
}
