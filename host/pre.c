// Host precompiles: ecrecover (1), SHA-256 (2), modexp (5), BN254 (6..8), BLAKE2F (9),
// KZG point evaluation (10), BLS12-381 (11..17), P256VERIFY (256).
// RIPEMD-160 (3) and identity (4) are hand-written in wasm.
// Ported from guillotine-c pre.c; the gas schedule is unchanged.
#include "abi.h"
#include "host.h"
#include <blst.h>
#include <gmp.h>
#include <mcl/bn_c384_256.h>
#include <openssl/ec.h>
#include <openssl/obj_mac.h>
#include <openssl/sha.h>
#include <pthread.h>
#include <secp256k1_recovery.h>
#include <stdio.h>
#include <string.h>

#define MIN(a, b) ((a) < (b) ? (a) : (b))
typedef unsigned __int128 W;

const u256 SECP256K1_HALF_N = {{0xdfe92f46681b20a0ULL, 0x5d576e7357a4501dULL,
                                0xffffffffffffffffULL, 0x7fffffffffffffffULL}};

bool ecrecover_addr(const uint8_t hash[32], int parity, u256 r, u256 s,
                    u256 *addr) {
  uint8_t buf[65];
  u256_to_be(r, buf);
  u256_to_be(s, buf + 32);
  secp256k1_ecdsa_recoverable_signature sig;
  secp256k1_pubkey pub;
  size_t n = 65;
  const secp256k1_context *ctx = secp256k1_context_static;
  if (parity < 0 || parity > 1 ||
      !secp256k1_ecdsa_recoverable_signature_parse_compact(ctx, &sig, buf,
                                                           parity) ||
      !secp256k1_ecdsa_recover(ctx, &pub, &sig, hash) ||
      !secp256k1_ec_pubkey_serialize(ctx, buf, &n, &pub,
                                     SECP256K1_EC_UNCOMPRESSED))
    return false;
  uint8_t h[32];
  keccak256(buf + 1, 64, h);
  *addr = u256_from_be(h + 12, 20);
  return true;
}

static bool zero(const uint8_t *p, size_t n) {
  for (size_t i = 0; i < n; i++)
    if (p[i])
      return false;
  return true;
}

// Big-endian 32-byte comparison against a constant.
static bool below(const uint8_t *p, const uint8_t limit[32]) {
  return memcmp(p, limit, 32) < 0;
}

static const uint8_t P256_PRIME[32] = {
    0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00,
    0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0xff, 0xff,
    0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0xff};

// P-256 has cofactor one, so a point with coordinates below the field prime
// that satisfies the curve equation is a valid public key.
static bool p256(const uint8_t *p) {
  static _Thread_local EC_KEY *k;
  static _Thread_local EC_POINT *q;
  if (!k) {
    k = EC_KEY_new_by_curve_name(NID_X9_62_prime256v1);
    if (!k || !(q = EC_POINT_new(EC_KEY_get0_group(k))))
      abort();
  }
  if (!below(p + 96, P256_PRIME) || !below(p + 128, P256_PRIME))
    return false;
  ECDSA_SIG *s = ECDSA_SIG_new();
  BIGNUM *x = BN_bin2bn(p + 96, 32, NULL), *y = BN_bin2bn(p + 128, 32, NULL);
  if (!s || !x || !y ||
      !ECDSA_SIG_set0(s, BN_bin2bn(p + 32, 32, NULL),
                      BN_bin2bn(p + 64, 32, NULL)))
    abort();
  bool ok = EC_POINT_set_affine_coordinates(EC_KEY_get0_group(k), q, x, y,
                                            NULL) &&
            EC_KEY_set_public_key(k, q) && ECDSA_do_verify(p, 32, s, k) == 1;
  BN_free(x);
  BN_free(y);
  ECDSA_SIG_free(s);
  return ok;
}

#define BAD (-1)
#define PAY(x)                                                                 \
  do {                                                                         \
    W charge_ = (x);                                                           \
    if (charge_ > (W)(uint64_t)gas)                                            \
      return BAD;                                                              \
    gas -= (int64_t)charge_;                                                   \
  } while (0)
#define OUT(p, n)                                                              \
  do {                                                                         \
    buf_put(out, p, n);                                                        \
    return gas;                                                                \
  } while (0)

