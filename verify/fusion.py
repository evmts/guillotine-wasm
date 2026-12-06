"""Handler contracts at dispatch, landing and memory-growth cut points."""
from wat import *


def fusions(prove, paths, machine, top):
    a, b, c = BitVecs("a b c", 256)
    k, size = BitVecs("k size", 32)
    arg = BitVec("arg", 16)
    depth = ZeroExt(16, arg)
    stack = Function("stack", BitVecSort(32), BitVecSort(64))
    word = lambda p: pack([stack(p+8*i) for i in range(4)])
    # SP is above the deepest legal POP_RUN. Model all live stack words
    # by a function of their byte address (including the spilled TOS).
    sp = I(65536)
    def base():
        v = machine(a, b, imm=k)
        v.l["$sp"] = sp
        v.mem[66] = arg
        v.read64 = lambda u, p: stack(p)
        return v

    spill = word(sp) == a
    for id_, cond, popped in [(262, True, 0), (263, a != 0, 1), (264, a == 0, 1),
                               (265, ULT(a, b), 2), (266, UGT(a, b), 2), (267, a == b, 2),
                               (278, word(sp-(depth-1)*32) == 0, 0)]:
        name = table[id_+1]
        v = base()
        pre = And(spill, word(sp-32) == b, UGE(depth, 1), ULE(depth, 16))
        def jump(u):
            taken = u.stop == "$land"
            return Implies(pre, And(cond == taken, u.l["$sp"] == sp-32*popped,
                top(u) == word(sp-32*popped),
                And(u.l["$tgt"] == k, u.l["$known"] == 0) if taken else
                And(u.stop == "$dispatch", u.l["$ip"] == 72)))
        prove("run."+name[1:], paths(v.run(handlers[name]), jump))

    first = word(sp-(depth & 15)*32)
    second = If(LShR(depth, 4) == 0, first, word(sp-(LShR(depth, 4)-1)*32))
    for id_, cond in [(275, ULT(second, first)), (276, UGT(second, first)), (277, second == first)]:
        pre = And(spill, ULT(depth, 256))
        name = table[id_+1]
        prove("run."+name[1:], paths(base().run(handlers[name]), jump))

    prove("run.popn", paths(base().run(handlers["$popn"]), lambda u:
          Implies(And(UGE(depth, 2), ULE(depth, 1000)), And(u.l["$sp"] == sp-depth*32,
                top(u) == word(sp-depth*32), u.stop == "$dispatch", u.l["$ip"] == 72))))

    vec = Function("vec", BitVecSort(32), BitVecSort(128))
    def reverse(x):
        return Concat(*[Extract(i+7, i, x) for i in range(0, 128, 8)])
    for id_, offset, delta in [(271, ZeroExt(224, k), 32), (272, ZeroExt(224, k), -32),
                               (273, a, 0), (274, a+b, 0)]:
        v = base()
        v.g.update({"$mem": I(0x80000000), "$msize": size})
        v.vector = vec
        ptr = v.g["$mem"]+Extract(31, 0, offset)
        loaded = Concat(reverse(vec(ptr)), reverse(vec(ptr+16)))
        fits = ULE(ZeroExt(1, offset)+32, ZeroExt(225, size))
        pre = And(spill, word(sp-32) == b)
        if id_ == 274:
            pre = And(spill, UGE(depth, 1), ULE(depth, 16), word(sp-(depth-1)*32) == b)
        if id_ == 273:
            pre = ULT(depth, 64)
        def access(u):
            if u.stop == "$grow":
                return Implies(pre, And(Not(fits), pack([u.l["$v"+str(i)] for i in range(4)]) == offset,
                                        u.l["$sp"] == sp, top(u) == a, u.l["$ip"] == 64))
            result = loaded
            if id_ == 272:
                result = b
                (op1, p1, lo), (op2, p2, hi) = u.events
                effect = And(op1 == "v128.store", op2 == "v128.store",
                             p1 == ptr+16, p2 == ptr, Concat(reverse(hi), reverse(lo)) == a)
            else:
                effect = And(*[op.startswith("v128.load") for op, _, _ in u.events])
                if id_ == 273:
                    result = loaded >> (ZeroExt(240, arg)+192)
                if id_ == 271:
                    effect = And(effect, pack([u.mem[65536+8*i] for i in range(4)]) == a)
            return Implies(pre, And(fits, u.stop == "$dispatch", u.l["$ip"] == 72,
                                    u.l["$sp"] == sp+delta, top(u) == result, effect))
        name = table[id_+1]
        prove("run."+name[1:], paths(v.run(handlers[name]), access))

    # Full-width inline multipliers must compute exactly the same
    # expressions as the independently proved $mul256 column code.
    ref = value("$mul256", *limbs(a), *limbs(b))
    for name, dest in [("$mul", 4064), ("$dup_mul", 4096)]:
        u, = machine(a, b).run(handlers[name])
        prove("run."+name[1:], And(u.stop == "$dispatch", top(u) == ref,
                                   u.l["$sp"] == dest, u.l["$ip"] == 72))

    for name, word_in, digit in [("$imm_mul", a, ZeroExt(32, k)), ("$dup1_swap2_mul", b, limbs(a)[0])]:
        v = machine(a, b)
        parts = [BitVec("part%d" % i, 128) for i in range(3)]
        def multiply(x, y):
            assert simplify(y).eq(simplify(digit))
            return parts[next(i for i, w in enumerate(limbs(word_in)) if simplify(x).eq(simplify(w)))]
        v.mul = multiply
        v.calls["$mul256"] = lambda u, *args: limbs(pack(args[:4])*pack(args[4:]))
        fast, *slow = v.run(handlers[name])
        expected = sum(ZeroExt(128, p) << (64*i) for i, p in enumerate(parts))
        expected += ZeroExt(192, limbs(word_in)[3]*digit) << 192
        bounds = And(*[ULE(p, (2**64-1)**2) for p in parts])
        def state(u):
            return And(u.stop == "$dispatch", u.l["$sp"] == 4096, u.l["$ip"] == 72,
                       pack([u.mem[4064+8*i] for i in range(4)]) == (a if slow else b))
        prove("run."+name[1:], And(state(fast), fast.path == (ULT(a, 2**64) if slow else True),
              Implies(bounds, top(fast) == expected),
              *[And(state(u), top(u) == b*a, u.path == UGE(a, 2**64)) for u in slow]))

    # Reciprocal: write R = reciprocal*d + e, 1 <= e <= d.
    # Multiplying by x and splitting x*reciprocal yields the identity
    # R*(x-q*d) = x*e + low*d, hence 0 <= x-q*d < 2*d.
    R = 2**64
    x, d, inv, q, lo, e, rem = Ints("x d inv q lo e rem")
    prove("reciprocal.identity", simplify(R*(x-q*d) - x*(R-inv*d) - (x*inv-R*q)*d, som=True) == 0)
    prove("reciprocal.error", Implies(And(x >= 0, x < R, d >= 1, e >= 1, e <= d,
          lo >= 0, lo < R, R*rem == x*e+lo*d), And(rem >= 0, rem < 2*d)))
    corrected = If(rem >= d, q+1, q)
    prove("reciprocal.correct", Implies(And(x >= 0, x < R, d >= 1, q >= 0, rem == x-q*d,
          rem >= 0, rem < 2*d), And(corrected < R, corrected*d <= x, x < (corrected+1)*d)))
    v = machine(a, b, imm=k)
    reciprocal = BitVec("reciprocal", 64)
    v.mem[72] = reciprocal
    def div(u, *args):
        u.events.append((pack(args[:4]), pack(args[4:8]), args[8]))
        return limbs(c)
    v.calls["$udivrem"] = div
    fast, slow = v.run(handlers["$push_swap1_div"])
    x, d = limbs(a)[0], ZeroExt(32, k)
    q = Extract(127, 64, ZeroExt(64, x)*ZeroExt(64, reciprocal))
    (dividend, divisor, which), = slow.events
    prove("run.push_swap1_div", And(fast.path == ULT(a, R), slow.path == UGE(a, R),
          Implies(fast.path, top(fast) == ZeroExt(192, q+If(UGE(x-q*d, d), C(1, 64), C(0, 64)))),
          dividend == a, divisor == ZeroExt(224, k), which == 0, top(slow) == c,
          *[And(u.l["$ip"] == 80, u.l["$sp"] == 4096, u.stop == "$dispatch") for u in (fast, slow)]))
