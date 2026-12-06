from wat import *


def jumps(prove, paths):
    at, t, d, c, steps = BitVecs("at t d c steps", 32)
    code = Function("code", BitVecSort(32), BitVecSort(8))
    op = ZeroExt(24, code(c+at))
    length = lambda x: If(And(UGE(x, 96), ULE(x, 127)), x-94, I(1))
    # If a reference step crosses an offset, that step's origin must
    # occur in the 32-byte search window and pass the actual predicate.
    back = body("$backstep")
    prefix, scan, zero = back[:2], back[2], back[3:]
    assert scan[:2] == ["block", "$none"] and scan[2][:2] == ["loop", "$scan"]
    vm, = VM(c=c, at=at).run(prefix)
    prove("backstep.init", And(vm.l["$d"] == 1, vm.l["$limit"] == If(ULT(at, 32), at, I(32))))
    vm.l["$d"] = d
    vm.byte = code
    candidate = UGT(length(ZeroExt(24, code(c+at-d))), d)
    within = And(ULE(d, at), ULE(d, 32))
    def step(v):
        if v.stop == "$none":
            z, = VM().run(zero)
            prop = And(Not(within), pack(z.stack) == 0, Not(And(ULE(d, at), candidate)))
        elif v.stop == "return":
            prop = And(within, candidate, pack(v.stack) == d)
        else:
            assert v.stop == "$scan"
            prop = And(within, Not(candidate), v.l["$d"] == d+1, UGT(v.l["$d"], d))
        return Implies(d != 0, prop)
    prove("backstep.step", paths(vm.run(scan[2][2:]), step))
    local, ref = body("$is_boundary"), body("$is_boundary_scan")
    assert local[2:] == ref and local[1][:2] == ["block", "$anchored"]
    start, = VM(t=t).run(local[:1])
    prove("boundary.init", start.l["$at"] == t)
    vm = VM(c=c, at=at, steps=steps)
    vm.calls["$backstep"] = lambda v, p, pos: [d] if p.eq(c) and pos.eq(at) else None
    def walk_step(v):
        if v.stop == "$anchored":
            return Or(at == 0, d == 0)
        assert v.stop == "$walk"
        return Implies(ULE(d, at), And(ULT(v.l["$at"], at),
                       v.l["$at"] == If(ULT(steps, 64), at-d, I(0))))
    prove("boundary.descent", paths(vm.run(local[1][2][2:]), walk_step))
    vm = VM(c=c, at=at, t=t)
    vm.byte = code
    def decode(v):
        if v.stop == "$reached":
            last, = VM(c=c, at=at, t=t).run(ref[1:])
            return And(UGE(at, t), pack(last.stack) == If(at == t, I(1), I(0)))
        assert v.stop == "$decode"
        return And(ULT(at, t), v.l["$at"] == at+length(op),
                   Implies(ULE(t, 2**32-33), UGT(v.l["$at"], at)))
    prove("boundary.decode", paths(vm.run(ref[0][2][2:]), decode))
