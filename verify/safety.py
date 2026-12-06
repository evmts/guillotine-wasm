from wat import *


def safety(prove, paths):
    n = BitVec("n", 64)
    w = value("$words", n)
    prove("words", Implies(ULT(n, 2**34), ZeroExt(1, w) == LShR(ZeroExt(1, n)+31, 5)))
    # Lift this straight-line unsigned expression, retaining an overflow
    # obligation at every operation (including the pre-shift square).
    x, y = Ints("x y")
    def cost(arg):
        stack, bounds = [], []
        for op, *args in flatten(body("$mem_cost")):
            if op == "local.get":
                assert args == ["$w"]
                z = arg
            elif op == "i64.const":
                z = IntVal(int(args[0], 0))
            else:
                b, a = stack.pop(), stack.pop()
                if op == "i64.add":
                    z = a+b
                elif op == "i64.mul":
                    z = a*b
                else:
                    assert op == "i64.shr_u"
                    z = a / (1 << (b.as_long() % 64))
            bounds.extend([z >= 0, z < 2**64])
            stack.append(z)
        z, = stack
        return z, And(*bounds)
    cx, safe = cost(x)
    prove("mem_cost.exact", Implies(And(x >= 0, x < 2**29), And(safe, cx == 3*x+x*x/512)))
    prove("mem_cost.monotone", Implies(And(x >= 0, x <= y, y < 2**29), cx <= cost(y)[0]))
    base, old = BitVecs("base old", 32)
    gas, before, after = BitVecs("gas before after", 64)
    vm = VM().init("$mem_grow", [n, gas])
    vm.g.update({"$mem": base, "$msize": old})
    def costs(v, arg):
        v.events.append(arg)
        return [after if len(v.events) == 1 else before]
    vm.calls["$mem_cost"] = costs
    size = w << 5
    old64, base64, end = [ZeroExt(32, t) for t in (old, base, constants["$MEM_END"])]
    pre = And(ULE(n, 2**33), UGT(n, old64), old % 32 == 0, UGE(base, constants["$MEM_BASE"]),
              ULE(base64+old64, end), ULE(before, after))
    def grow(v):
        new_arg, old_arg, *fills = v.events
        ok = And(ULE(after-before, gas), ULE(base64+size, end))
        if fills:
            (_, length, byte, ptr), = fills
            result = And(ok, ZeroExt(32, ptr) == base64+old64, byte == 0,
                         ZeroExt(32, length) == size-old64, ZeroExt(32, v.g["$msize"]) == size,
                         pack(v.stack) == gas-(after-before))
        else:
            result = And(Not(ok), pack(v.stack) == -1, v.g["$msize"] == old)
        return Implies(pre, And(new_arg == w, old_arg == LShR(old64, 5),
                                ULT(new_arg, 2**29), UGE(new_arg, old_arg), result))
    prove("mem_grow", paths(vm.run(body("$mem_grow")), grow))

    regions = "STATIC CTX STACK IO AIDX ACCT SIDX SLOT JOURNAL LOGS RET PCODE TCODE MEM".split()
    bounds = [(constants["$"+r+"_BASE"], constants["$"+r+"_END"]) for r in regions]
    memory, = [g for g in module[1:] if g[0] == "memory"]
    assert memory[-2:] == ["65536", "65536"]
    prove("regions", And(*[ULT(lo, hi) for lo, hi in bounds],
                         *[ULE(u, v) for (_, u), (v, _) in zip(bounds, bounds[1:])],
                         *[UGE(hi-lo, sz) for (lo, hi), sz in zip(bounds[1:3], [1026*256, 1025*1024*32])]))
    for name, glob, region, stride in [("$jpush", "$jtop", "JOURNAL", 40),
                                        ("$account", "$acct_top", "ACCT", 96),
                                        ("$slot", "$slot_top", "SLOT", 144)]:
        code = body(name)
        start = code.index(["local.set", "$e", ["global.get", glob]])
        lo, hi = bounds[regions.index(region)]
        vm = VM()
        vm.g[glob] = base
        valid = And(UGE(base, lo), ULE(base, hi))
        fits = ULE(base, hi-stride)
        prove(name[1:]+".alloc", paths(vm.run(code[start:start+3]), lambda v:
            Implies(valid, And(fits == (v.stop is None), v.g[glob] == If(fits, base+stride, base)))))
    for persist, region in enumerate(["TCODE", "PCODE"]):
        lo, hi = bounds[regions.index(region)]
        glob = "$"+region.lower()+"_top"
        vm = VM().init("$code_alloc", [I(persist), old])
        vm.g[glob] = base
        room = ULE((old+7)&-8, hi-base)
        prove(region+".alloc", paths(vm.run(body("$code_alloc")), lambda v:
            Implies(And(UGE(base, lo), ULE(base, hi), ULE(old, 2**31)),
                    And(pack(v.stack) == If(room, base, I(0)), ULE(v.g[glob], hi),
                        Implies(room, UGE(v.g[glob]-base, old))))))

    depth, need, peak, delta, total = BitVecs("depth need peak delta total", 32)
    req, change, fee = BitVecs("req change fee", 16)
    vm = VM(op=I(0))
    vm.g.update({"$b_need": need, "$b_peak": peak, "$b_delta": delta, "$b_gas": total})
    q = constants["$OPTAB"].as_long()
    vm.mem = {q: req, q+4: fee, q+6: change}
    def valid(d, r, p):
        return And(UGE(d, r), ULE(d+p, 1024))
    cond = And(ULE(depth, 1024), ULE(need, 2**24), ULE(peak, 2**24),
               delta >= -2**24, delta <= 2**24, ULE(total, 950000), change >= -16, change <= 1,
               SignExt(16, change)+ZeroExt(16, req) >= 0)
    def step(v):
        g = v.g
        return Implies(cond, And(g["$b_delta"] == delta+SignExt(16, change),
            g["$b_gas"] == total+ZeroExt(16, fee), ULT(g["$b_gas"], 2**20),
            valid(depth, g["$b_need"], g["$b_peak"]) == And(valid(depth, need, peak),
            depth+delta >= ZeroExt(16, req), depth+delta+SignExt(16, change) <= 1024)))
    prove("blk_use.induction", paths(vm.run(body("$blk_use")), step))
    vm.g["$b_blk"] = I(64)
    v, = vm.run(body("$blk_close"))
    v.l = {"$ip": I(64), "$sp": I(4096)+(depth-1)*32, "$gas": gas}
    v.g["$sbase"] = I(4096)
    accept = And(valid(depth, need, peak), UGE(gas, ZeroExt(32, total)))
    prove("blk_close.begin", paths(v.run(handlers["$begin"]), lambda u:
        Implies(And(ULE(depth, 1024), ULE(need, 2**24), ULE(peak, 2**24), ULT(total, 2**20), gas >= 0),
                And(accept == (u.stop == "$dispatch"), Implies(accept, u.l["$gas"] == gas-ZeroExt(32, total))))))

    # The jump landing path inlines a second copy of BEGIN.
    landing = handlers["$land"]
    i = next(i for i, ins in enumerate(landing) if ins[:2] == ["local.set", "$n"])
    fresh = VM(ip=I(64), sp=I(4096)+(depth-1)*32, gas=gas)
    fresh.g["$sbase"] = I(4096)
    fresh.mem = v.mem
    prove("blk_close.land", paths(fresh.run(landing[i:]), lambda u:
        Implies(And(ULE(depth, 1024), ULE(need, 2**24), ULE(peak, 2**24), ULT(total, 2**20), gas >= 0),
                And(accept == (u.stop == "$dispatch"), Implies(accept, u.l["$gas"] == gas-ZeroExt(32, total))))))

    # Check slot memo hits for any key, account and cached record.
    key, stored = BitVecs("key stored", 256)
    account, owner = BitVecs("account owner", 32)
    entry = constants["$SLOT_BASE"].as_long()
    code = body("$slot")
    vm = VM().init("$slot", [account]+limbs(key))
    u, = vm.run(code[:1])
    addr = u.l["$memo"]
    prove("slot.memo.index", And(UGE(addr, 0x34000), ULE(addr, 0x340fc), addr & 3 == 0,
                                ULE(constants["$STATIC_BASE"], addr), ULE(addr+4, constants["$STATIC_END"])))
    u.l["$e"] = I(entry)
    u.mem = {entry+8*i: w for i, w in enumerate(limbs(stored))}
    u.mem[entry+128] = owner
    hit, miss = u.run(code[2:3])
    prove("slot.memo.hit", And(hit.path == And(account == owner, key == stored),
          hit.stop == "return", pack(hit.stack) == entry, miss.path == Not(hit.path), miss.stop is None))
    clear, = [ins for ins in body("$world_reset") if ins[:2] == ["memory.fill", ["i32.const", "0x34000"]]]
    clear_vm, = VM().run([clear])
    (_, length, fill, ptr), = clear_vm.events
    prove("slot.memo.reset", And(ULE(ptr, addr), UGE(ptr+length, addr+4), fill == 0))

    # Check every actual OPBASE row and one symbolic per-fork translation.
    data, = [g for g in module[1:] if g[:2] == ["data", ["i32.const", "0x21000"]]]
    rows = [bytes.fromhex(s[1:-1].replace(chr(92), "")) for s in data[2:]]
    assert len(rows) == 256 and all(len(row) == 8 for row in rows)
    opcode = BitVec("opcode", 8)
    facts = []
    for i, row in enumerate(rows):
        taken, made, since = row[:3]
        price = int.from_bytes(row[4:6], "little")
        facts.append(Implies(opcode == i, And(taken <= 17, -16 <= made-taken <= 1, price <= 32000,
                             900000+max(1000*int.from_bytes(rows[80][4:6], "little"), price) < 2**20)))
    prove("opbase.bounds", And(*facts))
    f = BitVec("fork", 32)
    u = VM(op=I(0))
    u.g["$fork"] = f
    ins, outs, since = BitVecs("inputs outputs since", 8)
    u.mem = {0x21000: ins, 0x21001: outs, 0x21002: since, 0x21004: fee}
    def table_step(v):
        if v.mem[q].size() == 64:
            return And(UGT(ZeroExt(24, since), f), v.mem[q] == 65535)
        req, made = ZeroExt(24, ins), ZeroExt(24, outs)
        return And(ULE(ZeroExt(24, since), f), v.mem[q+4] == fee,
                   SignExt(16, v.mem[q+6]) == made-req,
                   ZeroExt(16, v.mem[q]) == req,
                   Implies(ULE(depth, 1024), ULE(depth-req, ZeroExt(16, v.mem[q+2])) ==
                           And(UGE(depth, req), ULE(depth-req+made, 1024))))
    prove("init_tables", paths(u.run(body("$init_tables")[0][2:]), table_step))

    off, length = BitVecs("off len", 256)
    result = BitVec("grow_result", 64)
    for name, size_arg in [("$mem_touch", length), ("$mem_word", C(32, 256))]:
        args = limbs(off)+(limbs(length) if name == "$mem_touch" else [])+[gas]
        vm = VM().init(name, args)
        vm.g["$msize"] = old
        def expand(v, end, supplied):
            v.events.append((end, supplied))
            return [result]
        vm.calls["$mem_grow"] = expand
        end = ZeroExt(1, off)+ZeroExt(1, size_arg)
        too_big = Or(UGE(off, 2**32), UGE(size_arg, 2**32))
        grow = And(Not(too_big), size_arg != 0, UGT(end, ZeroExt(225, old)))
        def touch(v):
            if v.events:
                (limit, supplied), = v.events
                return And(grow, ZeroExt(193, limit) == end, ULE(limit, 2**33),
                           supplied == gas, pack(v.stack) == result)
            return And(Not(grow), pack(v.stack) == If(And(too_big, size_arg != 0), C(-1, 64), gas))
        prove(name[1:], paths(vm.run(body(name)), touch))

    for persist, region in enumerate(["TCODE", "PCODE"]):
        lo, hi = bounds[regions.index(region)]
        glob = "$"+region.lower()+"_top"
        vm = VM().init("$code_new", [I(persist), I(0), old])
        vm.g[glob] = base
        code = body("$code_new")
        cut = next(i for i, node in enumerate(code) if node[0] == "memory.fill")
        def allocated(u):
            end = ZeroExt(1, base)+ZeroExt(1, old)+128
            ok = ULE(end, ZeroExt(1, hi))
            return Implies(And(ULE(old, 2**31), UGE(base, lo), ULE(base, hi), base & 7 == 0),
                 And(ok == (u.stop is None), Implies(ok, And(UGE(ZeroExt(1, u.g[glob]), end),
                           ULE(u.g[glob], hi), u.g[glob] & 7 == 0))))
        prove(region+".code", paths(vm.run(code[:cut]), allocated))

    # No wrap in schedule layout, even at the maximum schedulable size.
    vm = VM(o=I(0))
    vm.mem = {0: old, 52: I(1)}
    def reserve(u, persist, size):
        u.events.append(size)
        return [I(0)]
    vm.calls["$code_alloc"] = reserve
    u, = vm.run(body("$sched_new"))
    size, = u.events
    prove("sched_new.size", Implies(ULE(old, 49152), And(ULE(size, 2**31),
          UGE(ZeroExt(32, size), 16+(old64+1)*4+(3*old64+16)*8))))

    # Absorb fast paths up to (but excluding) the common Keccak permutation.
    for nbytes in (0, 32, 64):
        vm = VM(p=I(0), n=I(nbytes))
        raw = BitVec("input", 512)
        def vector(p):
            bit = simplify(p).as_long()*8
            return Extract(bit+127, bit, raw)
        vm.vector = vector
        u, = vm.run(body("$keccak_absorb")[:2])
        if not nbytes:
            digest = bytes.fromhex("c5d2460186f7233c927e7db2dcc703c0e500b653ca82273b7bfad8045d85a470")
            prove("keccak.empty", And(u.stop == "return",
                  pack([u.mem[0x23000+8*i] for i in range(4)]) == int.from_bytes(digest, "little")))
            continue
        for op, ptr, val in u.events:
            if op == "v128.store":
                for i, x in enumerate(limbs(val)):
                    address = simplify(ptr).as_long()+8*i
                    assert address not in u.mem
                    u.mem[address] = x
        padded = ZeroExt(1600-nbytes*8, Extract(nbytes*8-1, 0, raw)) | (1 << (8*nbytes)) | (1 << 1087)
        prove("keccak.pad"+str(nbytes), And(u.stop == "$keccak_f", pack(u.stack) == 0x23000,
              pack([u.mem[0x23000+8*i] for i in range(25)]) == padded))
