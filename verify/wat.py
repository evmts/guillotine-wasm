"""Folded WAT symbolic interpreter for the validated normal build.

Only the instruction subset reached by the proofs is supported. Branches
terminate a basic block. Loop cut points and call summaries are explicit.
"""
import re
from pathlib import Path
from copy import copy as shallow
from z3 import *


def parse(source):
    stack = [[]]
    for t in re.findall(r';;[^\n]*|"(?:\\.|[^"\\])*"|[()]|[^\s()"]+', source):
        if t.startswith(";;"):
            continue
        if t == "(":
            stack.append([])
        elif t == ")":
            node = stack.pop()
            stack[-1].append(node)
        else:
            stack[-1].append(t)
    assert len(stack) == 1
    return stack[0]


module, = parse(Path("build/guillotine.wat").read_text())
funcs = {f[1]: f[2:] for f in module[1:] if f[0] == "func" and isinstance(f[1], str)}
C = BitVecVal
I = lambda n: C(n, 32)
constants = {g[1]: I(int(g[3][1], 0)) for g in module[1:]
             if g[0] == "global" and g[2] == "i32" and g[3][0] == "i32.const"}


def walk(node):
    if isinstance(node, list):
        yield node
        for child in node:
            yield from walk(child)


handlers = {}
for parent in walk(funcs["$run"]):
    for i, child in enumerate(parent):
        if isinstance(child, list) and child[0] == "block":
            handlers[child[1]] = parent[i+1:]
table, = [n for n in walk(funcs["$run"]) if n[0] == "br_table"]


def limbs(x):
    return [Extract(i+63, i, x) for i in range(0, x.size(), 64)]


def pack(xs):
    return Concat(*xs[::-1]) if len(xs) > 1 else xs[0]


def clz(x):
    r = C(x.size(), 64)
    for i in range(x.size()):
        r = If(Extract(i, i, x) == 1, C(x.size()-1-i, 64), r)
    return r


def body(name):
    return [n for n in funcs[name] if n[0] not in ("local", "param", "result", "export", "type")]


def flatten(code):
    for node in code:
        op, *args = node
        if op in ("block", "loop"):
            yield (op, args[0], args[1:])
        elif op == "if":
            args = [a for a in args if a[0] != "result"]
            cond, yes, *no = args
            assert yes[0] == "then"
            yield from flatten([cond])
            yield ("if", yes[1:], no[0][1:] if no else [])
        else:
            yield from flatten(a for a in args if isinstance(a, list))
            yield (op, *[a for a in args if isinstance(a, str)])


