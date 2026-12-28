// guillotine_wasm_tests: host-level unit tests.
//
//   guillotine_wasm_tests            host only: u256, keccak, RLP, MPT,
//                                    precompiles, TX block encoding
//   guillotine_wasm_tests --embed    + embedding probes against the stub core
//                                    (tests/stub.wat; GUILLOTINE_WASM_DIR)
//   guillotine_wasm_tests --core     + t_op / keccak256 vectors against the
//                                    real core (build/guillotine.wasm)
#define _GNU_SOURCE
#include "json.h"
#include "names.h"
#include <blst.h>
#include <mcl/bn_c384_256.h>
#include <openssl/ec.h>
#include <openssl/obj_mac.h>
#include <openssl/sha.h>
#include <secp256k1.h>
#include <secp256k1_recovery.h>
#include <stdio.h>
#include <string.h>
#include <time.h>

static int checks, failures;
#define CHECK(c)                                                               \
  do {                                                                         \
    checks++;                                                                  \
    if (!(c)) {                                                                \
      failures++;                                                              \
      fprintf(stderr, "FAIL %s:%d: %s\n", __FILE__, __LINE__, #c);             \
    }                                                                          \
  } while (0)

static void unhex(const char *s, Buf *b) {
  if (!jbytes(s, b)) {
    fprintf(stderr, "bad hex in test: %s\n", s);
    exit(2);
  }
}
static bool eqhex(const uint8_t *p, size_t n, const char *hex) {
  Buf b = {0};
  unhex(hex, &b);
  bool ok = b.n == n && (!n || !memcmp(b.p, p, n));
  buf_free(&b);
  return ok;
}
static u256 H(const char *s) {
  u256 v;
  if (!u256_parse_hex(s, &v))
    exit(2);
  return v;
}

// ABI layout sanity: blocks fit their windows and records are consistent.
_Static_assert(ENV_TRACE_MODE + 4 <= TX_BASE, "ENV block overflows");
_Static_assert(TX_BLOB_COUNT + 4 <= RES_BASE, "TX block overflows");
_Static_assert(AUTH_VALID + 4 <= AUTH_SIZE, "AUTH record overflows");
_Static_assert(A_SLOTS + 4 <= A_SIZE && S_NEXT + 4 <= S_SIZE, "records");
_Static_assert(IO_LOAD_CODE < IO_OUT && IO_OUT + 64 == IO_BASE + IO_SIZE, "IO");

static void test_u256(void) {
  u256 v;
  CHECK(u256_parse_hex("0x0123456789abcdefFEDCBA9876543210", &v));
  CHECK(v.w[0] == 0xfedcba9876543210ULL && v.w[1] == 0x0123456789abcdefULL &&
        !v.w[2] && !v.w[3]);
  CHECK(!u256_parse_hex("0x12g", &v));
  CHECK(u256_parse_hex(NULL, &v) && u256_is_zero(v));
  CHECK(u256_parse_hex("0x", &v) && u256_is_zero(v));
  // 65 digits wrap modulo 2^256 like guillotine-c hex().
  CHECK(u256_parse_hex("0x1" "0000000000000000000000000000000000000000000000000000000000000005", &v) &&
        u256_eq(v, u256_u64(5)));
  uint8_t be[32], m[32];
  u256 x = H("0x0102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20");
  u256_to_be(x, be);
  CHECK(be[0] == 1 && be[31] == 0x20 && be[8] == 9);
  CHECK(u256_eq(u256_from_be(be, 32), x));
  CHECK(u256_eq(u256_from_be(be + 30, 2), u256_u64(0x1f20)));
  CHECK(u256_be_min(u256_u64(0), m) == 0);
  CHECK(u256_be_min(u256_u64(0x1234), m) == 2 && m[0] == 0x12 && m[1] == 0x34);
  char hex[67];
  u256_to_hex(u256_u64(0), hex);
  CHECK(!strcmp(hex, "0x0"));
  u256_to_hex(H("0x00ff"), hex);
  CHECK(!strcmp(hex, "0xff"));
  u256_to_hex(x, hex);
  CHECK(!strcmp(hex, "0x102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f20"));
  CHECK(u256_cmp(u256_u64(1), H("0x10000000000000000")) < 0);
  CHECK(u256_eq(u256_mask160(H("0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff")),
                H("0xffffffffffffffffffffffffffffffffffffffff")));
  uint8_t le[32];
  u256_store_le(le, u256_u64(0x0102));
  CHECK(le[0] == 2 && le[1] == 1 && !le[8]);
}

static void test_keccak(void) {
  uint8_t h[32];
  keccak256(NULL, 0, h);
  CHECK(eqhex(h, 32, "c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470"));
  keccak256("abc", 3, h);
  CHECK(eqhex(h, 32, "4e03657aea45a94fc7d47ba826c8d667c0d1e6e33a64a036ec44f58fa12d6c45"));
  // keccak(rlp([])) = empty logs hash; keccak(0x80) = empty trie root.
  keccak256("\xc0", 1, h);
  CHECK(eqhex(h, 32, "1dcc4de8dec75d7aab85b567b6ccd41ad312451b948a7413f0a142fd40d49347"));
  CHECK(u256_eq(create_address(u256_u64(0), u256_u64(0)),
                H("0xbd770416a3345f91e4b34576cb804a576fa48eb1")));
}

static void test_rlp(void) {
  Buf b = {0};
  rlp_wrap(&b, (const uint8_t *)"dog", 3, false);
  CHECK(eqhex(b.p, b.n, "83646f67"));
  b.n = 0;
  rlp_wrap(&b, (const uint8_t *)"\x05", 1, false);
  CHECK(eqhex(b.p, b.n, "05"));
  b.n = 0;
  rlp_wrap(&b, (const uint8_t *)"\x80", 1, false);
  CHECK(eqhex(b.p, b.n, "8180"));
  b.n = 0;
  rlp_uint(&b, u256_u64(0));
  rlp_uint(&b, u256_u64(15));
  rlp_uint(&b, u256_u64(1024));
  CHECK(eqhex(b.p, b.n, "800f820400"));
  Buf l = {0};
  rlp_wrap(&l, (const uint8_t *)"\x83" "cat" "\x83" "dog", 8, true);
  CHECK(eqhex(l.p, l.n, "c88363617483646f67"));
  // 56-byte string takes a long-form header.
  uint8_t s56[56];
  memset(s56, 'a', 56);
  b.n = 0;
  rlp_wrap(&b, s56, 56, false);
  CHECK(b.n == 58 && b.p[0] == 0xb8 && b.p[1] == 56);
  // Decode round trip and canonicality checks.
  const uint8_t *p = l.p, *out;
  size_t n = l.n, on;
  CHECK(rlp_item(&p, &n, &out, &on, true) && on == 8 && n == 0);
  const uint8_t *q = out;
  size_t qn = on;
  CHECK(rlp_item(&q, &qn, &out, &on, false) && on == 3 && !memcmp(out, "cat", 3));
  p = (const uint8_t *)"\xb8\x05hello";
  n = 7;
  CHECK(!rlp_item(&p, &n, &out, &on, false)); // non-canonical long form
  p = (const uint8_t *)"\x83" "ab";
  n = 3;
  CHECK(!rlp_item(&p, &n, &out, &on, false)); // truncated
  buf_free(&b);
  buf_free(&l);
}

static void trie_of(const char *const *kv, size_t n, uint8_t out[32]) {
  TriePair p[8];
  for (size_t i = 0; i < n; i++)
    p[i] = (TriePair){(const uint8_t *)kv[2 * i], strlen(kv[2 * i]),
                      (const uint8_t *)kv[2 * i + 1], strlen(kv[2 * i + 1])};
  trie_root(p, n, out);
}

static void test_trie(void) {
  uint8_t r[32];
  trie_root(NULL, 0, r);
  CHECK(eqhex(r, 32, "56e81f171bcc55a6ff8345e692c0f86e5b48e01b996cadc001622fb5e363b421"));
  // ethereum/tests TrieTests trieanyorder.json "puppy" and "dogs".
  const char *puppy[] = {"doe", "reindeer", "dog", "puppy", "dogglesworth",
                         "cat"};
  trie_of(puppy, 3, r);
  CHECK(eqhex(r, 32, "8aad789dff2f538bca5d8ea56e8abe10f4c7ba3a5dea95fea4cd6e7c3a1168d3"));
  const char *dogs[] = {"horse", "stallion", "doge", "coin", "do", "verb",
                        "dog", "puppy"};
  trie_of(dogs, 4, r);
  CHECK(eqhex(r, 32, "5991bb8c6514148a29db676a14ac506cd2cd5775ace63c30a4fe457715e9ac84"));
  // Single empty account: secure-trie root over keccak(address).
  uint8_t ab[32] = {0}, key[32], sroot[32], chash[32];
  trie_root(NULL, 0, sroot);
  keccak256(NULL, 0, chash);
  keccak256(ab + 12, 20, key);
  Buf v = {0};
  account_rlp(&v, u256_u64(0), u256_u64(0), sroot, chash);
  CHECK(v.n == 70 && v.p[0] == 0xf8 && v.p[1] == 68);
  buf_free(&v);
}

// ---- Precompiles ----
static int64_t pc(int fork, int id, const Buf *in, int64_t gas, Buf *out) {
  return host_precompile(fork, id, in->p, in->n, gas, out);
}

static void put32be(Buf *b, u256 v) {
  uint8_t w[32];
  u256_to_be(v, w);
  buf_put(b, w, 32);
}

static void test_ecrecover(void) {
  secp256k1_context *ctx = secp256k1_context_create(SECP256K1_CONTEXT_NONE);
  uint8_t key[32] = {0}, hash[32], sig[64];
  key[31] = 1;
  keccak256("hello", 5, hash);
  secp256k1_ecdsa_recoverable_signature rs;
  int recid;
  CHECK(secp256k1_ecdsa_sign_recoverable(ctx, &rs, hash, key, NULL, NULL));
  secp256k1_ecdsa_recoverable_signature_serialize_compact(ctx, sig, &recid, &rs);
  Buf in = {0}, out = {0};
  buf_put(&in, hash, 32);
  put32be(&in, u256_u64(27 + (uint64_t)recid));
  buf_put(&in, sig, 64);
  CHECK(pc(Osaka, 1, &in, 3000, &out) == 0);
  CHECK(eqhex(out.p, out.n, "0000000000000000000000007e5f4552091a69125d5dfcb7b8c2659029395bdf"));
  CHECK(pc(Osaka, 1, &in, 2999, &out) == -1);
  in.p[63] = 29; // v not 27/28: success, empty output
  CHECK(pc(Osaka, 1, &in, 5000, &out) == 2000 && out.n == 0);
  u256 who;
  CHECK(ecrecover_addr(hash, recid, u256_from_be(sig, 32),
                       u256_from_be(sig + 32, 32), &who) &&
        u256_eq(who, H("0x7e5f4552091a69125d5dfcb7b8c2659029395bdf")));
  buf_free(&in);
  buf_free(&out);
  secp256k1_context_destroy(ctx);
}

static void test_modexp(void) {
  Buf in = {0}, out = {0};
  put32be(&in, u256_u64(1));
  put32be(&in, u256_u64(1));
  put32be(&in, u256_u64(2));
  buf_put(&in, "\x02\x0a\x03\xe8", 4); // 2^10 mod 1000
  CHECK(pc(Osaka, 5, &in, 1000, &out) == 500 && eqhex(out.p, out.n, "0018"));
  CHECK(pc(Berlin, 5, &in, 1000, &out) == 800 && eqhex(out.p, out.n, "0018"));
  CHECK(pc(Byzantium, 5, &in, 1000, &out) == 1000); // (2*2*3)/20 = 0
  CHECK(pc(Osaka, 5, &in, 499, &out) == -1);
  // A 40-byte zero exponent: iterations come from the length alone.
  Buf in2 = {0};
  put32be(&in2, u256_u64(1));
  put32be(&in2, u256_u64(40)); // 8 bytes beyond 32: (40-32)*8 + 0
  put32be(&in2, u256_u64(1));
  buf_byte(&in2, 3);
  for (int i = 0; i < 40; i++)
    buf_byte(&in2, 0);
  buf_byte(&in2, 7);
  // Berlin: z=1, it = 8*8 = 64 -> 64/3 = 21 -> min 200. 3^0 mod 7 = 1.
  CHECK(pc(Berlin, 5, &in2, 10000, &out) == 9800 && eqhex(out.p, out.n, "01"));
  // Osaka: it = 8*16 = 128, 16*128 = 2048.
  CHECK(pc(Osaka, 5, &in2, 10000, &out) == 10000 - 2048);
  // b = m = 0 before Osaka: flat 200 (Berlin) and empty output.
  Buf z = {0};
  put32be(&z, u256_u64(0));
  put32be(&z, u256_u64(5));
  put32be(&z, u256_u64(0));
  CHECK(pc(Prague, 5, &z, 1000, &out) == 800 && out.n == 0);
  // Osaka bounds lengths at 1024 bytes.
  Buf big = {0};
  put32be(&big, u256_u64(1025));
  put32be(&big, u256_u64(1));
  put32be(&big, u256_u64(1));
  CHECK(pc(Osaka, 5, &big, 1 << 30, &out) == -1);
  buf_free(&in);
  buf_free(&in2);
  buf_free(&z);
  buf_free(&big);
  buf_free(&out);
}

static void test_bn(void) {
  Buf in = {0}, out = {0}, out2 = {0};
  put32be(&in, u256_u64(1));
  put32be(&in, u256_u64(2));
  put32be(&in, u256_u64(1));
  put32be(&in, u256_u64(2));
  CHECK(pc(Istanbul, 6, &in, 1000, &out) == 850);
  CHECK(out.n == 64 && eqhex(out.p, 32, "030644e72e131a029b85045b68181585d97816a916871ca8d3c208c16d87cfd3"));
  Buf mul = {0};
  put32be(&mul, u256_u64(1));
  put32be(&mul, u256_u64(2));
  put32be(&mul, u256_u64(2));
  CHECK(pc(Istanbul, 7, &mul, 10000, &out2) == 4000);
  CHECK(out.n == out2.n && !memcmp(out.p, out2.p, out.n));
  CHECK(pc(Byzantium, 7, &mul, 40000, &out2) == 0);
  in.p[63] = 3; // (1, 3) is not on the curve
  CHECK(pc(Istanbul, 6, &in, 1000, &out) == -1);
  Buf empty = {0};
  CHECK(pc(Istanbul, 8, &empty, 50000, &out) == 5000 && out.n == 32 && out.p[31] == 1);
  // e(G1, G2) * e(-G1, G2) == 1 with the EIP-197 G2 generator.
  Buf pair = {0};
  const char *g2 =
      "198e9393920d483a7260bfb731fb5d25f1aa493335a9e71297e485b7aef312c2"
      "1800deef121f1e76426a00665e5c4479674322d4f75edadd46debd5cd992f6ed"
      "090689d0585ff075ec9e99ad690c3395bc4b313370b38ef355acdadcd122975b"
      "12c85ea5db8c6deb4aab71808dcb408fe3d1e7690c43d37b4ce6cc0166fa7daa";
  Buf q = {0};
  unhex(g2, &q);
  put32be(&pair, u256_u64(1));
  put32be(&pair, u256_u64(2));
  buf_put(&pair, q.p, q.n);
  put32be(&pair, u256_u64(1));
  put32be(&pair, H("0x30644e72e131a029b85045b68181585d97816a916871ca8d3c208c16d87cfd45"));
  buf_put(&pair, q.p, q.n);
  CHECK(pc(Istanbul, 8, &pair, 200000, &out) == 200000 - 45000 - 2 * 34000 &&
        out.n == 32 && out.p[31] == 1);
  pair.n -= 192; // e(G1, G2) alone is not one
  CHECK(pc(Istanbul, 8, &pair, 200000, &out) >= 0 && out.p[31] == 0);
  buf_free(&in);
  buf_free(&mul);
  buf_free(&empty);
  buf_free(&pair);
  buf_free(&q);
  buf_free(&out);
  buf_free(&out2);
}

static void test_blake(void) {
  static const uint64_t iv[8] = {0x6a09e667f3bcc908, 0xbb67ae8584caa73b,
                                 0x3c6ef372fe94f82b, 0xa54ff53a5f1d36f1,
                                 0x510e527fade682d1, 0x9b05688c2b3e6c1f,
                                 0x1f83d9abfb41bd6b, 0x5be0cd19137e2179};
  uint8_t in[213] = {0};
  in[3] = 12;
  uint64_t h[8];
  memcpy(h, iv, 64);
  h[0] ^= 0x01010040; // digest length 64, fanout 1, depth 1
  memcpy(in + 4, h, 64);
  memcpy(in + 68, "abc", 3);
  in[196] = 3; // t0 = 3 (little-endian)
  in[212] = 1; // final block
  Buf b = {0}, out = {0};
  buf_put(&b, in, 213);
  // BLAKE2b-512("abc") (EIP-152 test vector 5)
  CHECK(pc(Osaka, 9, &b, 100, &out) == 88);
  CHECK(eqhex(out.p, out.n, "ba80a53f981c4d0d6a2797b69f12f6e94c212f14685ac4b74b12bb6fdbffa2d17d87c5392aab792dc252d5de4533cc9518d38aa8dbf1925ab92386edd4009923"));
  b.p[212] = 2;
  CHECK(pc(Osaka, 9, &b, 100, &out) == -1);
  b.p[212] = 1;
  b.n = 212;
  CHECK(pc(Osaka, 9, &b, 100, &out) == -1);
  buf_free(&b);
  buf_free(&out);
}

static void test_kzg(void) {
  // The zero polynomial: commitment and proof are the point at infinity and
  // p(z) = 0 for every z.
  uint8_t in[192] = {0}, digest[32];
  in[96] = 0xc0;  // commitment
  in[144] = 0xc0; // proof
  SHA256(in + 96, 48, digest);
  digest[0] = 1;
  memcpy(in, digest, 32);
  Buf b = {0}, out = {0};
  buf_put(&b, in, 192);
  CHECK(pc(Cancun, 10, &b, 60000, &out) == 10000 && out.n == 64 &&
        eqhex(out.p, 64, "0000000000000000000000000000000000000000000000000000000000001000"
                         "73eda753299d7d483339d80809a1d80553bda402fffe5bfeffffffff00000001"));
  b.p[95] = 1; // claim p(z) = 1
  CHECK(pc(Cancun, 10, &b, 60000, &out) == -1);
  b.p[95] = 0;
  b.p[5] ^= 1; // wrong versioned hash
  CHECK(pc(Cancun, 10, &b, 60000, &out) == -1);
  buf_free(&b);
  buf_free(&out);
}

static void fp_out(Buf *b, const blst_fp *x) {
  uint8_t w[64] = {0};
  blst_bendian_from_fp(w + 16, x);
  buf_put(b, w, 64);
}
static void g1_out(Buf *b, const blst_p1 *p) {
  blst_p1_affine a;
  blst_p1_to_affine(&a, p);
  fp_out(b, &a.x);
  fp_out(b, &a.y);
}
static void g2_out(Buf *b, const blst_p2 *p) {
  blst_p2_affine a;
  blst_p2_to_affine(&a, p);
  fp_out(b, &a.x.fp[0]);
  fp_out(b, &a.x.fp[1]);
  fp_out(b, &a.y.fp[0]);
  fp_out(b, &a.y.fp[1]);
}

static void test_bls(void) {
  Buf in = {0}, out = {0}, out2 = {0}, want = {0};
  const blst_p1 *g = blst_p1_generator();
  const blst_p2 *q = blst_p2_generator();
  blst_p1 g2x;
  blst_p1_double(&g2x, g);
  g1_out(&want, &g2x);
  g1_out(&in, g);
  g1_out(&in, g);
  CHECK(pc(Prague, 11, &in, 1000, &out) == 625 && out.n == 128 &&
        !memcmp(out.p, want.p, 128));
  Buf msm = {0};
  g1_out(&msm, g);
  put32be(&msm, u256_u64(2));
  CHECK(pc(Prague, 12, &msm, 20000, &out2) == 20000 - 12000 &&
        out2.n == 128 && !memcmp(out2.p, want.p, 128));
  // G2: add(Q, Q) == msm(Q, 2)
  Buf in2 = {0}, msm2 = {0};
  g2_out(&in2, q);
  g2_out(&in2, q);
  g2_out(&msm2, q);
  put32be(&msm2, u256_u64(2));
  CHECK(pc(Prague, 13, &in2, 1000, &out) == 400 && out.n == 256);
  CHECK(pc(Prague, 14, &msm2, 30000, &out2) == 30000 - 22500 && out2.n == 256 &&
        !memcmp(out.p, out2.p, 256));
  // e(G, Q) * e(-G, Q) == 1
  blst_p1 neg = *g;
  blst_p1_cneg(&neg, 1);
  Buf pair = {0};
  g1_out(&pair, g);
  g2_out(&pair, q);
  g1_out(&pair, &neg);
  g2_out(&pair, q);
  CHECK(pc(Prague, 15, &pair, 200000, &out) == 200000 - 37700 - 2 * 32600 &&
        out.n == 32 && out.p[31] == 1);
  Buf fp0 = {0}, fp20 = {0}, empty = {0};
  for (int i = 0; i < 64; i++)
    buf_byte(&fp0, 0);
  for (int i = 0; i < 128; i++)
    buf_byte(&fp20, 0);
  CHECK(pc(Prague, 16, &fp0, 6000, &out) == 500 && out.n == 128);
  CHECK(pc(Prague, 17, &fp20, 30000, &out) == 30000 - 23800 && out.n == 256);
  CHECK(pc(Prague, 11, &empty, 1000, &out) == -1);
  in.p[0] = 1; // nonzero top 16 bytes of a field element
  CHECK(pc(Prague, 11, &in, 1000, &out) == -1);
  Buf *all[] = {&in, &out, &out2, &want, &msm, &in2, &msm2, &pair, &fp0, &fp20};
  for (size_t i = 0; i < sizeof(all) / sizeof(*all); i++)
    buf_free(all[i]);
}

static void test_p256(void) {
  EC_KEY *k = EC_KEY_new_by_curve_name(NID_X9_62_prime256v1);
  CHECK(k && EC_KEY_generate_key(k));
  uint8_t in[160] = {0};
  SHA256((const uint8_t *)"guillotine", 10, in);
  ECDSA_SIG *sig = ECDSA_do_sign(in, 32, k);
  const BIGNUM *r, *s;
  ECDSA_SIG_get0(sig, &r, &s);
  BN_bn2binpad(r, in + 32, 32);
  BN_bn2binpad(s, in + 64, 32);
  BIGNUM *x = BN_new(), *y = BN_new();
  EC_POINT_get_affine_coordinates(EC_KEY_get0_group(k), EC_KEY_get0_public_key(k),
                                  x, y, NULL);
  BN_bn2binpad(x, in + 96, 32);
  BN_bn2binpad(y, in + 128, 32);
  Buf b = {0}, out = {0};
  buf_put(&b, in, 160);
  CHECK(pc(Osaka, 256, &b, 7000, &out) == 100 && out.n == 32 && out.p[31] == 1);
  b.p[0] ^= 1;
  CHECK(pc(Osaka, 256, &b, 7000, &out) == 100 && out.n == 0);
  CHECK(pc(Osaka, 256, &b, 6899, &out) == -1);
  BN_free(x);
  BN_free(y);
  ECDSA_SIG_free(sig);
  EC_KEY_free(k);
  buf_free(&b);
  buf_free(&out);
}

static void test_precompile_empty(void) {
  // As guillotine-c's test: empty input succeeds for ids <= 8 only.
  Buf empty = {0}, out = {0};
  int ids[] = {1, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17};
  for (size_t i = 0; i < sizeof(ids) / sizeof(*ids); i++)
    CHECK((pc(Osaka, ids[i], &empty, 100000, &out) >= 0) == (ids[i] <= 8));
  CHECK(pc(Osaka, 256, &empty, 6900, &out) == 0 && out.n == 0);
  CHECK(pc(Osaka, 2, &empty, 59, &out) == -1);
  CHECK(pc(Osaka, 2, &empty, 60, &out) == 0 && out.n == 32 &&
        eqhex(out.p, 32, "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"));
  CHECK(pc(Osaka, 4, &empty, 100000, &out) == -2);
  buf_free(&out);
}

static void test_encoding(void) {
  const char *json = "[{\"address\":\"0x00000000000000000000000000000000000000aa\","
                     "\"storageKeys\":[\"0x01\",\"0x02\"]},"
                     "{\"address\":\"0xbb\",\"storageKeys\":[]}]";
  yyjson_doc *doc = yyjson_read(json, strlen(json), 0);
  Buf b = {0};
  bool bad = false;
  uint32_t n = encode_access_list(yyjson_doc_get_root(doc), &b, &bad);
  CHECK(!bad && n == 2 && b.n == 40 + 64 + 40);
  uint64_t keys;
  memcpy(&keys, b.p + 32, 8);
  CHECK(b.p[0] == 0xaa && keys == 2 && b.p[40] == 1 && b.p[72] == 2);
  memcpy(&keys, b.p + 136, 8);
  CHECK(b.p[104] == 0xbb && keys == 0);
  yyjson_doc_free(doc);
  CHECK(jbytes("0x123", &b) && b.n == 2 && b.p[0] == 1 && b.p[1] == 0x23);
  CHECK(!jbytes("0xzz", &b));
  const char *acct = "{\"balance\":\"0x0a\",\"nonce\":\"0x01\",\"code\":\"0x6001\","
                     "\"storage\":{\"0x01\":\"0x02\"}}";
  doc = yyjson_read(acct, strlen(acct), 0);
  PreAcct a;
  CHECK(decode_account(&a, u256_u64(0xcc), yyjson_doc_get_root(doc)));
  CHECK(a.nonce == 1 && u256_eq(a.balance, u256_u64(10)) && a.code.n == 2 &&
        a.nslots == 1 && u256_eq(a.slots[1], u256_u64(2)));
  free_account(&a);
  yyjson_doc_free(doc);
  buf_free(&b);
}

// ---- Embedding probes (stub core) ----
static bool call(GW *g, const char *name, wasmtime_val_raw_t *v, size_t n) {
  return gw_call_named(g, name, v, n);
}

static void *embed_tests(void *arg) {
  (void)arg;
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  GW *g = gw_open("guillotine");
  clock_gettime(CLOCK_MONOTONIC, &t1);
  CHECK(g != NULL);
  if (!g)
    return NULL;
  fprintf(stderr, "embed: open %.1f ms, memory %llu bytes\n",
          (t1.tv_sec - t0.tv_sec) * 1e3 + (t1.tv_nsec - t0.tv_nsec) / 1e6,
          (unsigned long long)g->size);
  CHECK(g->size == (uint64_t)1 << 32);
  for (int i = 0; i < GW_EXPORT_COUNT; i++)
    CHECK(g->has[i]);
  wasmtime_val_raw_t v[6];
  CHECK(call(g, "simd_probe", v, 1) && v[0].i32 == 11);
  v[0].i64 = INT64_MIN; // 2^63 * 4 = 2^65: high half 2
  v[1].i64 = 4;
  CHECK(call(g, "mul_hi", v, 2) && v[0].i64 == 2);
  v[0].i32 = 10000000;
  v[1].i64 = 0;
  CHECK(call(g, "tail_count", v, 2) && v[0].i64 == 10000000);
  v[0].i32 = 200000; // 200k native frames
  CHECK(call(g, "recurse", v, 1) && v[0].i32 == 200000);
  // t_op ADD with carries across every limb.
  u256 max = H("0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff");
  gw_wu256(g, IO_TX, max);
  gw_wu256(g, IO_TX + 32, u256_u64(1));
  CHECK(gw_t_op(g, 1, IO_TX, IO_TX + 32, IO_TX + 64, IO_TX + 96) &&
        u256_is_zero(gw_ru256(g, IO_TX + 96)));
  gw_wu256(g, IO_TX, H("0xffffffffffffffffffffffffffffffff"));
  CHECK(gw_t_op(g, 1, IO_TX, IO_TX + 32, IO_TX + 64, IO_TX + 96) &&
        u256_eq(gw_ru256(g, IO_TX + 96), H("0x100000000000000000000000000000000")));
  // Traps: reported, instance rebuilt, next call works.
  uint8_t *before = g->base;
  CHECK(!call(g, "boom", v, 0) && strstr(g->last_error, "unreachable"));
  CHECK(g->traps == 1 && g->base != NULL);
  fprintf(stderr, "embed: base before %p after rebuild %p\n", (void *)before,
          (void *)g->base);
  CHECK(call(g, "simd_probe", v, 1) && v[0].i32 == 11);
  v[0].i32 = 2000000000; // stack overflow must trap, not crash
  CHECK(!call(g, "recurse", v, 1) && g->traps == 2);
  fprintf(stderr, "embed: overflow -> %s\n", g->last_error);
  v[0].i32 = 3000;
  CHECK(call(g, "recurse", v, 1) && v[0].i32 == 3000);
  // Host import from wasm: ecrecover through pre_passthrough.
  {
    secp256k1_context *ctx = secp256k1_context_create(SECP256K1_CONTEXT_NONE);
    uint8_t key[32] = {0}, in[128] = {0}, sig[64];
    key[31] = 1;
    keccak256("hello", 5, in);
    secp256k1_ecdsa_recoverable_signature rs;
    int recid;
    secp256k1_ecdsa_sign_recoverable(ctx, &rs, in, key, NULL, NULL);
    secp256k1_ecdsa_recoverable_signature_serialize_compact(ctx, sig, &recid, &rs);
    in[63] = (uint8_t)(27 + recid);
    memcpy(in + 64, sig, 64);
    secp256k1_context_destroy(ctx);
    gw_write(g, IO_TX, in, 128);
    gw_w32(g, ENV_FORK, Osaka);
    uint64_t counts[257] = {0};
    g->pre_counts = counts;
    v[0].i32 = 1, v[1].i32 = IO_TX, v[2].i32 = 128, v[3].i64 = 5000,
    v[4].i32 = IO_TX + 256, v[5].i32 = 32;
    CHECK(call(g, "pre_passthrough", v, 6) && v[0].i64 == 2000);
    CHECK(gw_r32(g, RES_PRE_LEN) == 32 &&
          u256_eq(u256_from_be(gw_ptr(g, IO_TX + 256, 32), 32),
                  H("0x7e5f4552091a69125d5dfcb7b8c2659029395bdf")));
    CHECK(counts[1] == 1);
    g->pre_counts = NULL;
    v[0].i32 = 4, v[1].i32 = IO_TX, v[2].i32 = 0, v[3].i64 = 5000,
    v[4].i32 = IO_TX + 256, v[5].i32 = 32;
    CHECK(!call(g, "pre_passthrough", v, 6) &&
          strstr(g->last_error, "unsupported id 4"));
    // Output larger than out_cap traps loudly.
    Buf mx = {0};
    put32be(&mx, u256_u64(1));
    put32be(&mx, u256_u64(1));
    put32be(&mx, u256_u64(2));
    buf_put(&mx, "\x02\x0a\x03\xe8", 4);
    gw_write(g, IO_TX, mx.p, mx.n);
    gw_w32(g, ENV_FORK, Osaka);
    v[0].i32 = 5, v[1].i32 = IO_TX, v[2].i32 = (int32_t)mx.n, v[3].i64 = 5000,
    v[4].i32 = IO_TX + 256, v[5].i32 = 1;
    CHECK(!call(g, "pre_passthrough", v, 6) &&
          strstr(g->last_error, "exceeds out_cap"));
    gw_write(g, IO_TX, mx.p, mx.n);
    gw_w32(g, ENV_FORK, Osaka);
    v[0].i32 = 5, v[1].i32 = IO_TX, v[2].i32 = (int32_t)mx.n, v[3].i64 = 5000,
    v[4].i32 = IO_TX + 256, v[5].i32 = 2;
    CHECK(call(g, "pre_passthrough", v, 6) && v[0].i64 == 4500 &&
          gw_r32(g, RES_PRE_LEN) == 2);
    v[0].i32 = 1, v[1].i32 = -16, v[2].i32 = 128, v[3].i64 = 5000,
    v[4].i32 = IO_TX, v[5].i32 = 32;
    CHECK(!call(g, "pre_passthrough", v, 6) &&
          strstr(g->last_error, "out of bounds"));
    buf_free(&mx);
  }
  // State loading and the state root over stub records.
  CHECK(gw_init(g));
  PreAcct a = {0};
  a.addr = H("0xaa");
  a.balance = u256_u64(7);
  a.nonce = 3;
  buf_put(&a.code, "\x60\x01", 2);
  u256 slots[4] = {u256_u64(1), u256_u64(2), u256_u64(3), u256_u64(0)};
  a.slots = slots;
  a.nslots = 2;
  CHECK(load_accounts(g, &a, 1));
  uint32_t na = 0, ns = 0, p = 0, s = 0;
  CHECK(gw_acct_count(g, &na) && na == 1 && gw_slot_count(g, &ns) && ns == 2);
  CHECK(gw_acct_at(g, 0, &p) && gw_slot_at(g, 1, &s));
  CHECK(u256_eq(gw_ru256(g, p + A_ADDR), H("0xaa")) &&
        u256_eq(gw_ru256(g, p + A_BALANCE), u256_u64(7)) &&
        gw_r64(g, p + A_NONCE) == 3 && gw_r32(g, gw_r32(g, p + A_CODE) + C_LEN) == 2);
  CHECK(gw_r32(g, s + S_ACCT) == p && u256_eq(gw_ru256(g, s + S_KEY), u256_u64(3)));
  uint8_t root[32], lh[32];
  CHECK(gw_state_root(g, Osaka, root));
  gw_w32(g, RES_LOGS_PTR, 0);
  gw_w32(g, RES_LOGS_LEN, 0);
  CHECK(gw_logs_hash(g, lh) &&
        eqhex(lh, 32, "1dcc4de8dec75d7aab85b567b6ccd41ad312451b948a7413f0a142fd40d49347"));
  // The stub reports a zero code hash; compare with the host-side formula.
  {
    uint8_t kb[32], sk[32], sroot[32], zero[32] = {0}, ab[32], key[32];
    Buf sv = {0}, av = {0};
    u256_to_be(u256_u64(1), kb);
    keccak256(kb, 32, sk);
    rlp_uint(&sv, u256_u64(2));
    TriePair sp = {sk, 32, sv.p, sv.n};
    trie_root(&sp, 1, sroot);
    account_rlp(&av, u256_u64(3), u256_u64(7), sroot, zero);
    u256_to_be(H("0xaa"), ab);
    keccak256(ab + 12, 20, key);
    TriePair ap = {key, 32, av.p, av.n};
    uint8_t want[32];
    trie_root(&ap, 1, want);
    CHECK(!memcmp(root, want, 32));
    buf_free(&sv);
    buf_free(&av);
  }
  buf_free(&a.code);
  // Bounds-checked helpers.
  CHECK(gw_ptr(g, g->size - 1, 1) && !gw_ptr(g, g->size - 1, 2) &&
        !gw_ptr(g, g->size + 1, 0));
  // Rebuild cost.
  clock_gettime(CLOCK_MONOTONIC, &t0);
  for (int i = 0; i < 20; i++)
    CHECK(gw_rebuild(g));
  clock_gettime(CLOCK_MONOTONIC, &t1);
  fprintf(stderr, "embed: rebuild %.3f ms each\n",
          ((t1.tv_sec - t0.tv_sec) * 1e3 + (t1.tv_nsec - t0.tv_nsec) / 1e6) / 20);
  CHECK(call(g, "simd_probe", v, 1) && v[0].i32 == 11);
  gw_close(g);
  // The trace variant links the extra imports.
  GW *t = gw_open("guillotine_trace");
  CHECK(t != NULL);
  gw_close(t);
  return NULL;
}

// ---- Core tests (real core) ----
// Extend freely: {opcode, a (top of stack), b, c, expected}. All values are
// hex (with or without 0x). t_op does not implement 0x14..0x19 (EQ..NOT); those
// run only through bytecode execution.
#define MAX "0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"
#define MIN "0x8000000000000000000000000000000000000000000000000000000000000000"
static const struct {
  int op;
  const char *a, *b, *c, *want;
} op_vectors[] = {
    {0x01, "1", "2", "0", "3"},
    {0x01, MAX, "1", "0", "0"},
    {0x02, "3", "5", "0", "0xf"},
    {0x02, "0x100000000000000000000000000000000", "0x100000000000000000000000000000000", "0", "0"},
    {0x02, MAX, MAX, "0", "1"},
    {0x03, "5", "3", "0", "2"},
    {0x03, "0", "1", "0", MAX},
    {0x04, "0xa", "3", "0", "3"},
    {0x04, "1", "0", "0", "0"},
    {0x04, MAX, "0x100000000000000000000000000000001", "0", "0xffffffffffffffffffffffffffffffff"},
    {0x05, "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff6", "3", "0",
     "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffd"},
    {0x05, MIN, MAX, "0", MIN},
    {0x05, "7", "0", "0", "0"},
    {0x06, "0xa", "3", "0", "1"},
    {0x06, "1", "0", "0", "0"},
    {0x07, "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff6", "3", "0", MAX},
    {0x07, "0xa", "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffd", "0", "1"},
    {0x08, MAX, MAX, "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe", "2"},
    {0x08, "1", "2", "0", "0"},
    {0x09, MAX, MAX, "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe", "1"},
    {0x0a, "2", "0xa", "0", "0x400"},
    {0x0a, "2", "0x100", "0", "0"},
    {0x0a, "0", "0", "0", "1"},
    {0x0b, "0", "0xff", "0", MAX},
    {0x0b, "0", "0x7f", "0", "0x7f"},
    {0x0b, "0x1f", "0x1234", "0", "0x1234"},
    {0x10, "1", "2", "0", "1"},
    {0x11, "1", "2", "0", "0"},
    {0x12, MAX, "0", "0", "1"},
    {0x13, "0", MAX, "0", "1"},
    {0x14, "5", "5", "0", "1"},
    {0x14, MAX, "0xfffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffe", "0", "0"},
    {0x15, "0", "0", "0", "1"},
    {0x15, MIN, "0", "0", "0"},
    {0x16, "0xf0", "0x3c", "0", "0x30"},
    {0x17, "0xf0", "0x0f", "0", "0xff"},
    {0x18, "0xff", "0x0f", "0", "0xf0"},
    {0x19, "0", "0", "0", MAX},
    {0x1a, "0x1f", "0xff", "0", "0xff"},
    {0x1a, "0", "0xff00000000000000000000000000000000000000000000000000000000000000", "0", "0xff"},
    {0x1a, "0x20", MAX, "0", "0"},
    {0x1b, "1", "1", "0", "2"},
    {0x1b, "0x100", "1", "0", "0"},
    {0x1c, "1", "2", "0", "1"},
    {0x1c, "0xff", MIN, "0", "1"},
    {0x1d, "1", MIN, "0", "0xc000000000000000000000000000000000000000000000000000000000000000"},
    {0x1d, "0x100", MAX, "0", MAX},
    {0x1d, "0x100", "1", "0", "0"},
    {0x1e, "0", "0", "0", "0x100"},
    {0x1e, "1", "0", "0", "0xff"},
    {0x1e, MIN, "0", "0", "0"},
};

static const char *vector_file;

static int run_op(GW *g, int op, u256 a, u256 b, u256 c, u256 want,
                  const char *label) {
  gw_wu256(g, IO_TX, a);
  gw_wu256(g, IO_TX + 32, b);
  gw_wu256(g, IO_TX + 64, c);
  gw_wu256(g, IO_TX + 96, u256_u64(0xdead));
  bool called = gw_t_op(g, op, IO_TX, IO_TX + 32, IO_TX + 64, IO_TX + 96);
  u256 got = called ? gw_ru256(g, IO_TX + 96) : u256_u64(0);
  checks++;
  if (called && u256_eq(got, want))
    return 0;
  failures++;
  static int printed;
  if (printed++ >= 80)
    return 1; // keep the log short; still counted
  char ha[67], hb[67], hc[67], hg[67], hw[67];
  u256_to_hex(a, ha);
  u256_to_hex(b, hb);
  u256_to_hex(c, hc);
  u256_to_hex(got, hg);
  u256_to_hex(want, hw);
  fprintf(stderr, "FAIL t_op %s op=0x%02x a=%s b=%s c=%s got=%s want=%s%s\n",
          label, op, ha, hb, hc, called ? hg : "TRAP", hw, "");
  return 1;
}

// ---- Execution-level opcode tests: each vector runs as real bytecode ----
typedef struct {
  int op;
  u256 a, b, c, want;
} Vec;

static bool t_op_supported(int op) { return op < 0x14 || op > 0x19; }
static int arity(int op) {
  return op == 0x08 || op == 0x09                 ? 3
         : op == 0x15 || op == 0x19 || op == 0x1e ? 1
                                                  : 2;
}

static void push32(Buf *c, u256 v) {
  uint8_t b[32];
  u256_to_be(v, b);
  buf_byte(c, 0x7f);
  buf_put(c, b, 32);
}
// PUSH<n> with the low n bytes of v.
static void pushn(Buf *c, u256 v, int n) {
  uint8_t b[32];
  u256_to_be(v, b);
  buf_byte(c, (uint8_t)(0x5f + n));
  buf_put(c, b + 32 - n, (size_t)n);
}
// MSTORE the top at 0 and RETURN 32 bytes.
static void ret_top(Buf *c) { buf_put(c, "\x60\x00\x52\x60\x20\x60\x00\xf3", 8); }

enum { EXEC_REINIT = 512 };
static const u256 EXEC_CALLER = {{0x1111, 0, 0, 0}}, EXEC_TO = {{0xcccc, 0, 0, 0}};

typedef struct {
  GW *g;
  int tier, since_init, trace_mode;
} Exec;

static void exec_env(Exec *x) {
  GW *g = x->g;
  gw_zero(g, ENV_BASE, TX_BASE - ENV_BASE);
  gw_wu256(g, ENV_ORIGIN, EXEC_CALLER);
  gw_wu256(g, ENV_GASLIMIT, u256_u64(1ull << 40));
  gw_wu256(g, ENV_CHAINID, u256_u64(1));
  gw_wu256(g, ENV_BLOBBASEFEE, u256_u64(1));
  gw_w32(g, ENV_FORK, Osaka);
  gw_w32(g, ENV_TIER_MODE, (uint32_t)x->tier);
  gw_w32(g, ENV_TRACE_MODE, (uint32_t)x->trace_mode);
}

// Run `code` as the callee of one message call; *out = the 32 returned bytes.
static bool exec_code(Exec *x, const Buf *code, u256 *out) {
  GW *g = x->g;
  exec_env(x);
  bool fresh = x->since_init++ >= EXEC_REINIT; // bound the persistent code cache
  if (fresh)
    x->since_init = 1;
  if (!(fresh ? gw_init(x->g) : gw_world_reset(x->g)))
    goto trap;
  exec_env(x);
  PreAcct acct[2] = {{.addr = EXEC_CALLER, .balance = u256_u64(1ull << 60)},
                     {.addr = EXEC_TO, .nonce = 1, .code = *code}};
  if (!load_accounts(g, acct, 2))
    goto trap;
  gw_zero(g, TX_BASE, RES_BASE - TX_BASE);
  gw_wu256(g, TX_GAS_LIMIT, u256_u64(10000000));
  gw_wu256(g, TX_SENDER, EXEC_CALLER);
  gw_wu256(g, TX_TO, EXEC_TO);
  gw_w32(g, TX_DATA_PTR, IO_TX);
  gw_w32(g, TX_AL_PTR, IO_TX);
  int64_t gas;
  if (!gw_bench_prepare(g, &gas) || gas < 0)
    goto trap;
  gw_zero(g, RES_BASE, 0x100);
  if (!gw_bench_call(g, gas))
    goto trap;
  uint32_t p = gw_r32(g, RES_OUT_PTR), n = gw_r32(g, RES_OUT_LEN);
  if (gw_r32(g, RES_STATUS) != 1 || n != 32 || !gw_ptr(g, p, 32))
    return false;
  *out = u256_from_be(gw_ptr(g, p, 32), 32);
  return true;
trap:
  x->since_init = EXEC_REINIT; // the instance may be fresh: init() next time
  return false;
}

typedef struct {
  int total, bad;
} Tally;

static void exec_report(Tally *t, bool ok, const char *kind, int tier, int op,
                        u256 a, u256 b, u256 c, bool ran, u256 got, u256 want) {
  t->total++;
  checks++;
  if (ok)
    return;
  t->bad++;
  failures++;
  static int printed;
  if (printed++ >= 80)
    return;
  char ha[67], hb[67], hc[67], hg[67], hw[67];
  u256_to_hex(a, ha);
  u256_to_hex(b, hb);
  u256_to_hex(c, hc);
  u256_to_hex(got, hg);
  u256_to_hex(want, hw);
  fprintf(stderr,
          "FAIL exec %s tier_mode=%d op=0x%02x(%s) a=%s b=%s c=%s got=%s "
          "want=%s\n",
          kind, tier, op, op_name((unsigned)op), ha, hb, hc,
          ran ? hg : "FAILED/TRAP", hw);
}

// Plain: PUSH32 c, PUSH32 b, PUSH32 a (as many as the op pops), OP, return.
// Fused: the same but a is pushed with PUSH1 (a < 256) or PUSH4 (a < 2^32).
static void exec_vector(Exec *x, const Vec *v, Tally *plain, Tally *fused) {
  int n = arity(v->op);
  u256 ops[3] = {v->a, v->b, v->c}, got = {{0}};
  for (int variant = 0; variant < 3; variant++) {
    int width = variant == 0 ? 32 : variant == 1 ? 1 : 4;
    if (width == 1 && (!u256_fits64(v->a) || v->a.w[0] >= 256))
      continue;
    if (width == 4 && (!u256_fits64(v->a) || v->a.w[0] >> 32))
      continue;
    Buf code = {0};
    for (int i = n - 1; i >= 1; i--)
      push32(&code, ops[i]);
    pushn(&code, v->a, width);
    buf_byte(&code, (uint8_t)v->op);
    ret_top(&code);
    bool ran = exec_code(x, &code, &got);
    exec_report(width == 32 ? plain : fused, ran && u256_eq(got, v->want),
                width == 32 ? "plain" : width == 1 ? "push1" : "push4",
                x->tier, v->op, v->a, v->b, v->c, ran, got, v->want);
    buf_free(&code);
  }
}

// JUMP/JUMPI family: [cond prefix] PUSH T, JUMPI; fall-through returns 0xaa,
// the JUMPDEST at T returns 0xbb.
static void exec_jumps(Exec *x, Tally *t) {
  static const uint64_t vals[] = {0, 1, 2, 5, 255};
  enum { DIRECT, BIG, ISZERO, LT, GT, EQ, JUMP, KINDS };
  static const int cmp_op[] = {[LT] = 0x10, [GT] = 0x11, [EQ] = 0x14};
  for (int kind = 0; kind < KINDS; kind++)
    for (int i = 0; i < 5; i++)
      for (int j = 0; j < 5; j++)
        for (int tw = 1; tw <= 2; tw++) {
          if ((kind <= ISZERO || kind == JUMP) && j) // one operand only
            continue;
          if (kind == JUMP && i)
            continue;
          uint64_t a = vals[i], b = vals[j];
          bool taken;
          Buf code = {0};
          switch (kind) {
          case DIRECT:
            pushn(&code, u256_u64(a), 1);
            taken = a;
            break;
          case BIG: // a 256-bit condition: only bit 255 (and bit 0 for odd a)
            push32(&code, (u256){{a & 1, 0, 0, a ? 1ull << 63 : 0}});
            taken = a;
            break;
          case ISZERO:
            pushn(&code, u256_u64(a), 1);
            buf_byte(&code, 0x15);
            taken = !a;
            break;
          case JUMP:
            taken = true;
            break;
          default:
            pushn(&code, u256_u64(b), 1);
            pushn(&code, u256_u64(a), 1); // a on top
            buf_byte(&code, (uint8_t)cmp_op[kind]);
            taken = kind == LT ? a < b : kind == GT ? a > b : a == b;
          }
          size_t at = code.n + 1;
          pushn(&code, u256_u64(0), tw); // target patched below
          buf_byte(&code, kind == JUMP ? 0x56 : 0x57);
          buf_put(&code, "\x60\xaa", 2);
          ret_top(&code);
          size_t target = code.n;
          buf_put(&code, "\x5b\x60\xbb", 3);
          ret_top(&code);
          code.p[at + tw - 1] = (uint8_t)target;
          u256 got = {{0}}, want = u256_u64(taken ? 0xbb : 0xaa);
          bool ran = exec_code(x, &code, &got);
          static const char *names[] = {"jumpi",    "jumpi-big", "iszero-jumpi",
                                        "lt-jumpi", "gt-jumpi",  "eq-jumpi",
                                        "jump"};
          exec_report(t, ran && u256_eq(got, want), names[kind], x->tier,
                      kind == JUMP ? 0x56 : 0x57, u256_u64(a), u256_u64(b),
                      u256_u64((uint64_t)tw), ran, got, want);
          buf_free(&code);
        }
}

typedef struct {
  uint64_t tier0, scheduled, handler[H_COUNT];
} DispatchCount;
static void count_dispatch(void *ctx, int32_t kind, int32_t id) {
  DispatchCount *d = ctx;
  if (kind == 2)
    d->tier0++;
  if (kind == 1) {
    d->scheduled++;
    if (id >= 0 && id < H_COUNT)
      d->handler[id]++;
  }
}

static long fuzz_count;
static uint64_t fuzz_seed = 1;
#include "../tests/fuzz.inc"
#include "../tests/mcopy.inc"

static void *core_tests(void *arg) {
  (void)arg;
  GW *g = gw_open("guillotine");
  CHECK(g != NULL);
  if (!g)
    return NULL;
  CHECK(gw_init(g));
  size_t nv = 0, cap = 1024;
  Vec *vs = malloc(cap * sizeof(Vec));
  for (size_t i = 0; i < sizeof(op_vectors) / sizeof(*op_vectors); i++)
    vs[nv++] = (Vec){op_vectors[i].op, H(op_vectors[i].a), H(op_vectors[i].b),
                     H(op_vectors[i].c), H(op_vectors[i].want)};
  size_t nfixed = nv;
  if (vector_file) {
    FILE *f = fopen(vector_file, "r");
    CHECK(f != NULL);
    char line[512], sa[80], sb[80], sc[80], sw[80];
    unsigned op;
    while (f && fgets(line, sizeof(line), f)) {
      if (sscanf(line, "%x %79s %79s %79s %79s", &op, sa, sb, sc, sw) != 5)
        continue;
      if (nv == cap)
        vs = realloc(vs, (cap *= 2) * sizeof(Vec));
      vs[nv++] = (Vec){(int)op, H(sa), H(sb), H(sc), H(sw)};
    }
    if (f)
      fclose(f);
  }
  // 1. t_op (helper functions) for the ops it implements.
  int bad = 0, n = 0, per_op[256] = {0}, seen[256] = {0};
  for (size_t i = 0; i < nv; i++) {
    if (!t_op_supported(vs[i].op))
      continue;
    int r = run_op(g, vs[i].op, vs[i].a, vs[i].b, vs[i].c, vs[i].want,
                   i < nfixed ? "fixed" : "file");
    n++;
    bad += r;
    seen[vs[i].op & 255]++;
    per_op[vs[i].op & 255] += r;
  }
  fprintf(stderr, "core: t_op %d vectors (%zu fixed), %d failed\n", n, nfixed,
          bad);
  for (int i = 0; i < 256; i++)
    if (per_op[i])
      fprintf(stderr, "  t_op 0x%02x %-10s %4d/%d failed\n", i, op_name(i),
              per_op[i], seen[i]);
  // 2. Bytecode execution in every tier mode.
  static const char *tiers[] = {"adaptive", "tier0", "tier1-forced"};
  for (int tier = 0; tier < 3; tier++) {
    Exec x = {g, tier, EXEC_REINIT, 0};
    Tally plain = {0}, fused = {0}, jumps = {0};
    struct timespec t0, t1;
    clock_gettime(CLOCK_MONOTONIC, &t0);
    for (size_t i = 0; i < nv; i++)
      exec_vector(&x, &vs[i], &plain, &fused);
    exec_jumps(&x, &jumps);
    exec_mcopy(g, tier);
    clock_gettime(CLOCK_MONOTONIC, &t1);
    fprintf(stderr,
            "core: exec %-12s plain %d/%d  push1/push4 %d/%d  jumps %d/%d  "
            "(%.1f s)\n",
            tiers[tier], plain.total - plain.bad, plain.total,
            fused.total - fused.bad, fused.total, jumps.total - jumps.bad,
            jumps.total,
            (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) / 1e9);
  }
  free(vs);
  CHECK(gw_init(g));
  // 3. Prove the tier modes and fused handlers are really exercised: the
  // trace module in dispatch-profile mode counts kind 1 (scheduled) and kind 2
  // (Tier 0) dispatches per handler id.
  GW *t = gw_open("guillotine_trace");
  CHECK(t != NULL);
  for (int tier = 0; t && tier < 3; tier++) {
    DispatchCount dc = {0};
    t->hooks = (GwHooks){.prof = count_dispatch, .ctx = &dc};
    Exec x = {t, tier, EXEC_REINIT, 2};
    // 7 + 5 (PUSH1 a, ADD) executed twice so adaptive mode may promote.
    Vec add = {0x01, u256_u64(7), u256_u64(5), u256_u64(0), u256_u64(12)};
    Tally plain = {0}, fused = {0};
    exec_vector(&x, &add, &plain, &fused);
    exec_vector(&x, &add, &plain, &fused);
    fprintf(stderr,
            "core: dispatch census %-12s tier0=%llu scheduled=%llu "
            "PUSH_ADD(280)=%llu ok=%d/%d\n",
            tier == 0 ? "adaptive" : tier == 1 ? "tier0" : "tier1-forced",
            (unsigned long long)dc.tier0, (unsigned long long)dc.scheduled,
            (unsigned long long)dc.handler[280],
            plain.total + fused.total - plain.bad - fused.bad,
            plain.total + fused.total);
    CHECK(plain.bad + fused.bad == 0);
    if (tier == 1)
      CHECK(dc.scheduled == 0 && dc.tier0 > 0);
    if (tier == 2)
      CHECK(dc.scheduled > 0 && dc.handler[280] > 0);
  }
  // 4. Tier-differential fuzzing of random programs (--fuzz N --seed S).
  if (fuzz_count > 0) {
    if (t)
      fuzz_census(t, fuzz_seed, fuzz_count < 2000 ? fuzz_count : 2000);
    GW *gt1 = gw_open("guillotine"), *gad = gw_open("guillotine");
    CHECK(gt1 && gad);
    if (gt1 && gad)
      fuzz_tests(g, gt1, gad, fuzz_seed, fuzz_count);
    gw_close(gt1);
    gw_close(gad);
  }
  gw_close(t);
  // EIP-4844 fake_exponential(1, 750000000, 5007716). The largest
  // product needs 263 bits even though the accumulated sum fits 239.
  gw_w32(g, ENV_FORK, Osaka);
  CHECK(gw_init(g));
  gw_wu256(g, ENV_EXCESS_BLOB_GAS, u256_u64(750000000));
  CHECK(gw_env_blobfee(g) && u256_eq(gw_ru256(g, ENV_BLOBBASEFEE),
        H("0x10ce123328f7676b91a02b6dfb8849e3a870c910b7e34c1450f160a")));

  // A failed CALL normally undoes the touch. Only 0x03 keeps it.
  for (int id = 2; id <= 3; ++id) {
    CHECK(gw_world_reset(g));
    gw_zero(g, TX_BASE, RES_BASE - TX_BASE);
    gw_wu256(g, TX_TO, u256_u64(id));
    gw_wu256(g, TX_SENDER, EXEC_CALLER);
    gw_wu256(g, TX_GAS_LIMIT, u256_u64(21001));
    uint32_t acct = 0;
    int64_t gas = 0;
    CHECK(gw_acct_load(g, TX_TO, TX_VALUE, 0, 0, 0, &acct) && acct);
    CHECK(gw_bench_prepare(g, &gas) && gas == 1);
    CHECK(gw_bench_call(g, gas) && gw_r32(g, RES_STATUS) == 0);
    CHECK((gw_r32(g, acct + A_TOUCHED) & 255) == (unsigned)(id == 3));
  }
  // keccak256 export against the host Keccak at block boundaries.
  uint8_t data[1024], want[32], got[32];
  for (int i = 0; i < 1024; i++)
    data[i] = (uint8_t)(i * 7 + 3);
  gw_write(g, IO_TX, data, sizeof(data));
  int lens[] = {0, 1, 31, 32, 33, 64, 135, 136, 137, 271, 272, 273, 1000, 1024};
  for (size_t i = 0; i < sizeof(lens) / sizeof(*lens); i++) {
    keccak256(data, (size_t)lens[i], want);
    CHECK(gw_keccak256(g, IO_TX, (uint32_t)lens[i], IO_OUT) &&
          gw_read(g, IO_OUT, got, 32) && !memcmp(got, want, 32));
  }
  gw_close(g);
  return NULL;
}

int main(int argc, char **argv) {
  bool embed = false, core = false;
  for (int i = 1; i < argc; i++) {
    if (!strcmp(argv[i], "--embed"))
      embed = true;
    else if (!strcmp(argv[i], "--core"))
      core = true;
    else if (!strcmp(argv[i], "--vectors") && i + 1 < argc)
      vector_file = argv[++i];
    else if (!strcmp(argv[i], "--fuzz") && i + 1 < argc)
      fuzz_count = atol(argv[++i]);
    else if (!strcmp(argv[i], "--seed") && i + 1 < argc)
      fuzz_seed = strtoull(argv[++i], NULL, 0);
    else {
      fprintf(stderr, "usage: guillotine_wasm_tests [--embed] [--core [--vectors file] [--fuzz N [--seed S]]]\n");
      return 2;
    }
  }
  test_u256();
  test_keccak();
  test_rlp();
  test_trie();
  test_ecrecover();
  test_modexp();
  test_bn();
  test_blake();
  test_kzg();
  test_bls();
  test_p256();
  test_precompile_empty();
  test_encoding();
  if (embed)
    gw_run_big_stack(embed_tests, NULL);
  if (core)
    gw_run_big_stack(core_tests, NULL);
  printf("host tests: %d checks, %d failed\n", checks, failures);
  return failures != 0;
}
