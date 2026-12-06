"""Prove partial correctness for arbitrary proposals from the digit estimators."""
from wat import *


def certificates(prove, paths):
    n, d, r, q, m = BitVecs("n d r q m", 256)
    t, longq, p0, p1 = BitVecs("t longq p0 p1", 512)
    N, D, M = map(limbs, (n, d, m))
    # Each use of the already proved multiplier is represented by a
    # fresh product. Check its operands, then reason for arbitrary products.
    def product(v, *args):
        parts = [x for x in v.events if x[0] == "mul"]
        p = (p0, p1)[len(parts)]
        v.events.append(("mul", pack(args[:4]), pack(args[4:8])))
        for i, x in enumerate(limbs(p)):
            v.mem[args[-1].as_long()+8*i] = x
        return []

    def core(v, width):
        v.events.append(("core", width))
        for base, x in [(0x22060, longq if width.as_long() == 8 else q), (0x220a0, r)]:
            for i, w in enumerate(limbs(x)):
                v.mem[base+8*i] = w
        return []

    vm = VM().init("$reduce8", limbs(t)+M)
    vm.calls = {"$divrem_core": core, "$mul512": product}
    states = list(vm.run(body("$reduce8")))
    ok, = [v for v in states if v.stop != "unreachable"]
    (_, width), (_, lo, m0), (_, hi, m1) = ok.events
    # 769 bits retain every carry, even for arbitrary abstract products.
    total = ZeroExt(257, p0)+(ZeroExt(257, p1) << 256)+ZeroExt(513, r)
    prove("reduce8.check84", And(width == 8, Concat(hi, lo) == longq, m0 == m, m1 == m,
          pack(ok.stack) == r, ok.path == And(total == ZeroExt(257, t), ULT(r, m))))

    digits = [BitVec("digit%d" % i, 128) for i in range(4)]
    def digit(v, *args):
        i = len(v.events)
        v.events.append(("digit", i))
        return [limbs(q)[3-i], limbs(r)[0] if i == 3 else BitVec(f"unused_remainder{i}", 64)]

    for rem in (0, 1):
        vm = VM().init("$udivrem", N+D+[I(rem)])
        vm.calls = {"$divrem_core": core, "$mul512": product, "$div128": digit}
        def mul(x, y):
            i = next(i for i, w in enumerate(limbs(q)) if w.eq(x))
            assert y.eq(D[0])
            return digits[i]
        vm.mul = mul
        states = [v for v in vm.run(body("$udivrem")) if v.stop != "unreachable"]
        zero, small, single, wide = states
        label = "mod" if rem else "div"
        prove(label+".zero", And(zero.path == (d == 0), pack(zero.stack) == 0))
        narrow = And(d != 0, ULT(n, 2**64), ULT(d, 2**64))
        answer = (URem if rem else UDiv)(N[0], D[0])
        prove(label+".native", And(small.path == narrow, pack(small.stack) == ZeroExt(192, answer)))
        (_, width), (_, quotient, divisor) = wide.events
        cert = And(UGE(d, 2**64), ZeroExt(1, p0)+ZeroExt(257, r) == ZeroExt(257, n), ULT(r, d))
        prove(label+".wide", And(width == 4, quotient == q, divisor == d,
                                wide.path == cert, pack(wide.stack) == (r if rem else q)))
        # A digit product plus one carry is at most (R-1)^2 + R-1 < R^2.
        total = sum(ZeroExt(193, x) << (64*i) for i, x in enumerate(digits))+ZeroExt(257, limbs(r)[0])
        cert = And(ULT(d, 2**64), UGE(n, 2**64), ULT(limbs(r)[0], D[0]), total == ZeroExt(65, n))
        bounds = And(*[ULE(x, (2**64-1)**2) for x in digits])
        prove(label+".single", Implies(bounds, And(single.path == cert,
              pack(single.stack) == (ZeroExt(192, limbs(r)[0]) if rem else q))))

        def unsigned(v, *args):
            v.events.append((pack(args[:4]), pack(args[4:8]), args[8]))
            return limbs(r if rem else q)
        vm = VM().init("$sdivrem", N+D+[I(rem)])
        vm.calls = {"$udivrem": unsigned, "$neg256": lambda v, *xs: limbs(-pack(xs))}
        def signed(v):
            (x, y, which), = v.events
            z = r if rem else q
            neg = n < 0 if rem else Xor(n < 0, d < 0)
            return And(x == If(n < 0, -n, n), y == If(d < 0, -d, d), which == rem,
                       pack(v.stack) == If(neg, -z, z))
        prove("s"+label+".sign", paths(vm.run(body("$sdivrem")), signed))

    def reduce(v, *args):
        v.events.append(("reduce", pack(args[:8]), pack(args[8:])))
        return limbs(r)

    for name in ("$addmod", "$mulmod"):
        vm = VM().init(name, N+D+M)
        vm.calls = {"$reduce8": reduce, "$mul512": product, "$div128": lambda v, *xs: [limbs(q)[0], limbs(r)[0]],
                    "$add256": lambda v, *xs: limbs(pack(xs[:4])+pack(xs[4:]))}
        # Two distinct abstract 64x64 products on the fast path.
        ab, qm = BitVecs("ab qm", 128)
        def fast(x, y):
            if x.eq(N[0]) and y.eq(D[0]):
                return ab
            assert x.eq(limbs(q)[0]) and y.eq(M[0])
            return qm
        vm.mul = fast
        states = [v for v in vm.run(body(name)) if v.stop != "unreachable"]
        zero, native, *rest = states
        prove(name[1:]+".zero", And(zero.path == (m == 0), pack(zero.stack) == 0))
        tiny = And(ULT(n, 2**64), ULT(d, 2**64), ULT(m, 2**64), m != 0)
        z = ab if name == "$mulmod" else ZeroExt(64, N[0])+ZeroExt(64, D[0])
        prove(name[1:]+".native", And(native.path == And(tiny, ULT(z, 2**64)),
              pack(native.stack) == ZeroExt(192, URem(Extract(63, 0, z), M[0]))))
        if name == "$mulmod":
            single, *rest = rest
            rr = limbs(r)[0]
            prove("mulmod.single", Implies(ULE(qm, (2**64-1)**2), And(
                  single.path == And(tiny, UGE(ab, 2**64), ULT(Extract(127, 64, ab), M[0]),
                                     ULT(rr, M[0]), ZeroExt(1, qm)+ZeroExt(65, rr) == ZeroExt(1, ab)),
                  pack(single.stack) == ZeroExt(192, rr))))
        def wide(v):
            *products, (_, arg, modulus) = v.events
            if name == "$mulmod":
                (_, x, y), = products
                exact = And(x == n, y == d, arg == p0)
            else:
                exact = arg == ZeroExt(256, n)+ZeroExt(256, d)
            return And(m != 0, modulus == m, exact, pack(v.stack) == r)
        prove(name[1:]+".wide", paths(rest, wide))