// Big-endian u32 from the first 4 bytes.
static uint32_t be32(const uint8_t *p) {
  return (uint32_t)p[0] << 24 | (uint32_t)p[1] << 16 | (uint32_t)p[2] << 8 |
         p[3];
}

// Length field: true if the 32-byte big-endian value fits in uint32.
static bool len32(const uint8_t *p, uint64_t *v) {
  if (!zero(p, 28)) {
    *v = UINT64_MAX;
    return false;
  }
  *v = be32(p + 28);
  return true;
}

static int64_t modexp(int h, const uint8_t *in, size_t n, int64_t gas,
                      const uint8_t *buf, Buf *out) {
  uint64_t b, e, m;
  bool fb = len32(buf, &b), fe = len32(buf + 32, &e), fm = len32(buf + 64, &m);
  bool fits = fb && fe && fm;
  // Osaka bounds each length by 1024; values that overflow u32 exceed it.
  if (h >= Osaka && (b > 1024 || e > 1024 || m > 1024))
    return BAD;
  if (h < Osaka && zero(buf, 32) && zero(buf + 64, 32)) {
    PAY(h >= Berlin ? 200 : 0);
    OUT(NULL, 0);
  }
  if (!fits)
    return BAD;
  // Bit length of the first min(e, 32) exponent bytes, minus one.
  unsigned head_bits = 0;
  size_t take = (size_t)MIN(e, 32);
  for (size_t i = 0; i < take; i++) {
    size_t j = 96 + (size_t)b + i;
    uint8_t byte = j < n ? in[j] : 0;
    if (byte) {
      head_bits = (unsigned)(8 * (take - i - 1)) + 32 - __builtin_clz(byte);
      break;
    }
  }
  W it = (e > 32 ? (W)(e - 32) * (h >= Osaka ? 16 : 8) : 0) +
         (head_bits ? head_bits - 1 : 0);
  if (!it)
    it = 1;
  W nn = b > m ? b : m, z = (nn + 7) >> 3, fee;
  if (h >= Osaka) {
    fee = (nn <= 32 ? 16 : 2 * z * z) * it;
    if (fee < 500)
      fee = 500;
  } else if (h >= Berlin) {
    fee = z * z * it / 3;
    if (fee < 200)
      fee = 200;
  } else {
    W c = nn <= 64     ? nn * nn
          : nn <= 1024 ? (nn * nn >> 2) + 96 * nn - 3072
                       : (nn * nn >> 4) + 480 * nn - 199680;
    fee = c * it / 20;
  }
  PAY(fee);
  if (!m)
    OUT(NULL, 0);
  buf_reserve(out, m);
  uint8_t *o = out->p + out->n;
  memset(o, 0, m);
  if (96 + b + e < n) {
    mpz_t t[3];
    size_t pos = 96, lens[] = {(size_t)b, (size_t)e, (size_t)m};
    for (int i = 0; i < 3; i++) {
      size_t len = lens[i], have = pos < n ? MIN(len, n - pos) : 0;
      mpz_init(t[i]);
      if (have)
        mpz_import(t[i], have, 1, 1, 1, 0, in + pos);
      mpz_mul_2exp(t[i], t[i], 8 * (len - have));
      pos += len;
    }
    if (mpz_sgn(t[2])) {
      mpz_powm(t[0], t[0], t[1], t[2]);
      size_t sz = (mpz_sizeinbase(t[0], 2) + 7) / 8;
      if (mpz_sgn(t[0]))
        mpz_export(o + (size_t)m - sz, NULL, 1, 1, 1, 0, t[0]);
    }
    for (int i = 0; i < 3; i++)
      mpz_clear(t[i]);
  }
  out->n += m;
  return gas;
}

