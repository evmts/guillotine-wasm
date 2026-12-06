// Tier-differential fuzzer for random bytecode (included by host/test.c).
//
// Each program runs through bench_prepare/bench_call on fork Osaka in three
// instances: ENV_TIER_MODE 1 (Tier 0 only, the reference), 2 (Tier 1 forced)
// and 0 (adaptive, run twice: cold, then after bench_prime()). Every run starts
// from world_reset() with identical pre-state. Status, gas_used, output,
// refund, logs and the account/slot records must match the reference.
//
// The generator emits weighted "snippets" that target the Tier 1 fusion
// shapes, forward jumps in every fused form, bad jump targets, bounded
// backward loops, CALL/STATICCALL/DELEGATECALL into a tiny callee, and varied
// epilogues. ~15% of programs re-run with a gas limit near the reference's
// consumption so out-of-gas lands inside basic blocks.

// ---- RNG (splitmix64; one stream per program) ----
static uint64_t fz_next(uint64_t *s) {
  uint64_t z = (*s += 0x9e3779b97f4a7c15ULL);
  z = (z ^ (z >> 30)) * 0xbf58476d1ce4e5b9ULL;
  z = (z ^ (z >> 27)) * 0x94d049bb133111ebULL;
  return z ^ (z >> 31);
}
static uint32_t fz_below(uint64_t *s, uint32_t n) {
  return n ? (uint32_t)(fz_next(s) % n) : 0;
}
static bool fz_chance(uint64_t *s, unsigned percent) {
  return fz_below(s, 100) < percent;
}

// ---- Generator ----
enum { FZ_MAX_BOUNDS = 256 };
typedef struct {
  Buf code;
  uint64_t rng;
  int depth, floor; // tracked stack depth, and the lowest depth snippets may use
  bool callee;      // a callee account exists at 0xdddd
  size_t bounds[FZ_MAX_BOUNDS]; // top-level snippet ends (for shrinking)
  int nbounds;
  int loops, jumps, bad_jumps, calls;
} Gen;

static int fz_avail(Gen *g) { return g->depth - g->floor; }
static void fz_op(Gen *g, int op, int delta) {
  buf_byte(&g->code, (uint8_t)op);
  g->depth += delta;
}

static u256 fz_value(Gen *g) {
  uint64_t *r = &g->rng;
  u256 v = {{0, 0, 0, 0}};
  switch (fz_below(r, 16)) {
  case 0: break;
  case 1: v.w[0] = 1; break;
  case 2: v.w[0] = fz_below(r, 256); break;
  case 3: v.w[0] = v.w[1] = v.w[2] = v.w[3] = ~0ull; break;
  case 4: v.w[3] = 1ull << 63; break;
  case 5: v.w[0] = v.w[1] = v.w[2] = ~0ull; v.w[3] = ~0ull >> 1; break;
  case 6: v.w[0] = 0xffffffffull - fz_below(r, 2); break;       // 2^32-1, 2^32-2
  case 7: v.w[0] = 0x100000000ull + fz_below(r, 2); break;      // 2^32, 2^32+1
  case 8: v.w[0] = ~0ull - fz_below(r, 2); break;               // 2^64-1, -2
  case 9: v.w[1] = 1; v.w[0] = fz_below(r, 2); break;           // 2^64, 2^64+1
  case 10: v.w[0] = v.w[1] = ~0ull; v.w[2] = 0xffffffffull; break; // 20-byte mask
  case 11: v.w[0] = fz_below(r, 0x10000); break;
  default: {
    int bytes = 1 + (int)fz_below(r, 32);
    for (int i = 0; i < 4; i++)
      v.w[i] = fz_next(r);
    for (int i = bytes; i < 32; i++)
      v.w[i / 8] &= ~(0xffull << (8 * (i % 8)));
  }
  }
  return v;
}

// PUSH v with its minimal width (PUSH0 for 0), sometimes padded wider.
static void fz_push(Gen *g, u256 v) {
  uint8_t be[32];
  u256_to_be(v, be);
  int n = 32;
  while (n && !be[32 - n])
    n--;
  if (fz_chance(&g->rng, 15))
    n += (int)fz_below(&g->rng, (uint32_t)(33 - n));
  if (n == 0) {
    fz_op(g, 0x5f, 1);
    return;
  }
  buf_byte(&g->code, (uint8_t)(0x5f + n));
  buf_put(&g->code, be + 32 - n, (size_t)n);
  g->depth++;
}
static void fz_push_u(Gen *g, uint64_t x) { fz_push(g, u256_u64(x)); }
// PUSH2 placeholder; returns the offset of its two data bytes.
static size_t fz_push_target(Gen *g) {
  buf_byte(&g->code, 0x61);
  size_t at = g->code.n;
  buf_put(&g->code, "\0\0", 2);
  g->depth++;
  return at;
}
static void fz_patch(Gen *g, size_t at, uint32_t target) {
  g->code.p[at] = (uint8_t)(target >> 8);
  g->code.p[at + 1] = (uint8_t)target;
}
// Bring the tracked depth back to d (POP surplus, PUSH filler).
static void fz_normalize(Gen *g, int d) {
  while (g->depth > d)
    fz_op(g, 0x50, -1);
  while (g->depth < d)
    fz_push(g, fz_value(g));
}

static const uint8_t FZ_ARITH[] = {0x01, 0x02, 0x03, 0x04, 0x05, 0x06, 0x07,
                                   0x08, 0x09, 0x0a, 0x0b, 0x10, 0x11, 0x12,
                                   0x13, 0x14, 0x15, 0x16, 0x17, 0x18, 0x19,
                                   0x1a, 0x1b, 0x1c, 0x1d, 0x1e};
