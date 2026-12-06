"""Exact integer lifting of Wasm column code using Euclidean div/mod."""
from wat import *

R = 1 << 64


def join(xs):
    return sum(x * R**i for i, x in enumerate(xs))


def products(prove):
    # The carry proof holds for independent partial products, even ones
    # that cannot arise together. Substitute a_i*b_j by distributivity.
    x, y = [[Int(f"{s}{i}") for i in range(4)] for s in "ab"]
    partial = {(i, j): Int(f"p{i}{j}") for i in range(4) for j in range(4)}
    limits = [And(p >= 0, p <= (R-1)**2) for p in partial.values()]
    full = sum(p*R**(i+j) for (i, j), p in partial.items())
    expansion = substitute(full, *[(p, x[i]*y[j]) for (i, j), p in partial.items()])
    prove("mul.distribute", simplify(join(x)*join(y)-expansion, som=True) == 0)
    u, v = Ints("u v")
    prove("mul.bounds", Implies(And(u >= 0, u < R, v >= 0, v < R),
                                And(u*v >= 0, u*v <= (R-1)**2)))

    for name, width in [("$mul256", 4), ("$mul512", 8)]:
        stack, mem = [], {}
        facts = list(limits)
        checks = []

        def split(z):
            # z = lo + R*hi. Prove the second limb cannot wrap on
            # every wide add, using bounds established before this step.
            hi = FreshInt("carry")
            lo = z-R*hi
            checks.append(Implies(And(*facts), And(z >= 0, z < R**2)))
            facts.extend([lo >= 0, lo < R, hi >= 0, hi < R])
            return [lo, hi]

        locals_ = {"$out": 0}
        for i in range(4):
            locals_["$a"+str(i)] = ("a", i)
            locals_["$b"+str(i)] = ("b", i)
        pop = stack.pop
        for op, *args in flatten(body(name)):
            if op == "local.get":
                stack.append(locals_[args[0]])
            elif op == "local.set":
                locals_[args[0]] = pop()
            elif op == "i64.const":
                stack.append(IntVal(int(args[0], 0) % R))
            elif op == "i64.store":
                val = pop()
                mem[pop() + (int(args[0][7:]) if args else 0)] = val
            elif op in ("i64.mul", "i64.mul_wide_u"):
                (t, j), (s, i) = pop(), pop()
                assert (s, t) == ("a", "b")
                p = partial[i, j]
                stack.extend(split(p) if op.endswith("_u") else [p - R*FreshInt("wrap")])
            elif op == "i64.add128":
                z = join(stack[-4:-2])+join(stack[-2:])
                stack[-4:] = split(z)
            elif op == "i64.add":
                stack.append(pop()+pop()-R*FreshInt("wrap"))
            else:
                raise ValueError(op)
        out = join(stack if width == 4 else [mem[8*i] for i in range(8)])
        # Arbitrary scalar wrap counts overapproximate their exact values.
        # The congruence must therefore hold regardless of those counts.
        prove(name[1:]+".carries", And(*checks))
        prove(name[1:], simplify((out-full) % R**width) == 0)