static void blake(uint8_t *out, const uint8_t *p, uint32_t rounds) {
  static const uint64_t iv[] = {0x6a09e667f3bcc908, 0xbb67ae8584caa73b,
                                0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
                                0x510e527fade682d1, 0x9b05688c2b3e6c1f,
                                0x1f83d9abfb41bd6b, 0x5be0cd19137e2179};
  static const uint8_t sigma[10][16] = {
      {0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15},
      {14, 10, 4, 8, 9, 15, 13, 6, 1, 12, 0, 2, 11, 7, 5, 3},
      {11, 8, 12, 0, 5, 2, 15, 13, 10, 14, 3, 6, 7, 1, 9, 4},
      {7, 9, 3, 1, 13, 12, 11, 14, 2, 6, 5, 10, 4, 0, 15, 8},
      {9, 0, 5, 7, 2, 4, 10, 15, 14, 1, 11, 12, 6, 8, 3, 13},
      {2, 12, 6, 10, 0, 11, 8, 3, 4, 13, 7, 5, 15, 14, 1, 9},
      {12, 5, 1, 15, 14, 13, 4, 10, 0, 7, 6, 3, 9, 2, 8, 11},
      {13, 11, 7, 14, 12, 1, 3, 9, 5, 0, 15, 4, 8, 6, 2, 10},
      {6, 15, 14, 9, 11, 3, 0, 8, 12, 2, 13, 7, 1, 4, 10, 5},
      {10, 2, 8, 4, 7, 6, 1, 5, 15, 11, 9, 14, 3, 12, 13, 0}};
  uint64_t h[8], v[16], m[16], t[2];
  memcpy(h, p + 4, 64);
  memcpy(m, p + 68, 128);
  memcpy(t, p + 196, 16);
  memcpy(v, h, 64);
  memcpy(v + 8, iv, 64);
  v[12] ^= t[0];
  v[13] ^= t[1];
  if (p[212])
    v[14] = ~v[14];
#define ROR(x, k) (((x) >> (k)) | ((x) << (64 - (k))))
  for (uint32_t i = 0; i < rounds; i++) {
    const uint8_t *s = sigma[i % 10];
    for (int j = 0; j < 8; j++) {
      int a = j % 4, b = 4 + (a + (j >= 4)) % 4, c = 8 + (a + 2 * (j >= 4)) % 4,
          d = 12 + (a + 3 * (j >= 4)) % 4;
      v[a] += v[b] + m[s[j * 2]];
      v[d] = ROR(v[d] ^ v[a], 32);
      v[c] += v[d];
      v[b] = ROR(v[b] ^ v[c], 24);
      v[a] += v[b] + m[s[j * 2 + 1]];
      v[d] = ROR(v[d] ^ v[a], 16);
      v[c] += v[d];
      v[b] = ROR(v[b] ^ v[c], 63);
    }
  }
#undef ROR
  for (int i = 0; i < 8; i++)
    h[i] ^= v[i] ^ v[i + 8];
  memcpy(out, h, 64);
}

// ---- BN254 (mcl) ----
static pthread_once_t bn_once = PTHREAD_ONCE_INIT, kzg_once = PTHREAD_ONCE_INIT;
static void init_bn(void) {
  if (mclBn_init(MCL_BN_SNARK1, MCLBN_COMPILED_TIME_VAR))
    abort();
  mclBn_verifyOrderG2(0); // g2() checks the subgroup explicitly
}
static const uint8_t BN_P[32] = {
    0x30, 0x64, 0x4e, 0x72, 0xe1, 0x31, 0xa0, 0x29, 0xb8, 0x50, 0x45,
    0xb6, 0x81, 0x81, 0x58, 0x5d, 0x97, 0x81, 0x6a, 0x91, 0x68, 0x71,
    0xca, 0x8d, 0x3c, 0x20, 0x8c, 0x16, 0xd8, 0x7c, 0xfd, 0x47};
static bool fp(mclBnFp *x, const uint8_t *p) {
  return below(p, BN_P) && !mclBnFp_setBigEndianMod(x, p, 32);
}
static bool g1(mclBnG1 *q, const uint8_t *p) {
  if (zero(p, 64)) {
    mclBnG1_clear(q);
    return true;
  }
  mclBnFp_setInt(&q->z, 1);
  return fp(&q->x, p) && fp(&q->y, p + 32) && mclBnG1_isValid(q);
}
static bool g2(mclBnG2 *q, const uint8_t *p) {
  if (zero(p, 128)) {
    mclBnG2_clear(q);
    return true;
  }
  mclBnFp2_clear(&q->z);
  mclBnFp_setInt(&q->z.d[0], 1);
  return fp(&q->x.d[1], p) && fp(&q->x.d[0], p + 32) &&
         fp(&q->y.d[1], p + 64) && fp(&q->y.d[0], p + 96) &&
         mclBnG2_isValid(q) && mclBnG2_isValidOrder(q);
}