static int fz_pops(int op) {
  return op == 0x08 || op == 0x09                 ? 3
         : op == 0x15 || op == 0x19 || op == 0x1e ? 1
                                                  : 2;
}
static uint8_t fz_pick(Gen *g, const uint8_t *ops, size_t n) {
  return ops[fz_below(&g->rng, (uint32_t)n)];
}
#define FZ_PICK(g, arr) fz_pick(g, arr, sizeof(arr))

static void fz_memoff(Gen *g) {
  static const uint64_t offs[] = {0, 1, 7, 31, 32, 33, 64, 95, 96, 128, 200, 256,
                                  511, 512, 1024, 4000};
  uint32_t k = fz_below(&g->rng, 120);
  if (k == 0)
    fz_push(g, (u256){{fz_chance(&g->rng, 50) ? 0xffffffffull : 0x1000000ull, 0, 0, 0}});
  else if (k == 1)
    fz_push(g, (u256){{0, 1, 0, 0}}); // 2^64: always out of gas
  else
    fz_push_u(g, offs[fz_below(&g->rng, sizeof(offs) / sizeof(*offs))]);
}

static void fz_snippet(Gen *g, int nest);

// Forward jump over a few snippets, in one of the fused forms.
static void fz_forward(Gen *g, int nest) {
  uint64_t *r = &g->rng;
  static const uint8_t cmps[] = {0x10, 0x11, 0x14};
  int form = (int)fz_below(r, 8), a = fz_avail(g);
  switch (form) {
  case 0: // cond, PUSH t, JUMPI
    if (a < 1 || fz_chance(r, 30))
      fz_push_u(g, fz_below(r, 3));
    break;
  case 1: // cond, ISZERO, PUSH t, JUMPI
    if (a < 1)
      fz_push_u(g, fz_below(r, 2));
    fz_op(g, 0x15, 0);
    break;
  case 2: // a, b, LT|GT|EQ, PUSH t, JUMPI
    while (fz_avail(g) < 2)
      fz_push_u(g, fz_below(r, 4));
    fz_op(g, FZ_PICK(g, cmps), -1);
    break;
  case 3: { // DUPi, DUPj, LT|GT|EQ, PUSH t, JUMPI
    while (fz_avail(g) < 2)
      fz_push_u(g, fz_below(r, 4));
    int lim = fz_avail(g) < 16 ? fz_avail(g) : 16;
    fz_op(g, 0x80 + (int)fz_below(r, (uint32_t)lim), 1);
    lim = fz_avail(g) < 16 ? fz_avail(g) : 16;
    fz_op(g, 0x80 + (int)fz_below(r, (uint32_t)lim), 1);
    fz_op(g, FZ_PICK(g, cmps), -1);
    break;
  }
  case 4: { // DUPn, ISZERO, PUSH t, JUMPI
    if (fz_avail(g) < 1)
      fz_push_u(g, fz_below(r, 2));
    int lim = fz_avail(g) < 16 ? fz_avail(g) : 16;
    fz_op(g, 0x80 + (int)fz_below(r, (uint32_t)lim), 1);
    fz_op(g, 0x15, 0);
    break;
  }
  default: // 5: PUSH t, JUMP; 6: dynamic JUMP; 7: dynamic JUMPI
    if (form == 7 && fz_avail(g) < 1)
      fz_push_u(g, fz_below(r, 2));
  }
  bool cond = form != 5 && form != 6;
  // Optional bad target: a 0x5b byte inside PUSH data, placed before the jump.
  size_t data5b = 0;
  int bad = fz_chance(r, 2) ? 1 + (int)fz_below(r, 3) : 0;
  if (bad == 1) {
    buf_byte(&g->code, 0x60);
    data5b = g->code.n;
    buf_byte(&g->code, 0x5b);
    buf_byte(&g->code, 0x50); // PUSH1 0x5b, POP
  }
  size_t at = 0, at2 = 0;
  uint32_t split = 0;
  if (form >= 6) { // PUSH2 x, PUSH2 y, ADD with x + y = target
    split = fz_below(r, 0x100);
    at = fz_push_target(g);
    at2 = fz_push_target(g);
    fz_op(g, 0x01, -1);
  } else
    at = fz_push_target(g);
  fz_op(g, cond ? 0x57 : 0x56, cond ? -2 : -1);
  g->jumps++;
  int d0 = g->depth;
  int n = 1 + (int)fz_below(r, 4);
  for (int i = 0; i < n; i++)
    fz_snippet(g, nest + 1);
  fz_normalize(g, d0);
  uint32_t target = (uint32_t)g->code.n;
  buf_byte(&g->code, 0x5b);
  if (bad) {
    g->bad_jumps++;
    target = bad == 1 ? (uint32_t)data5b : bad == 2 ? target + 1 : 0xff00;
  }
  if (form >= 6) {
    fz_patch(g, at, split);
    fz_patch(g, at2, target - split);
  } else
    fz_patch(g, at, target);
}

// counter; L: JUMPDEST body; counter-1; DUP1, PUSH2 L, JUMPI; POP
static void fz_loop(Gen *g, int nest) {
  int d0 = g->depth, saved = g->floor;
  fz_push_u(g, 3 + fz_below(&g->rng, 38));
  uint32_t head = (uint32_t)g->code.n;
  fz_op(g, 0x5b, 0);
  g->floor = g->depth;
  int n = 1 + (int)fz_below(&g->rng, 4);
  for (int i = 0; i < n; i++)
    fz_snippet(g, nest + 2);
  fz_normalize(g, g->floor);
  g->floor = saved;
  buf_put(&g->code, "\x60\x01\x90\x03\x80", 5); // PUSH1 1 SWAP1 SUB DUP1
  g->depth += 1;
  size_t at = fz_push_target(g);
  fz_patch(g, at, head);
  fz_op(g, 0x57, -2);
  fz_op(g, 0x50, -1);
  if (g->depth != d0)
    abort();
  g->loops++;
}

