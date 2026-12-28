// Snapshot the entire memory image independently of the Wasm memory.copy.
// Both directions of overlap, growth, the quadratic term and gas boundaries
// are observable through real Osaka transactions in each dispatch mode.
static void exec_mcopy(GW *g, int tier) {
  static const unsigned edges[] = {0, 1, 31, 32, 63, 64, 4095};
  static const unsigned sizes[] = {0, 1, 31, 32, 33, 63, 64, 65, 704, 705, 1024, 1025};
  const unsigned ne = sizeof edges / sizeof *edges;
  const unsigned fixed = ne * ne * (sizeof sizes / sizeof *sizes);
  uint32_t seed = 0x565e;
  FInst x = {.g = g, .tier = tier};
  Prog p = {0};
  FRes r = {0};
  for (unsigned i = 0; i < fixed + 256; i++) {
    uint8_t initial[64], want[5120] = {0};
    for (unsigned j = 0; j < sizeof initial; j++) {
      seed = seed * 1664525u + 1013904223u;
      initial[j] = (uint8_t)(seed >> 24);
    }
    unsigned dst = i < fixed ? edges[i % ne] : initial[0];
    unsigned src = i < fixed ? edges[i / ne % ne] : initial[1];
    unsigned n = i < fixed ? sizes[i / ne / ne] : initial[2];
    unsigned words = 2;
    while (n && (words * 32 < src + n || words * 32 < dst + n))
      words++;
    memcpy(want, initial, sizeof initial);
    for (unsigned j = 0; j < n; j++)
      want[dst + j] = src + j < sizeof initial ? initial[src + j] : 0;

    p.code.n = 0;
    for (unsigned j = 0; j < sizeof initial; j += 32) {
      buf_byte(&p.code, 0x7f);
      buf_put(&p.code, initial + j, 32);
      pushn(&p.code, u256_u64(j), 1);
      buf_byte(&p.code, 0x52);
    }
    pushn(&p.code, u256_u64(n), 2);
    pushn(&p.code, u256_u64(src), 2);
    pushn(&p.code, u256_u64(dst), 2);
    buf_put(&p.code, "\x5e\x59\x5f\xf3", 4); // MCOPY, MSIZE, PUSH0, RETURN

    // 18 for the two stores and operands, 12 for MCOPY and operands,
    // 4 for MSIZE/PUSH0/RETURN. Empty calldata has a 21000 intrinsic.
    int64_t exact = 21034 + 3 * words + words * words / 512 + 3 * ((n + 31) / 32);
    for (int shortfall = 0; shortfall <= 1; shortfall++) {
      int64_t gas = exact - shortfall;
      fz_run(&x, &p, gas, false, &r);
      bool ok = r.ran && r.gas_left == 0 && r.gas_used == gas &&
                (shortfall ? r.status == 0 && r.out.n == 0
                           : r.status == 1 && r.out.n == 32 * words &&
                                 !memcmp(r.out.p, want, r.out.n));
      if (!ok && failures < 8)
        fprintf(stderr, "MCOPY tier=%d i=%u dst=%u src=%u n=%u gas=%lld "
                        "ran=%d status=%d used=%lld output=%zu\n",
                tier, i, dst, src, n, (long long)gas, r.ran, r.status,
                (long long)r.gas_used, r.out.n);
      CHECK(ok);
    }
  }
  buf_free(&p.code);
  buf_free(&r.out);
  buf_free(&r.logs);
  buf_free(&r.state);
}
