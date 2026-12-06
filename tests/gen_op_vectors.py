#!/usr/bin/env python3
"""Random differential vectors for the t_op export (EVM Yellow Paper semantics).

Output: one line per vector, "op a b c want" in hex; a is the top of stack.
Usage: python3 tests/gen_op_vectors.py [count_per_op] [seed] [--all] [--edges] > vectors.txt
  --all    include EQ..NOT (0x14..0x19), which t_op does not implement
  --edges  add every combination of edge operands (0, 1, 2, 2^255, 2^256-1,
           shift/index amounts 0/1/30/31/32/63/64/65/255/256/huge, ...)
"""
import random, sys

M = 1 << 256
def s(x): return x - M if x >> 255 else x
def u(x): return x % M

def sdiv(a, b):
    if b == 0: return 0
    q = abs(s(a)) // abs(s(b))
    return u(-q if (s(a) < 0) != (s(b) < 0) else q)

def smod(a, b):
    if b == 0: return 0
    r = abs(s(a)) % abs(s(b))
    return u(-r if s(a) < 0 else r)

def signextend(i, x):
    if i >= 31: return x
    bit = 8 * i + 7
    mask = (1 << (bit + 1)) - 1
    return u(x | (M - 1 - mask)) if (x >> bit) & 1 else x & mask

def sar(n, x):
    if n >= 256: return M - 1 if x >> 255 else 0
    return u(s(x) >> n)

OPS = {
    0x01: lambda a, b, c: u(a + b),
    0x02: lambda a, b, c: u(a * b),
    0x03: lambda a, b, c: u(a - b),
    0x04: lambda a, b, c: a // b if b else 0,
    0x05: lambda a, b, c: sdiv(a, b),
    0x06: lambda a, b, c: a % b if b else 0,
    0x07: lambda a, b, c: smod(a, b),
    0x08: lambda a, b, c: (a + b) % c if c else 0,
    0x09: lambda a, b, c: (a * b) % c if c else 0,
    0x0a: lambda a, b, c: pow(a, b, M),
    0x0b: lambda a, b, c: signextend(a, b),
    0x10: lambda a, b, c: int(a < b),
    0x11: lambda a, b, c: int(a > b),
    0x12: lambda a, b, c: int(s(a) < s(b)),
    0x13: lambda a, b, c: int(s(a) > s(b)),
    0x14: lambda a, b, c: int(a == b),
    0x15: lambda a, b, c: int(a == 0),
    0x16: lambda a, b, c: a & b,
    0x17: lambda a, b, c: a | b,
    0x18: lambda a, b, c: a ^ b,
    0x19: lambda a, b, c: M - 1 - a,
    0x1a: lambda a, b, c: (b >> (8 * (31 - a))) & 0xff if a < 32 else 0,
    0x1b: lambda a, b, c: u(b << a) if a < 256 else 0,
    0x1c: lambda a, b, c: b >> a if a < 256 else 0,
    0x1d: lambda a, b, c: sar(a, b),
    0x1e: lambda a, b, c: 256 - a.bit_length(),
}
# The core's t_op hook does not implement EQ..NOT (0x14..0x19); it traps.
UNSUPPORTED = {0x14, 0x15, 0x16, 0x17, 0x18, 0x19}
SMALL_FIRST = {0x0b, 0x1a, 0x1b, 0x1c, 0x1d}  # a is an index / shift

def operand(r, small=False):
    k = r.randrange(10)
    if small and k < 6:
        return r.choice([0, 1, 7, 8, 30, 31, 32, 33, 63, 64, 127, 128, 255, 256, 257, r.randrange(300)])
    if k == 0: return r.choice([0, 1, 2, 3, M - 1, M - 2, 1 << 255, (1 << 255) - 1, 1 << 128, (1 << 64) - 1, 1 << 64])
    if k == 1: return r.getrandbits(r.randrange(1, 257))
    if k == 2: return M - 1 - r.getrandbits(r.randrange(1, 200))  # negative-ish
    if k == 3: return r.getrandbits(64)
    if k == 4: return r.getrandbits(128) << 128
    return r.getrandbits(256)

ARITY = {op: 3 if op in (0x08, 0x09) else 1 if op in (0x15, 0x19, 0x1e) else 2
         for op in OPS}
EDGES = [0, 1, 2, 30, 31, 32, 63, 64, 65, 255, 256, 1 << 64, (1 << 255) - 1,
         1 << 255, M - 1, M - 2, 0x8000_0000_0001]
EDGES3 = [0, 1, 7, M - 1, 1 << 255]  # third operand (modulus) for ADDMOD/MULMOD

def edges(op):
    if ARITY[op] == 1:
        for a in EDGES: yield a, 0, 0
    elif ARITY[op] == 2:
        for a in EDGES:
            for b in EDGES: yield a, b, 0
    else:
        for a in EDGES:
            for b in EDGES:
                for c in EDGES3: yield a, b, c

def main():
    pos = [x for x in sys.argv[1:] if not x.startswith("--")]
    n = int(pos[0]) if pos else 200
    r = random.Random(int(pos[1]) if len(pos) > 1 else 1)
    for op, f in OPS.items():
        if op in UNSUPPORTED and "--all" not in sys.argv:
            continue
        if "--edges" in sys.argv:
            for a, b, c in edges(op):
                print(f"{op:02x} {a:x} {b:x} {c:x} {f(a, b, c):x}")
        for _ in range(n):
            a = operand(r, op in SMALL_FIRST)
            b, c = operand(r), operand(r)
            if op == 0x0a and r.randrange(2): b = r.randrange(300)
            print(f"{op:02x} {a:x} {b:x} {c:x} {f(a, b, c):x}")

main()