static void fz_call(Gen *g) {
  uint64_t *r = &g->rng;
  static const uint8_t kinds[] = {0xf1, 0xfa, 0xf4};
  uint8_t op = FZ_PICK(g, kinds);
  fz_push_u(g, fz_below(r, 65)); // retLen
  fz_push_u(g, fz_below(r, 65)); // retOff
  fz_push_u(g, fz_below(r, 33)); // argsLen
  fz_push_u(g, fz_below(r, 33)); // argsOff
  if (op == 0xf1)
    fz_push_u(g, fz_below(r, 3)); // value
  fz_push_u(g, 0xdddd);
  if (fz_chance(r, 20))
    fz_op(g, 0x5a, 1); // GAS
  else
    fz_push_u(g, fz_chance(r, 50) ? fz_below(r, 3000) : 100000);
  fz_op(g, op, op == 0xf1 ? -6 : -5);
  g->calls++;
  if (fz_chance(r, 40))
    fz_op(g, 0x3d, 1); // RETURNDATASIZE
  if (fz_chance(r, 30)) {
    fz_push_u(g, fz_chance(r, 85) ? 0 : fz_below(r, 40)); // len (often in range)
    fz_push_u(g, 0);
    fz_push_u(g, fz_below(r, 64));
    fz_op(g, 0x3e, -3); // RETURNDATACOPY
  }
}

