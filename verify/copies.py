"""Prove the sequence of bulk memory operations in the assembled handlers."""
from wat import *


def copies(prove, paths):
    dst, src, length, n = BitVecs("dst src length n", 32)
    offset = BitVec("offset", 256)
    vm = VM().init("$copy_padded", [dst, src, length, *limbs(offset), n])
    in_range = ULT(offset, ZeroExt(224, length))
    off = Extract(31, 0, offset)
    available = If(in_range, length - off, I(0))
    copied = If(ULT(n, available), n, available)

    def padded(v):
        assert v.stop is None and not v.stack
        *prefix, fill = v.events
        assert fill[0] == "memory.fill"
        ok = And(fill[1] == n - copied, fill[2] == 0, fill[3] == dst + copied)
        if not prefix:
            return And(ok, Not(in_range), copied == 0)
        event, = prefix
        assert event[0] == "memory.copy"
        return And(ok, in_range, event[1] == copied, event[2] == src + off, event[3] == dst)

    prove("copy.padded", paths(vm.run(body("$copy_padded")), padded))

    # The two $mem_touch calls are summaries. Quantify their results separately
    # to check short-circuiting, argument order, gas threading and failure exits.
    dest, source, size = BitVecs("dest source size", 256)
    gas, after_dst, after_src = BitVecs("gas after_dst after_src", 64)
    base = BitVec("base", 32)
    vm = VM().init("$op_mcopy", [I(64), I(4096), gas, *limbs(dest)])
    vm.g["$mem"] = base
    for addr, word in [(4064, source), (4032, size)]:
        vm.mem.update({addr + 8*i: x for i, x in enumerate(limbs(word))})

    def touch(v, *args):
        v.events.append(("touch", pack(args[:4]), pack(args[4:8]), args[8]))
        return [[after_dst, after_src][len(v.events) - 1]]

    def die(v):
        v.events.append(("die",))
        return []

    vm.calls = {"$mem_touch": touch, "$die": die}
    # A successful touch has a representable byte count. Specify the ceiling
    # independently using a quotient and a nonzero remainder.
    count = ZeroExt(32, Extract(31, 0, size))
    fee = 3 * (LShR(count, 5) + If(count & 31 == 0, C(0, 64), C(1, 64)))

    def mcopy(v):
        first, *rest = v.events
        assert first[0] == "touch"
        ok = And(first[1] == dest, first[2] == size, first[3] == gas)
        if len(rest) == 1:
            assert rest == [("die",)] and v.stop == "return" and not v.stack
            return And(ok, after_dst < 0)
        second, last = rest
        assert second[0] == "touch"
        ok = And(ok, after_dst >= 0, second[1] == source, second[2] == size, second[3] == after_dst)
        if last[0] == "die":
            assert v.stop == "return" and not v.stack
            return And(ok, Or(after_src < 0, ULT(after_src, fee)))
        assert last[0] == "memory.copy" and v.stop == "$drop_next"
        ip, sp, remaining = v.stack
        return And(ok, after_src >= 0, UGE(after_src, fee), last[1] == Extract(31, 0, size),
                   last[2] == base + Extract(31, 0, source), last[3] == base + Extract(31, 0, dest),
                   ip == 64, sp == 4000, remaining == after_src - fee)

    prove("copy.mcopy", paths(vm.run(body("$op_mcopy")), mcopy))