class VM:
    def __init__(self, **locals_):
        self.l = {"$"+k: v for k, v in locals_.items()}
        self.g = constants.copy()
        self.mem = {}
        self.stack = []
        self.path = BoolVal(True)
        self.stop = None
        self.calls = {}
        self.events = []
        self.mul = lambda x, y: ZeroExt(64, x)*ZeroExt(64, y)

    def fork(self):
        v = shallow(self)
        for k in ("l", "g", "mem", "stack", "events"):
            setattr(v, k, getattr(self, k).copy())
        return v

    def init(self, name, args):
        params = [a[1] for a in funcs[name] if a[0] == "param"]
        assert len(params) == len(args), name
        self.l.update(zip(params, args))
        for a in funcs[name]:
            if a[0] == "local":
                self.l[a[1]] = C(0, int(a[2][1:]))
        return self

    def run(self, code):
        return self.execute(list(flatten(code)))

    def execute(self, ops):
        pop = self.stack.pop
        for i, (op, *args) in enumerate(ops):
            if op in ("block", "loop"):
                label, code = args
                for u in self.run(code):
                    if u.stop not in (None, label):
                        yield u
                    else:
                        repeat = op == "loop" and u.stop == label
                        u.stop = None
                        yield from u.execute(ops[i if repeat else i+1:])
                return
            if op in ("if", "br_if"):
                cond = simplify(pop() != 0)
                yes, no = args if op == "if" else ([["br", args[0]]], [])
                for test, branch in ((cond, yes), (Not(cond), no)):
                    if not is_false(simplify(test)):
                        v = self.fork()
                        v.path = And(self.path, test)
                        yield from v.execute(list(flatten(branch)) + ops[i+1:])
                return
            if op == "return_call":
                self.stop = args[0]
                break
            if op in ("return", "br", "unreachable"):
                self.stop = args[0] if args else op
                break
            if op == "call":
                name, = args
                n = sum(a[0] == "param" for a in funcs[name])
                argv = [pop() for _ in range(n)][::-1]
                if name in self.calls:
                    self.stack.extend(self.calls[name](self, *argv))
                else:
                    child = self.fork()
                    child.stack, child.l = [], {}
                    for v in child.init(name, argv).run(body(name)):
                        if v.stop == "unreachable":
                            yield v
                            continue
                        assert v.stop in (None, "return")
                        out = self.fork()
                        out.g, out.mem, out.path, out.events = v.g, v.mem, v.path, v.events
                        out.stack.extend(v.stack)
                        yield from out.execute(ops[i+1:])
                    return
                continue
            self.step(op, args)
        yield self

    def step(self, op, args):
        pop, push = self.stack.pop, self.stack.append
        if op == "select":
            c, b, a = pop(), pop(), pop()
            push(If(c != 0, a, b))
            return
        if op in ("memory.fill", "memory.copy"):
            # Record arguments in pop order. These proofs check the operation
            # sequence only and never read the written bytes symbolically.
            self.events.append((op, pop(), pop(), pop()))
            return
        if op == "v128.const":
            assert args[0] == "i64x2"
            push(pack([C(int(i, 0), 64) for i in args[1:]]))
            return
        if op == "i8x16.shuffle":
            joined = Concat(pop(), pop())
            push(pack([Extract(8*int(i)+7, 8*int(i), joined) for i in args]))
            return
        if op == "i64x2.extract_lane":
            push(limbs(pop())[int(args[0])])
            return
        if op == "i64x2.splat":
            x = pop()
            push(Concat(x, x))
            return
        if op == "i64x2.replace_lane":
            x, xs = pop(), limbs(pop())
            xs[int(args[0])] = x
            push(pack(xs))
            return
        ty, ins = op.split(".")
        if ty in ("local", "global"):
            d = self.l if ty == "local" else self.g
            key, = args
            if ins == "get":
                push(d[key])
            elif ins == "set":
                d[key] = pop()
            elif ins == "tee":
                d[key] = self.stack[-1]
            else:
                raise ValueError(op)
            return
        w = int(ty[1:])
        if ins.startswith(("load", "store")):
            store = ins.startswith("store")
            if store:
                val = pop()
            off = sum(int(a[7:], 0) for a in args if a.startswith("offset="))
            ptr = simplify(pop())
            if op == "i32.load8_u" and hasattr(self, "byte"):
                push(ZeroExt(24, self.byte(ptr + off)))
                return
            if ty == "v128":
                self.events.append((op, ptr+off, val if store else None))
                if not store:
                    word = self.vector(ptr+off)
                    push(ZeroExt(64, Extract(63, 0, word)) if ins == "load64_zero" else word)
                return
            if op == "i64.load" and hasattr(self, "read64"):
                push(self.read64(self, ptr+off))
                return
            addr = ptr.as_long() + off
            bits = int(re.search(r'\d+', ins)[0]) if re.search(r'\d+', ins) else w
            if store:
                self.mem[addr] = Extract(bits-1, 0, val)
            else:
                val = self.mem[addr]
                assert val.size() == bits, (op, addr)
                push((SignExt if ins.endswith("_s") else ZeroExt)(w-bits, val))
            return
        if ins == "const":
            push(C(int(args[0], 0), w))
            return
        if ins in ("add128", "sub128"):
            b, a = Concat(pop(), pop()), Concat(pop(), pop())
            self.stack.extend(limbs(a+b if ins == "add128" else a-b))
            return
        b = pop()
        unary = {"eqz": lambda: If(b == 0, I(1), I(0)), "clz": lambda: clz(b),
                 "extend_i32_u": lambda: ZeroExt(32, b), "wrap_i64": lambda: Extract(31, 0, b)}
        if ins in unary:
            push(unary[ins]())
            return
        a = pop()
        if ins == "mul_wide_u":
            self.stack.extend(limbs(self.mul(a, b)))
            return
        binary = {"add": lambda: a+b, "sub": lambda: a-b, "mul": lambda: a*b,
                  "or": lambda: a|b, "and": lambda: a&b, "xor": lambda: a^b,
                  "shl": lambda: a << (b & (w-1)), "shr_u": lambda: LShR(a, b & (w-1)),
                  "shr_s": lambda: a >> (b & (w-1)), "div_u": lambda: UDiv(a, b),
                  "rem_u": lambda: URem(a, b), "lt_s": lambda: a < b,
                  "le_s": lambda: a <= b, "gt_s": lambda: a > b, "ge_s": lambda: a >= b,
                  "eq": lambda: a == b, "ne": lambda: a != b, "lt_u": lambda: ULT(a, b),
                  "gt_u": lambda: UGT(a, b), "le_u": lambda: ULE(a, b), "ge_u": lambda: UGE(a, b)}
        r = binary[ins]()
        push(If(r, I(1), I(0)) if is_bool(r) else r)


def run(name, *args):
    return VM().init(name, args).run(body(name))


def value(name, *args):
    v, = run(name, *args)
    assert is_true(simplify(v.path))
    return pack(v.stack)