static void fz_snippet(Gen *g, int nest) {
  uint64_t *r = &g->rng;
  static const uint8_t push_ops[] = {0x01, 0x03, 0x02, 0x16, 0x17, 0x18,
                                     0x10, 0x11, 0x14, 0x1b, 0x1c, 0x1d};
  static const uint8_t dup_ops[] = {0x01, 0x03, 0x02, 0x16, 0x17,
                                    0x18, 0x10, 0x11, 0x14};
  static const uint8_t swap_ops[] = {0x03, 0x01, 0x02, 0x16, 0x17, 0x18,
                                     0x14, 0x10, 0x11, 0x12, 0x13};
  int a = fz_avail(g);
  if (a > 48) { // keep the stack shallow
    int k = 1 + (int)fz_below(r, 8);
    for (int i = 0; i < k; i++)
      fz_op(g, 0x50, -1);
    return;
  }
  uint32_t w = fz_below(r, 1000);
  if (w < 120) { // PUSH interesting value
    fz_push(g, fz_value(g));
  } else if (w < 170) { // DUPn / SWAPn within the tracked depth (3%: underflow)
    bool invalid = fz_chance(r, 2);
    bool dup = fz_chance(r, 50) || a < 2;
    int lim = dup ? a : a - 1;
    if (invalid)
      lim = 16;
    if (lim < 1) {
      fz_push(g, fz_value(g));
      return;
    }
    int n = 1 + (int)fz_below(r, (uint32_t)(lim < 16 ? lim : 16));
    fz_op(g, (dup ? 0x7f : 0x8f) + n, dup ? 1 : 0);
  } else if (w < 260) { // any arithmetic/compare/bitwise op
    uint8_t op = FZ_PICK(g, FZ_ARITH);
    while (fz_avail(g) < fz_pops(op))
      fz_push(g, fz_value(g));
    fz_op(g, op, 1 - fz_pops(op));
  } else if (w < 360) { // PUSH x, OP
    uint8_t op = FZ_PICK(g, push_ops);
    if (fz_avail(g) < 1)
      fz_push(g, fz_value(g));
    if (op >= 0x1b) {
      static const uint64_t sh[] = {0, 1, 7, 8, 63, 64, 65, 127, 128, 191,
                                    192, 255, 256, 257, 300};
      fz_push_u(g, fz_chance(r, 70) ? sh[fz_below(r, 15)] : fz_below(r, 301));
    } else if (fz_chance(r, 50))
      fz_push_u(g, fz_chance(r, 50) ? fz_below(r, 256) : 0xffffffffull - fz_below(r, 3));
    else
      fz_push(g, fz_value(g));
    fz_op(g, op, -1);
  } else if (w < 420) { // DUPn, OP
    if (fz_avail(g) < 1)
      fz_push(g, fz_value(g));
    int lim = fz_avail(g) < 16 ? fz_avail(g) : 16;
    fz_op(g, 0x80 + (int)fz_below(r, (uint32_t)lim), 1);
    fz_op(g, FZ_PICK(g, dup_ops), -1);
  } else if (w < 470) { // SWAP1, OP
    while (fz_avail(g) < 2)
      fz_push(g, fz_value(g));
    fz_op(g, 0x90, 0);
    fz_op(g, FZ_PICK(g, swap_ops), -1);
  } else if (w < 490) { // SWAP1, POP
    while (fz_avail(g) < 2)
      fz_push(g, fz_value(g));
    fz_op(g, 0x90, 0);
    fz_op(g, 0x50, -1);
  } else if (w < 510) { // POP run
    int k = 1 + (int)fz_below(r, 5);
    while (fz_avail(g) < k)
      fz_push(g, fz_value(g));
    for (int i = 0; i < k; i++)
      fz_op(g, 0x50, -1);
  } else if (w < 525) { // PUSH20 ff..ff, AND
    if (fz_avail(g) < 1)
      fz_push(g, fz_value(g));
    buf_byte(&g->code, 0x73);
    for (int i = 0; i < 20; i++)
      buf_byte(&g->code, 0xff);
    g->depth++;
    fz_op(g, 0x16, -1);
  } else if (w < 575) { // PUSH off, MLOAD | PUSH v, PUSH off, MSTORE[8]
    if (fz_chance(r, 50)) {
      fz_memoff(g);
      fz_op(g, 0x51, 0);
    } else {
      if (fz_avail(g) < 1)
        fz_push(g, fz_value(g));
      fz_memoff(g);
      fz_op(g, fz_chance(r, 25) ? 0x53 : 0x52, -2);
    }
  } else if (w < 600) { // MLOAD/MSTORE with computed (non-PUSH) offsets
    fz_push_u(g, fz_below(r, 200));
    fz_push_u(g, fz_below(r, 64));
    fz_op(g, 0x01, -1);
    if (fz_chance(r, 50))
      fz_op(g, 0x51, 0);
    else {
      fz_push(g, fz_value(g));
      fz_op(g, 0x90, 0);
      fz_op(g, fz_chance(r, 30) ? 0x53 : 0x52, -2);
    }
  } else if (w < 625) { // MLOAD, PUSH1|PUSH2 s, SAR
    static const uint64_t s1[] = {0, 191, 192, 200, 248, 255};
    fz_push_u(g, fz_below(r, 96));
    if (fz_chance(r, 50)) { // make the MLOAD offset non-PUSH
      fz_push_u(g, 0);
      fz_op(g, 0x01, -1);
    }
    fz_op(g, 0x51, 0);
    if (fz_chance(r, 75)) {
      buf_byte(&g->code, 0x60);
      buf_byte(&g->code, (uint8_t)s1[fz_below(r, 6)]);
    } else {
      uint32_t s = 256 + fz_below(r, 300);
      buf_byte(&g->code, 0x61);
      buf_byte(&g->code, (uint8_t)(s >> 8));
      buf_byte(&g->code, (uint8_t)s);
    }
    g->depth++;
    fz_op(g, 0x1d, -1);
  } else if (w < 645) { // DUPn, ADD, MLOAD on small offsets
    fz_push_u(g, fz_below(r, 64));
    fz_push_u(g, fz_below(r, 64));
    int n = fz_chance(r, 85) ? 2 : 1 + (int)fz_below(r, (uint32_t)(fz_avail(g) < 16 ? fz_avail(g) : 16));
    fz_op(g, 0x7f + n, 1);
    fz_op(g, 0x01, -1);
    fz_op(g, 0x51, 0);
  } else if (w < 655) { // DUP1, SWAP2, ADD/MUL
    while (fz_avail(g) < 2)
      fz_push(g, fz_value(g));
    buf_put(&g->code, "\x80\x91", 2);
    buf_byte(&g->code, fz_chance(r, 50) ? 1 : 2);
  } else if (w < 660) { // PUSH, SWAP1, DIV
    if (!fz_avail(g))
      fz_push(g, fz_value(g));
    fz_push_u(g, fz_chance(r, 50) ? fz_below(r, 4) : fz_below(r, UINT32_MAX));
    fz_op(g, 0x90, 0);
    fz_op(g, 0x04, -1);
  } else if (w < 685) { // CALLDATALOAD
    static const uint64_t offs[] = {0, 1, 4, 31, 32, 60, 64, 90, 100, 1000};
    if (fz_chance(r, 90))
      fz_push_u(g, offs[fz_below(r, 10)]);
    else
      fz_push(g, fz_value(g));
    fz_op(g, 0x35, 0);
  } else if (w < 705) { // KECCAK256 of a small range
    fz_push_u(g, fz_below(r, 100));
    fz_push_u(g, fz_below(r, 64));
    fz_op(g, 0x20, -1);
  } else if (w < 775) { // SLOAD/SSTORE/TLOAD/TSTORE on a few keys
    int k = (int)fz_below(r, 4);
    switch (fz_below(r, 4)) {
    case 0: fz_push_u(g, (uint64_t)k); fz_op(g, 0x54, 0); break;
    case 1: fz_push_u(g, (uint64_t)k); fz_op(g, 0x5c, 0); break;
    case 2:
    case 3:
      if (fz_avail(g) < 1 || fz_chance(r, 50))
        fz_push_u(g, fz_chance(r, 40) ? 0 : fz_below(r, 5));
      fz_push_u(g, (uint64_t)k);
      fz_op(g, fz_chance(r, 50) ? 0x55 : 0x5d, -2);
    }
  } else if (w < 805) { // GAS PC MSIZE CODESIZE CALLDATASIZE
    static const uint8_t env[] = {0x5a, 0x58, 0x59, 0x38, 0x36};
    fz_op(g, FZ_PICK(g, env), 1);
  } else if (w < 820) { // LOG0..LOG2
    int n = (int)fz_below(r, 3);
    for (int i = 0; i < n; i++)
      fz_push(g, fz_value(g));
    fz_push_u(g, fz_below(r, 70));
    fz_push_u(g, fz_below(r, 64));
    fz_op(g, 0xa0 + n, -(n + 2));
  } else if (w < 900) { // forward jump
    if (nest < 3)
      fz_forward(g, nest);
  } else if (w < 930) { // bounded backward loop
    if (nest == 0)
      fz_loop(g, nest);
  } else if (w < 980) { // CALL family into the callee
    if (g->callee)
      fz_call(g);
  } else if (w < 981) { // an undefined opcode (invalid program on purpose)
    static const uint8_t bad[] = {0x0c, 0x21, 0x4b, 0xa5, 0xef, 0xfc};
    fz_op(g, FZ_PICK(g, bad), 0);
  }
  // else: nothing
}