static int64_t bn(int h, int id, const uint8_t *in, size_t n, int64_t gas,
                  const uint8_t *buf, Buf *out) {
  pthread_once(&bn_once, init_bn);
  bool cheap = h >= Istanbul;
  uint8_t o[64] = {0};
  mclBnG1 a, b;
  if (id == 8) {
    if (n % 192)
      return BAD;
    PAY((W)(cheap ? 45000 : 100000) + (W)(cheap ? 34000 : 80000) * (n / 192));
    size_t pairs = 0;
    mclBnG1 *ps = malloc((n / 192 + 1) * sizeof(mclBnG1));
    mclBnG2 *qs = malloc((n / 192 + 1) * sizeof(mclBnG2));
    if (!ps || !qs)
      abort();
    for (size_t i = 0; i < n; i += 192) {
      if (!g1(&ps[pairs], in + i) || !g2(&qs[pairs], in + i + 64)) {
        free(ps);
        free(qs);
        return BAD;
      }
      pairs += !mclBnG1_isZero(&ps[pairs]) && !mclBnG2_isZero(&qs[pairs]);
    }
    mclBnGT acc;
    mclBnGT_setInt(&acc, 1);
    if (pairs) {
      mclBn_millerLoopVec(&acc, ps, qs, pairs);
      mclBn_finalExp(&acc, &acc);
    }
    free(ps);
    free(qs);
    o[31] = (uint8_t)mclBnGT_isOne(&acc);
    OUT(o, 32);
  }
  PAY(id == 6 ? (cheap ? 150 : 500) : (cheap ? 6000 : 40000));
  if (!g1(&a, buf))
    return BAD;
  if (id == 6) {
    if (!g1(&b, buf + 64))
      return BAD;
    mclBnG1_add(&a, &a, &b);
  } else {
    mclBnFr scalar;
    if (mclBnFr_setBigEndianMod(&scalar, buf + 64, 32))
      return BAD;
    mclBnG1_mul(&a, &a, &scalar);
  }
  if (!mclBnG1_isZero(&a)) {
    mclBnG1_normalize(&a, &a);
    uint8_t le[64];
    if (mclBnFp_serialize(le, 32, &a.x) != 32 ||
        mclBnFp_serialize(le + 32, 32, &a.y) != 32)
      abort();
    for (int i = 0; i < 64; i++)
      o[i] = le[i ^ 31];
  }
  OUT(o, 64);
}

// ---- KZG (c-kzg) ----
// The packaged c-kzg archive omits the setup headers. Keep the settings
// opaque and aligned for the library's process lifetime.
static _Alignas(64) uint8_t settings[65536];
extern int load_trusted_setup_file(void *, FILE *, uint64_t);
extern int verify_kzg_proof(bool *, const void *, const void *, const void *,
                            const void *, const void *);
static void init_kzg(void) {
  const char *path = getenv("GUILLOTINE_TRUSTED_SETUP");
  FILE *f = fopen(path ? path : "/opt/evm-deps/trusted_setup.txt", "r");
  if (!f || load_trusted_setup_file(settings, f, 0) || fclose(f)) {
    fprintf(stderr, "cannot load the KZG trusted setup\n");
    abort();
  }
}

// ---- BLS12-381 (blst) ----
static bool field(blst_fp *x, const uint8_t *p) {
  uint8_t b[48];
  blst_fp_from_bendian(x, p + 16);
  blst_bendian_from_fp(b, x);
  return zero(p, 16) && !memcmp(b, p + 16, 48);
}
static bool point1(blst_p1 *q, const uint8_t *p, bool sub) {
  blst_p1_affine t;
  if (!field(&t.x, p) || !field(&t.y, p + 64))
    return false;
  blst_p1_from_affine(q, &t);
  return blst_p1_on_curve(q) && (!sub || blst_p1_in_g1(q));
}
static bool field2(blst_fp2 *x, const uint8_t *p) {
  return field(&x->fp[0], p) && field(&x->fp[1], p + 64);
}
static bool point2(blst_p2 *q, const uint8_t *p, bool sub) {
  blst_p2_affine t;
  if (!field2(&t.x, p) || !field2(&t.y, p + 128))
    return false;
  blst_p2_from_affine(q, &t);
  return blst_p2_on_curve(q) && (!sub || blst_p2_in_g2(q));
}
static const unsigned short G1_DISCOUNT_TABLE[128] = {
    1000, 949, 848, 797, 764, 750, 738, 728, 719, 712, 705, 698, 692, 687, 682,
    677,  673, 669, 665, 661, 658, 654, 651, 648, 645, 642, 640, 637, 635, 632,
    630,  627, 625, 623, 621, 619, 617, 615, 613, 611, 609, 608, 606, 604, 603,
    601,  599, 598, 596, 595, 593, 592, 591, 589, 588, 586, 585, 584, 582, 581,
    580,  579, 577, 576, 575, 574, 573, 572, 570, 569, 568, 567, 566, 565, 564,
    563,  562, 561, 560, 559, 558, 557, 556, 555, 554, 553, 552, 551, 550, 549,
    548,  547, 547, 546, 545, 544, 543, 542, 541, 540, 540, 539, 538, 537, 536,
    536,  535, 534, 533, 532, 532, 531, 530, 529, 528, 528, 527, 526, 525, 525,
    524,  523, 522, 522, 521, 520, 520, 519};
