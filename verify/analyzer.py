"""Run one actual region loop iteration, observing the calls to blk_use and emit."""
from wat import *


def analyzer(prove):
    loop, = [n for n in walk(body("$region")) if n[:2] == ["loop", "$loop"]]
    code = loop[2:]
    start = next(i for i, n in enumerate(code) if n[:2] == ["local.set", "$op"])
    code = code[start:]
    imm = BitVec("imm", 32)
    target = BitVec("resolved", 32)
    cases = []
    def case(handler, ops, arg=0, operand=0, immediate=imm):
        cases.append((handler, ops, arg, operand, immediate))
    case(261, [80]*3, 3)
    case(262, [99, 86], 0, target)
    case(263, [99, 87], 0, target)
    for i, op in enumerate([21, 16, 17, 20]):
        case(264+i, [op, 99, 87], 0, target)
    case(268, [115, 22], immediate=C(2**160-1, 256))
    case(270, [144, 80])
    case(271, [99, 81], 0, imm)
    case(272, [99, 82], 0, imm)
    case(273, [81, 99, 29], If(ULT(imm, 256), imm-192, I(63)))
    case(274, [143, 1, 81], 16)
    for i, op in enumerate([16, 17, 20]):
        case(275+i, [130, 141, op, 99, 87], 2+13*16, target)
    case(278, [143, 21, 99, 87], 16, target)
    case(279, [128, 145, 1])
    case(306, [128, 145, 2])
    case(307, [99, 144, 4], 0, imm)
    for i, op in enumerate([1, 3, 2, 22, 23, 24, 16, 17, 20, 27, 28, 29]):
        case(280+i+(i == 11), [99, op], 0, imm)
        if i < 9:
            case(296+i, [143, op], 16)
    case(305, [144, 3])
    for op in [1, 2, 16, 17, 18, 19, 20, 22, 23, 24]:
        case(op ^ 1 if 16 <= op <= 19 else op, [144, op])

    for handler, ops, arg, operand, immediate in cases:
        pc, buf = 0, {}
        for op in ops:
            buf[pc] = op
            pc += 1
            if 96 <= op <= 127:
                push, size = pc, op-95
                pc += size
        vm = VM().init("$region", [I(0)])
        vm.l.update({"$c": I(0), "$n": I(pc)})
        vm.g["$b_gas"] = I(0)
        vm.mem = {i: C(buf.get(i, 0), 8) for i in range(pc+65)}
        vm.mem.update({0x20000+8*i: C(0, 16) for i in range(256)})
        def record(name):
            def call(u, *xs):
                u.events.append((name, *xs))
                return []
            return call
        def read(u, p, n):
            assert simplify(p).as_long() == push and simplify(n).as_long() == size
            return limbs(ZeroExt(256-immediate.size(), immediate))
        def dest(u, *xs):
            assert simplify(pack(xs)).eq(simplify(ZeroExt(224, imm)))
            return [target]
        vm.calls = {n: record(n) for n in ("$blk_use", "$emit", "$emit_raw", "$blk_close", "$blk_open")}
        vm.calls.update({"$push_imm": read, "$dest": dest})
        pre = UGE(imm, 192) if handler == 273 else imm != 0 if handler == 307 else True
        claims = []
        for u in vm.run(code):
            used = [x[1] for x in u.events if x[0] == "$blk_use"]
            emitted = [x for x in u.events if x[0] == "$emit"]
            raw = [x[1] for x in u.events if x[0] == "$emit_raw"]
            _, h, x, y = emitted[0]
            claims.append(Implies(And(pre, u.path), And(len(used) == len(ops), len(emitted) == 1,
                *[got == want for got, want in zip(used, ops)], h == handler, x == arg, y == operand,
                u.stop == ("$done" if handler == 262 else "$loop"),
                u.l["$pc"] == pc, len(raw) == (handler == 307),
                *[item == UDiv(C(-1, 64), ZeroExt(32, imm)) for item in raw])))
        assert claims
        prove("region."+str(handler), And(*claims))