static void fz_epilogue(Gen *g) {
  uint64_t *r = &g->rng;
  int k = (int)fz_below(r, 9);
  if (k > fz_avail(g))
    k = fz_avail(g);
  for (int i = 0; i < k; i++) {
    fz_push_u(g, 32 * (uint64_t)i);
    fz_op(g, 0x52, -2);
  }
  uint32_t how = fz_below(r, 100);
  static const uint64_t sizes[] = {0, 1, 31, 32, 33, 64, 96, 100, 256};
  if (how < 75) { // RETURN (55%) or REVERT (20%)
    fz_push_u(g, sizes[fz_below(r, 9)]);
    fz_push_u(g, fz_below(r, 3) * 16);
    fz_op(g, how < 55 ? 0xf3 : 0xfd, -2);
  } else if (how < 85)
    fz_op(g, 0x00, 0);
  else if (how < 97) {
  } // fall off the end
  else
    fz_op(g, 0xfe, 0);
}

// Callee codes for the second account (0xdddd).
static void fz_callee(uint64_t *r, Buf *c) {
  c->n = 0;
  switch (fz_below(r, 5)) {
  case 0: // return data
  case 1: // revert with data
    buf_put(c, "\x7f", 1);
    for (int i = 0; i < 32; i++)
      buf_byte(c, (uint8_t)fz_next(r));
    buf_put(c, "\x60\x00\x52\x60", 4);
    buf_byte(c, (uint8_t)(1 + fz_below(r, 64)));
    buf_put(c, "\x60\x00", 2);
    buf_byte(c, c->n && fz_chance(r, 50) ? 0xf3 : 0xfd);
    break;
  case 2: // store and revert
    buf_put(c, "\x60\x07\x60\x01\x55\x60\x00\x60\x00\xfd", 10);
    break;
  case 3: // store, return CALLVALUE
    buf_put(c, "\x60\x09\x60\x02\x55\x34\x60\x00\x52\x60\x20\x60\x00\xf3", 14);
    break;
  default: // transient store, CALLDATA echo
    buf_put(c, "\x60\x05\x60\x03\x5d\x36\x60\x00\x60\x00\x37\x36\x60\x00\xf3", 15);
  }
}

typedef struct {
  Buf code, callee, data;
  bool has_callee;
  u256 slots[8]; // contract pre-state storage: key, value pairs
  int nslots;
  int loops, jumps, bad_jumps, calls;
} Prog;

static void fz_generate(uint64_t seed, uint64_t index, Prog *p, Gen *g) {
  uint64_t r = seed * 0x9e3779b97f4a7c15ULL ^ (index + 1) * 0xd1b54a32d192ed03ULL;
  fz_next(&r);
  g->code.n = 0;
  g->rng = r;
  g->depth = g->floor = 0;
  g->nbounds = 0;
  g->loops = g->jumps = g->bad_jumps = g->calls = 0;
  g->callee = p->has_callee = fz_chance(&g->rng, 40);
  int n = 5 + (int)fz_below(&g->rng, 56);
  for (int i = 0; i < n; i++) {
    fz_snippet(g, 0);
    if (g->nbounds < FZ_MAX_BOUNDS)
      g->bounds[g->nbounds++] = g->code.n;
  }
  fz_epilogue(g);
  p->code.n = 0;
  buf_put(&p->code, g->code.p, g->code.n);
  fz_callee(&g->rng, &p->callee);
  p->data.n = 0;
  int dl = (int)fz_below(&g->rng, 97);
  for (int i = 0; i < dl; i++)
    buf_byte(&p->data, (uint8_t)(fz_chance(&g->rng, 30) ? 0 : fz_next(&g->rng)));
  p->nslots = (int)fz_below(&g->rng, 4);
  for (int i = 0; i < p->nslots; i++) {
    p->slots[2 * i] = u256_u64((uint64_t)i);
    p->slots[2 * i + 1] = u256_u64(1 + fz_below(&g->rng, 9));
  }
  p->loops = g->loops;
  p->jumps = g->jumps;
  p->bad_jumps = g->bad_jumps;
  p->calls = g->calls;
}

// ---- Runner ----
typedef struct {
  bool ran; // false: a trap or a host-side failure
  int status;
  int64_t gas_used, gas_left, refund;
  Buf out, logs, state;
} FRes;

static const u256 FZ_CALLER = {{0x1111, 0, 0, 0}}, FZ_TO = {{0xcccc, 0, 0, 0}},
                  FZ_CALLEE = {{0xdddd, 0, 0, 0}};

typedef struct {
  GW *g;
  int tier, runs, trace_mode;
} FInst;

static void fz_env(FInst *x) {
  GW *g = x->g;
  gw_zero(g, ENV_BASE, TX_BASE - ENV_BASE);
  gw_wu256(g, ENV_ORIGIN, FZ_CALLER);
  gw_wu256(g, ENV_GASPRICE, u256_u64(1));
  gw_wu256(g, ENV_COINBASE, u256_u64(0xc0));
  gw_wu256(g, ENV_TIMESTAMP, u256_u64(1700000000));
  gw_wu256(g, ENV_NUMBER, u256_u64(20000000));
  gw_wu256(g, ENV_GASLIMIT, u256_u64(30000000));
  gw_wu256(g, ENV_CHAINID, u256_u64(1));
  gw_wu256(g, ENV_BLOBBASEFEE, u256_u64(1));
  gw_w32(g, ENV_FORK, Osaka);
  gw_w32(g, ENV_TIER_MODE, (uint32_t)x->tier);
  gw_w32(g, ENV_TRACE_MODE, (uint32_t)x->trace_mode);
}