static const unsigned short G2_DISCOUNT_TABLE[128] = {
    1000, 1000, 923, 884, 855, 832, 812, 796, 782, 770, 759, 749, 740, 732, 724,
    717,  711,  704, 699, 693, 688, 683, 679, 674, 670, 666, 663, 659, 655, 652,
    649,  646,  643, 640, 637, 634, 632, 629, 627, 624, 622, 620, 618, 615, 613,
    611,  609,  607, 606, 604, 602, 600, 598, 597, 595, 593, 592, 590, 589, 587,
    586,  584,  583, 582, 580, 579, 578, 576, 575, 574, 573, 571, 570, 569, 568,
    567,  566,  565, 563, 562, 561, 560, 559, 558, 557, 556, 555, 554, 553, 552,
    552,  551,  550, 549, 548, 547, 546, 545, 545, 544, 543, 542, 541, 541, 540,
    539,  538,  537, 537, 536, 535, 535, 534, 533, 532, 532, 531, 530, 530, 529,
    528,  528,  527, 526, 526, 525, 524, 524};

static int64_t bls(int id, const uint8_t *p, size_t n, int64_t gas, Buf *out) {
  uint8_t o[256] = {0};
  blst_p1 a = {0}, b;
  blst_p2 c = {0}, d;
  if (!n)
    return BAD;
  if (id == 11) {
    PAY(375);
    if (n != 256 || !point1(&a, p, false) || !point1(&b, p + 128, false))
      return BAD;
    blst_p1_add_or_double(&a, &a, &b);
  }
  if (id == 13) {
    PAY(600);
    if (n != 512 || !point2(&c, p, false) || !point2(&d, p + 256, false))
      return BAD;
    blst_p2_add_or_double(&c, &c, &d);
  }
  if (id == 12 || id == 14) {
    size_t step = id == 12 ? 160 : 288, k = n / step;
    if (n % step)
      return BAD;
    PAY((W)k * (id == 12 ? 12000 : 22500) *
        (id == 12 ? G1_DISCOUNT_TABLE : G2_DISCOUNT_TABLE)[MIN(k, 128) - 1] /
        1000);
    for (size_t i = 0; i < n; i += step) {
      blst_scalar s;
      blst_scalar_from_bendian(&s, p + i + step - 32);
      if (id == 12) {
        if (!point1(&b, p + i, true))
          return BAD;
        blst_p1_mult(&b, &b, s.b, 256);
        blst_p1_add_or_double(&a, &a, &b);
      } else {
        if (!point2(&d, p + i, true))
          return BAD;
        blst_p2_mult(&d, &d, s.b, 256);
        blst_p2_add_or_double(&c, &c, &d);
      }
    }
  }
  if (id == 15) {
    if (n % 384)
      return BAD;
    PAY(37700 + (W)32600 * (n / 384));
    blst_fp12 acc = *blst_fp12_one(), t;
    for (size_t i = 0; i < n; i += 384) {
      if (!point1(&b, p + i, true) || !point2(&d, p + i + 128, true))
        return BAD;
      if (blst_p1_is_inf(&b) || blst_p2_is_inf(&d))
        continue;
      blst_p1_affine x;
      blst_p2_affine y;
      blst_p1_to_affine(&x, &b);
      blst_p2_to_affine(&y, &d);
      blst_miller_loop(&t, &y, &x);
      blst_fp12_mul(&acc, &acc, &t);
    }
    blst_final_exp(&acc, &acc);
    o[31] = (uint8_t)blst_fp12_is_one(&acc);
    OUT(o, 32);
  }
  if (id == 16) {
    PAY(5500);
    blst_fp x;
    if (n != 64 || !field(&x, p))
      return BAD;
    blst_map_to_g1(&a, &x, NULL);
  }
  if (id == 17) {
    PAY(23800);
    blst_fp2 x;
    if (n != 128 || !field2(&x, p))
      return BAD;
    blst_map_to_g2(&c, &x, NULL);
  }
  if (id == 11 || id == 12 || id == 16) {
    blst_p1_affine x;
    blst_p1_to_affine(&x, &a);
    blst_bendian_from_fp(o + 16, &x.x);
    blst_bendian_from_fp(o + 80, &x.y);
    OUT(o, 128);
  }
  blst_p2_affine y;
  blst_p2_to_affine(&y, &c);
  for (int i = 0; i < 2; i++) {
    blst_bendian_from_fp(o + 16 + 64 * i, &y.x.fp[i]);
    blst_bendian_from_fp(o + 144 + 64 * i, &y.y.fp[i]);
  }
  OUT(o, 256);
}

