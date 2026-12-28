"""Check negated theorems. No passing result on unknown, timeout or SAT."""
import time
from wat import *

count = 0


def prove(name, claim):
    global count
    start = time.monotonic()
    s = Solver()
    s.set(timeout=90000)
    s.add(Not(claim))
    answer = s.check()
    if answer != unsat:
        raise AssertionError((name, answer, s.model() if answer == sat else s.reason_unknown()))
    count += 1
    print(f"{name} UNSAT {time.monotonic()-start:.3f}s")


def paths(states, prop):
    claims = [Implies(v.path, prop(v)) for v in states]
    assert claims
    return And(*claims)


a, b, m = BitVecs("a b m", 256)
A, B, M = map(limbs, (a, b, m))
k = BitVec("k", 32)
shift = ZeroExt(224, k)
flag = lambda p: If(p, C(1, 256), C(0, 256))


def arithmetic():
    for name, spec in [("add", a+b), ("sub", a-b), ("lt", ULT(a, b)), ("slt", a < b)]:
        got = value("$"+name+"256", *A, *B)
        prove(name+"256", got == (If(spec, I(1), I(0)) if is_bool(spec) else spec))
    prove("neg256", value("$neg256", *A) == -a)
    for name, spec, limit in [
            ("shl", a << shift, 256), ("shr", LShR(a, shift), 256), ("sar", a >> shift, 256),
            ("byte", Extract(63, 0, LShR(a, (31-shift)*8) & 255), 32),
            ("signext", (a << ((31-shift)*8)) >> ((31-shift)*8), 32)]:
        prove(name+"256", Implies(ULT(k, limit), value("$"+name+"256", *A, k) == spec))
    v = machine()
    v.l["$gas"] = BitVec("gas", 64)
    def signextend(u):
        if u.stop == "$drop_next":
            return And(UGE(a, 31), u.stack[1] == 4064)
        assert u.stop == "$next"
        dist = (31-a)*8
        return And(ULT(a, 31), u.stack[1] == 4064, pack(u.stack[3:]) == ((b << dist) >> dist))
    prove("op_signextend", paths(v.run(body("$op_signextend")), signextend))
    prove("clz256", paths(run("$clz256", *A), lambda v: pack(v.stack) == clz(a)))


def machine(x=a, y=b, arg=2, imm=k):
    v = VM(sp=I(4096), ip=I(64))
    v.l.update({"$t"+str(i): t for i, t in enumerate(limbs(x))})
    v.mem = {66: C(arg, 16), 68: imm}
    v.mem.update({4064+8*i: t for i, t in enumerate(limbs(y))})
    return v


def top(v):
    return pack([v.l["$t"+str(i)] for i in range(4)])


def dispatch():
    def ops(x, y):
        return dict(add=x+y, sub=x-y, lt=flag(ULT(x, y)), gt=flag(UGT(x, y)),
                    eq=flag(x == y), **{"and": x&y, "or": x|y, "xor": x^y})
    for prefix, x, y in [("", a, b), ("imm_", shift, a), ("dup_", b, a)]:
        specs = ops(x, y)
        if prefix == "":
            specs.update(slt=flag(a < b), sgt=flag(a > b), iszero=flag(a == 0),
                         shl=b << a, shr=LShR(b, a), sar=b >> a,
                         byte=If(ULT(a, 32), LShR(b, (31-a)*8) & 255, C(0,256)),
                         **{"not": ~a})
        if prefix == "imm_":
            specs.update(shl=a << shift, shr=LShR(a, shift), sar=a >> shift)
        for op, spec in specs.items():
            name = "$"+prefix+op
            assert name in table
            sp = 4096 if prefix or op in ("not", "iszero") else 4064
            prove("run."+name[1:], paths(machine().run(handlers[name]), lambda v: And(
                v.stop == "$dispatch", top(v) == spec, v.l["$sp"] == sp, v.l["$ip"] == 72)))
    # The value proofs above take the selected word as arbitrary b.
    # Check the shared addressing prefix for every possible DUP index.
    arg = BitVec("dup_index", 16)
    for id_ in [*range(296, 305), 274, 278]:
        code = handlers[table[id_+1]]
        assert code[:5] == handlers["$dup_add"][:5]
        assert all(n[1] == ["local.get", "$p"] or n[-1] == ["local.get", "$p"]
                   for n in walk(code[5:]) if n[0] == "i64.load")
    v = machine()
    v.mem[66] = arg
    u, = v.run(handlers["$dup_add"][:5])
    prove("run.dup_index", Implies(And(UGE(arg, 1), ULE(arg, 16)), And(
          u.l["$p"] == 4096-32*(ZeroExt(16, arg)-1),
          pack([u.mem[4096+8*i] for i in range(4)]) == a)))
    for name, spec, sp in [("mask160", a & (2**160-1), 4096), ("rsub", b-a, 4064),
                            ("swap1_pop", a, 4064), ("dup1_swap2_add", a+b, 4096)]:
        v, = machine().run(handlers["$"+name])
        prove("run."+name, And(v.stop == "$dispatch", top(v) == spec, v.l["$sp"] == sp,
              pack([v.mem[4064+i*8] for i in range(4)]) == a if name.startswith("dup1") else True))


if __name__ == "__main__":
    print("Z3", get_version_string())
    from analyzer import analyzer
    analyzer(prove)
    from fusion import fusions
    fusions(prove, paths, machine, top)
    from division import certificates
    certificates(prove, paths)
    from jump import jumps
    jumps(prove, paths)
    from copies import copies
    copies(prove, paths)
    from safety import safety
    safety(prove, paths)
    from product import products
    products(prove)
    arithmetic()
    dispatch()
    print(count, "proved")