typedef struct {
  uint8_t b[128];
} Rec;
static int rec_cmp(const void *a, const void *b) { return memcmp(a, b, 128); }

// Canonical, order-independent snapshot of accounts and nonzero slots.
static bool fz_snapshot(GW *g, Buf *st) {
  st->n = 0;
  uint32_t na, ns;
  if (!gw_acct_count(g, &na) || !gw_slot_count(g, &ns))
    return false;
  Rec *recs = calloc(na + ns + 1, sizeof(Rec));
  size_t n = 0;
  for (uint32_t i = 0; i < na; i++) {
    uint32_t p;
    if (!gw_acct_at(g, i, &p) || !gw_ptr(g, p, A_SIZE))
      goto fail;
    uint8_t *a = gw_ptr(g, p, A_SIZE);
    Rec *r = &recs[n++];
    r->b[0] = 'A';
    memcpy(r->b + 1, a + A_ADDR, 32);
    memcpy(r->b + 33, a + A_BALANCE, 32);
    memcpy(r->b + 65, a + A_NONCE, 8);
    r->b[73] = a[A_EXISTS];
    r->b[74] = a[A_DESTROYED];
  }
  for (uint32_t i = 0; i < ns; i++) {
    uint32_t p;
    if (!gw_slot_at(g, i, &p) || !gw_ptr(g, p, S_SIZE))
      goto fail;
    uint8_t *s = gw_ptr(g, p, S_SIZE);
    u256 v = u256_load_le(s + S_VALUE), t = u256_load_le(s + S_TRANSIENT);
    if (u256_is_zero(v) && u256_is_zero(t))
      continue;
    uint32_t acct;
    memcpy(&acct, s + S_ACCT, 4);
    if (!gw_ptr(g, acct, A_SIZE))
      goto fail;
    Rec *r = &recs[n++];
    r->b[0] = 'S';
    memcpy(r->b + 1, gw_ptr(g, acct, 32), 20); // low 20 bytes of the address
    memcpy(r->b + 21, s + S_KEY, 32);
    memcpy(r->b + 53, s + S_VALUE, 32);
    memcpy(r->b + 85, s + S_TRANSIENT, 32);
  }
  qsort(recs, n, sizeof(Rec), rec_cmp);
  buf_put(st, recs, n * sizeof(Rec));
  free(recs);
  return true;
fail:
  free(recs);
  return false;
}

// One run from world_reset() (or init() when the instance is due).
static void fz_run(FInst *x, const Prog *p, int64_t limit, bool prime, FRes *r) {
  GW *g = x->g;
  r->ran = false;
  r->out.n = r->logs.n = r->state.n = 0;
  fz_env(x);
  bool fresh = x->runs <= 0;
  if (fresh)
    x->runs = 600; // re-init() periodically to bound the code cache
  x->runs--;
  if (prime && !gw_bench_prime(g))
    goto trap;
  if (!(fresh ? gw_init(g) : gw_world_reset(g)))
    goto trap;
  fz_env(x);
  PreAcct acct[3] = {
      {.addr = FZ_CALLER, .balance = u256_u64(1ull << 60)},
      {.addr = FZ_TO, .balance = u256_u64(1000), .nonce = 1, .code = p->code,
       .slots = (u256 *)p->slots, .nslots = (size_t)p->nslots},
      {.addr = FZ_CALLEE, .nonce = 1, .code = p->callee}};
  if (!load_accounts(g, acct, p->has_callee ? 3 : 2))
    goto trap;
  gw_zero(g, TX_BASE, RES_BASE - TX_BASE);
  gw_wu256(g, TX_GAS_LIMIT, u256_u64((uint64_t)limit));
  gw_wu256(g, TX_SENDER, FZ_CALLER);
  gw_wu256(g, TX_TO, FZ_TO);
  gw_wu256(g, TX_MAX_FEE, u256_u64(1));
  gw_wu256(g, TX_TIP, u256_u64(1));
  gw_wu256(g, TX_CHAIN_ID, u256_u64(1));
  if (!gw_write(g, IO_TX, p->data.p, p->data.n))
    goto trap;
  gw_w32(g, TX_DATA_PTR, IO_TX);
  gw_w32(g, TX_DATA_LEN, (uint32_t)p->data.n);
  gw_w32(g, TX_AL_PTR, IO_TX);
  int64_t gas;
  if (!gw_bench_prepare(g, &gas))
    goto trap;
  r->ran = true;
  if (gas < 0) {
    r->status = 0;
    r->gas_used = limit;
    r->gas_left = r->refund = 0;
    return;
  }
  gw_zero(g, RES_BASE, 0x100);
  if (!gw_bench_call(g, gas)) {
    r->ran = false;
    goto trap;
  }
  r->status = (int)(int32_t)gw_r32(g, RES_STATUS);
  r->gas_used = (int64_t)gw_r64(g, RES_GAS_USED);
  r->gas_left = (int64_t)gw_r64(g, RES_GAS_LEFT);
  r->refund = (int64_t)gw_r64(g, RES_REFUND);
  uint32_t op = gw_r32(g, RES_OUT_PTR), on = gw_r32(g, RES_OUT_LEN);
  uint32_t lp = gw_r32(g, RES_LOGS_PTR), ln = gw_r32(g, RES_LOGS_LEN);
  if (!gw_ptr(g, op, on) || !gw_ptr(g, lp, ln)) {
    r->ran = false;
    return;
  }
  buf_put(&r->out, gw_ptr(g, op, on), on);
  buf_put(&r->logs, gw_ptr(g, lp, ln), ln);
  if (!fz_snapshot(g, &r->state))
    r->ran = false;
  return;
trap:
  x->runs = 0; // the instance was rebuilt or is suspect: init() next time
}