static const uint8_t BLS_MODULUS[32] = {
    0x73, 0xed, 0xa7, 0x53, 0x29, 0x9d, 0x7d, 0x48, 0x33, 0x39, 0xd8,
    0x08, 0x09, 0xa1, 0xd8, 0x05, 0x53, 0xbd, 0xa4, 0x02, 0xff, 0xfe,
    0x5b, 0xfe, 0xff, 0xff, 0xff, 0xff, 0x00, 0x00, 0x00, 0x01};

int64_t host_precompile(int h, int id, const uint8_t *p, size_t n, int64_t gas,
                        Buf *out) {
  uint8_t buf[128] = {0}, o[64] = {0};
  out->n = 0;
  if (gas < 0)
    gas = 0;
  if (n)
    memcpy(buf, p, MIN(n, 128));
  switch (id) {
  case 1: {
    PAY(3000);
    u256 v = u256_from_be(buf + 32, 32);
    if (!u256_fits64(v) || (v.w[0] != 27 && v.w[0] != 28))
      OUT(NULL, 0);
    u256 addr;
    if (!ecrecover_addr(buf, (int)v.w[0] - 27, u256_from_be(buf + 64, 32),
                        u256_from_be(buf + 96, 32), &addr))
      OUT(NULL, 0);
    u256_to_be(addr, o);
    OUT(o, 32);
  }
  case 2: {
    PAY(60 + 12 * ((n + 31) / 32));
    SHA256_CTX ctx;
    if (!SHA256_Init(&ctx) || !SHA256_Update(&ctx, p, n) || !SHA256_Final(o, &ctx))
      return BAD;
    OUT(o, 32);
  }
  case 5:
    return modexp(h, p, n, gas, buf, out);
  case 6:
  case 7:
  case 8:
    return bn(h, id, p, n, gas, buf, out);
  case 9: {
    if (n != 213 || p[212] > 1)
      return BAD;
    uint32_t rounds = be32(p);
    PAY(rounds);
    blake(o, p, rounds);
    OUT(o, 64);
  }
  case 10: {
    PAY(50000);
    if (n != 192)
      return BAD;
    SHA256(p + 96, 48, o);
    o[0] = 1;
    if (memcmp(o, p, 32))
      return BAD;
    pthread_once(&kzg_once, init_kzg);
    bool ok = false;
    if (verify_kzg_proof(&ok, p + 96, p + 32, p + 64, p + 144, settings) || !ok)
      return BAD;
    memset(o, 0, 64);
    o[30] = 0x10; // 4096 = FIELD_ELEMENTS_PER_BLOB
    memcpy(o + 32, BLS_MODULUS, 32);
    OUT(o, 64);
  }
  case 11:
  case 12:
  case 13:
  case 14:
  case 15:
  case 16:
  case 17:
    return bls(id, p, n, gas, out);
  case 256:
    PAY(6900);
    o[31] = 1;
    if (n == 160 && p256(p))
      OUT(o, 32);
    OUT(NULL, 0);
  default:
    return -2;
  }
}