static bool fz_same(const FRes *a, const FRes *b) {
  return a->ran && b->ran && a->status == b->status &&
         a->gas_used == b->gas_used && a->refund == b->refund &&
         a->out.n == b->out.n && !memcmp(a->out.p, b->out.p, a->out.n) &&
         a->logs.n == b->logs.n && !memcmp(a->logs.p, b->logs.p, a->logs.n) &&
         a->state.n == b->state.n && !memcmp(a->state.p, b->state.p, a->state.n);
}

static void fz_hex(FILE *f, const uint8_t *p, size_t n, size_t max) {
  fputs("0x", f);
  for (size_t i = 0; i < n && i < max; i++)
    fprintf(f, "%02x", p[i]);
  if (n > max)
    fprintf(f, "...(%zu bytes)", n);
}
static void fz_print_res(const char *label, const FRes *r) {
  if (!r->ran) {
    fprintf(stderr, "    %-14s TRAP/HOST FAILURE\n", label);
    return;
  }
  uint8_t lh[32], sh[32];
  keccak256(r->logs.p, r->logs.n, lh);
  keccak256(r->state.p, r->state.n, sh);
  fprintf(stderr, "    %-14s status=%d gas_used=%lld gas_left=%lld refund=%lld out=",
          label, r->status, (long long)r->gas_used, (long long)r->gas_left,
          (long long)r->refund);
  fz_hex(stderr, r->out.p, r->out.n, 64);
  fprintf(stderr, " logs=%zuB/%02x%02x%02x%02x state=%zu recs/%02x%02x%02x%02x\n",
          r->logs.n, lh[0], lh[1], lh[2], lh[3], r->state.n / sizeof(Rec), sh[0],
          sh[1], sh[2], sh[3]);
}

// Modes: 0 reference (Tier 0), 1 Tier 1 forced, 2 adaptive, 3 adaptive primed.
enum { FZ_MODES = 4 };
static const char *const fz_mode_name[FZ_MODES] = {"tier0", "tier1-forced",
                                                   "adaptive", "adaptive+prime"};

typedef struct {
  FInst inst[3]; // tier modes 1, 2, 0
  FRes res[FZ_MODES];
} Fuzz;

// GW_FUZZ_SABOTAGE=1 gives the Tier 1 run one extra unit of gas: a negative
// control proving that mismatches are detected, shrunk and reported.
static int fz_sabotage = -1;
static void fz_all(Fuzz *z, const Prog *p, int64_t limit) {
  if (fz_sabotage < 0)
    fz_sabotage = getenv("GW_FUZZ_SABOTAGE") != NULL;
  fz_run(&z->inst[0], p, limit, false, &z->res[0]);
  fz_run(&z->inst[1], p, limit + fz_sabotage, false, &z->res[1]);
  fz_run(&z->inst[2], p, limit, false, &z->res[2]);
  fz_run(&z->inst[2], p, limit, true, &z->res[3]); // same instance: cache kept
}
static int fz_bad_mask(Fuzz *z) {
  int m = 0;
  for (int i = 1; i < FZ_MODES; i++)
    if (!fz_same(&z->res[0], &z->res[i]))
      m |= 1 << i;
  if (!z->res[0].ran)
    m |= 1;
  return m;
}

static void fuzz_tests(GW *gref, GW *gt1, GW *gad, uint64_t seed, long count) {
  Fuzz z = {{{gref, 1, 0, 0}, {gt1, 2, 0, 0}, {gad, 0, 0, 0}}, {{0}}};
  Prog p = {0}, shrunk = {0};
  Gen gen = {0};
  long mism[FZ_MODES] = {0}, traps = 0, tight = 0, printed = 0;
  long status_hist[3] = {0}, loops = 0, jumps = 0, bad_jumps = 0, calls = 0,
       callee_progs = 0, bytes = 0;
  struct timespec t0, t1;
  clock_gettime(CLOCK_MONOTONIC, &t0);
  for (long i = 0; i < count; i++) {
    fz_generate(seed, (uint64_t)i, &p, &gen);
    bytes += (long)p.code.n;
    loops += p.loops;
    jumps += p.jumps;
    bad_jumps += p.bad_jumps;
    calls += p.calls;
    callee_progs += p.has_callee;
    int64_t limit = 1500000;
    for (int pass = 0; pass < 2; pass++) {
      fz_all(&z, &p, limit);
      int bad = fz_bad_mask(&z);
      if (!bad) {
        int st = z.res[0].status;
        status_hist[st == 1 ? 0 : st == -1 ? 1 : 2] += pass == 0;
      }
      for (int m = 1; m < FZ_MODES; m++)
        mism[m] += (bad >> m) & 1;
      traps += (bad & 1) || !z.res[1].ran || !z.res[2].ran || !z.res[3].ran;
      if (bad) {
        // Shrink: shortest top-level prefix (falls off the end) that still
        // mismatches under the same gas limit.
        shrunk = (Prog){0};
        buf_put(&shrunk.code, p.code.p, p.code.n);
        buf_put(&shrunk.callee, p.callee.p, p.callee.n);
        buf_put(&shrunk.data, p.data.p, p.data.n);
        shrunk.has_callee = p.has_callee;
        shrunk.nslots = p.nslots;
        memcpy(shrunk.slots, p.slots, sizeof(p.slots));
        for (int k = 0; k < gen.nbounds; k++) {
          Prog cand = shrunk;
          cand.code = (Buf){0};
          buf_put(&cand.code, p.code.p, gen.bounds[k]);
          fz_all(&z, &cand, limit);
          if (fz_bad_mask(&z)) {
            buf_free(&shrunk.code);
            shrunk.code = cand.code;
            break;
          }
          buf_free(&cand.code);
        }
        fz_all(&z, &shrunk, limit);
        if (printed++ < 12) {
          fprintf(stderr,
                  "FUZZ MISMATCH seed=%llu program=%ld pass=%s gas_limit=%lld "
                  "modes:%s%s%s%s\n",
                  (unsigned long long)seed, i, pass ? "tight" : "ample",
                  (long long)limit, (bad & 1) ? " tier0-trap" : "",
                  (bad & 2) ? " tier1-forced" : "", (bad & 4) ? " adaptive" : "",
                  (bad & 8) ? " adaptive+prime" : "");
          fprintf(stderr, "  code     ");
          fz_hex(stderr, p.code.p, p.code.n, 4096);
          fprintf(stderr, "\n  shrunk   ");
          fz_hex(stderr, shrunk.code.p, shrunk.code.n, 4096);
          fprintf(stderr, "\n  calldata ");
          fz_hex(stderr, p.data.p, p.data.n, 256);
          fprintf(stderr, "\n  callee   ");
          if (p.has_callee)
            fz_hex(stderr, p.callee.p, p.callee.n, 256);
          else
            fputs("(none)", stderr);
          fprintf(stderr, "\n  slots    %d preloaded (key i -> value)\n", p.nslots);
          fprintf(stderr, "  shrunk results:\n");
          for (int m = 0; m < FZ_MODES; m++)
            fz_print_res(fz_mode_name[m], &z.res[m]);
        }
        buf_free(&shrunk.code);
        buf_free(&shrunk.callee);
        buf_free(&shrunk.data);
        break;
      }
      // ~15%: rerun with a limit near what the reference consumed.
      if (pass || !fz_chance(&gen.rng, 15) || !z.res[0].ran)
        break;
      int64_t used = limit - z.res[0].gas_left; // before refund
      if (z.res[0].gas_left <= 0 || used <= 21000)
        used = z.res[0].gas_used;
      switch (fz_below(&gen.rng, 6)) {
      case 0: limit = used; break;
      case 1: limit = used - 1; break;
      case 2: limit = used - 1 - fz_below(&gen.rng, 40); break;
      case 3: limit = used / 2; break;
      case 4: limit = 21000 + (used - 21000) * (int64_t)fz_below(&gen.rng, 100) / 100; break;
      default: limit = used + fz_below(&gen.rng, 3);
      }
      if (limit < 21000)
        limit = 21000;
      tight++;
    }
  }
  clock_gettime(CLOCK_MONOTONIC, &t1);
  double secs = (t1.tv_sec - t0.tv_sec) + (t1.tv_nsec - t0.tv_nsec) / 1e9;
  fprintf(stderr,
          "fuzz: seed=%llu programs=%ld (+%ld tight-gas reruns) avg_code=%ld B "
          "%.1f s\n",
          (unsigned long long)seed, count, tight, count ? bytes / count : 0, secs);
  fprintf(stderr,
          "fuzz: reference outcomes: success=%ld revert=%ld halt=%ld; loops=%ld "
          "jumps=%ld bad_jumps=%ld calls=%ld callee_programs=%ld\n",
          status_hist[0], status_hist[1], status_hist[2], loops, jumps,
          bad_jumps, calls, callee_progs);
  for (int m = 1; m < FZ_MODES; m++)
    fprintf(stderr, "fuzz: tier0 vs %-14s %ld/%ld programs agree\n",
            fz_mode_name[m], count - mism[m], count);
  fprintf(stderr, "fuzz: programs with a trap or host failure: %ld\n", traps);
  long total_bad = 0;
  for (int m = 1; m < FZ_MODES; m++)
    total_bad += mism[m];
  checks += (int)count;
  failures += (int)(total_bad + traps > 0 ? total_bad + traps : 0);
  for (int m = 0; m < FZ_MODES; m++) {
    buf_free(&z.res[m].out);
    buf_free(&z.res[m].logs);
    buf_free(&z.res[m].state);
  }
  buf_free(&p.code);
  buf_free(&p.callee);
  buf_free(&p.data);
  buf_free(&gen.code);
}

// Which schedule handlers the generator reaches: first `count` programs in
// Tier 1 forced through the trace module (dispatch-profile mode).
static void fuzz_census(GW *t, uint64_t seed, long count) {
  DispatchCount *dc = calloc(1, sizeof(DispatchCount));
  t->hooks = (GwHooks){.prof = count_dispatch, .ctx = dc};
  FInst x = {t, 2, 0, 2};
  Prog p = {0};
  Gen gen = {0};
  FRes r = {0};
  for (long i = 0; i < count; i++) {
    fz_generate(seed, (uint64_t)i, &p, &gen);
    fz_run(&x, &p, 1500000, false, &r);
  }
  fprintf(stderr, "fuzz census (%ld programs, Tier 1 forced): scheduled=%llu",
          count, (unsigned long long)dc->scheduled);
  int missing = 0;
  for (int i = H_BEGIN; i < H_COUNT; i++)
    if (fusion_name[i])
      fprintf(stderr, " %s=%llu", fusion_name[i],
              (unsigned long long)dc->handler[i]),
          missing += !dc->handler[i];
  fprintf(stderr, "\nfuzz census: %d named fusions never dispatched\n", missing);
  t->hooks = (GwHooks){0};
  free(dc);
  buf_free(&p.code);
  buf_free(&p.callee);
  buf_free(&p.data);
  buf_free(&gen.code);
  buf_free(&r.out);
  buf_free(&r.logs);
  buf_free(&r.state);
}
