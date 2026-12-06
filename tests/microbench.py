"""Per-opcode cost microbenchmark for guillotine-wasm-bench.

Builds small loop workloads (2,000 iterations of one opcode sequence),
times them, and prints nanoseconds per iteration above the empty loop.
Usage (in the container, NEED_BENCH=1 for the Zig column):
  python3 tests/microbench.py [bench-binary ...]
"""

import json
import os
import subprocess
import sys

N = 2000
BODIES = {
    "empty": "",
    "push_pop": "5f50",
    "add": "600160020150",
    "mul": "6003600202" + "50",
    "div_small": "6003606404" + "50",
    "div_128": "6003" + "6f" + "ff" * 16 + "04" + "50",
    "div_256": "7f" + "11" * 32 + "7f" + "ff" * 32 + "04" + "50",
    "div_256_96": "6b" + "ab" * 12 + "7f" + "ff" * 32 + "04" + "50",
    "mod_256_128": "6f" + "ab" * 16 + "7f" + "ff" * 32 + "06" + "50",
    "sdiv": "6003606405" + "50",
    "addmod": "6007600360640850",
    "mulmod": "6007600360640950",
    "addmod_256": "7f" + "71" * 32 + "7f" + "ab" * 32 + "7f" + "cd" * 32 + "08" + "50",
    "mulmod_256": "7f" + "f1" * 32 + "7f" + "ab" * 32 + "7f" + "cd" * 32 + "09" + "50",
    "exp": "600a60030a50",
    "slt": "600160021250",
    "shr": "7f" + "ab" * 32 + "60e01c50",
    "byte": "7f" + "ab" * 32 + "60031a50",
    "signextend": "60ff60000b50",
    "mstore": "60aa5f52",
    "mload": "5f5150",
    "mstore8": "60aa5f53",
    "keccak32": "60205f2050",
    "keccak64": "60405f2050",
    "sload": "5f5450",
    "sstore": "60015f55",
    "tload": "5f5c50",
    "tstore": "60015f5d",
    "calldatacopy": "60205f5f37",
    "codecopy": "60205f5f39",
    "calldataload": "5f3550",
    "caller": "3350",
    "timestamp": "4250",
    "balance_self": "3031" + "50",
    "selfbalance": "4750",
    "log0": "60205fa0",
    "dup_swap": "60016002808291505050",
    "jump": "",  # replaced by a PUSH/JUMP/JUMPDEST body in workload()
}


def loop(body):
    # PUSH2 N; JUMPDEST; body; PUSH1 1; SWAP1; SUB; DUP1; PUSH2 3; JUMPI; STOP
    return "61%04x" % N + "5b" + body + "600190038061000357" + "00"


def workload(name, body):
    code = loop(body)
    if name == "jump":
        # PUSH2 N; JUMPDEST(3); PUSH2 x; JUMP; JUMPDEST(x); counter--; DUP1; PUSH2 3; JUMPI; STOP
        code = "61%04x" % N + "5b" + "610008" + "56" + "5b" + "600190038061000357" + "00"
    return {
        "name": name,
        "category": "micro",
        "source": "tests/microbench.py",
        "description": f"{N} iterations of {name}",
        "hardfork": "OSAKA",
        "jit_eligible": False,
        "block": {"number": "0x1", "timestamp": "0x1", "coinbase": "0x" + "00" * 20, "basefee": "0x0",
                  "prevrandao": "0x" + "00" * 32, "gas_limit": "0x7fffffffffffffff", "chain_id": "0x1"},
        "accounts": [
            {"address": "0x" + "11" * 20, "balance": "0x7f" + "ff" * 31, "nonce": 0, "code": "0x", "storage": []},
            {"address": "0x" + "cc" * 20, "balance": "0x64", "nonce": 1, "code": "0x" + code, "storage": []},
        ],
        "tx": {"caller": "0x" + "11" * 20, "to": "0x" + "cc" * 20, "value": "0x0", "input": "0x" + "11" * 64,
               "gas_limit": "0x1000000", "gas_price": "0x0", "nonce": 0, "access_list": []},
    }


def run(binary, engine, path, mode):
    args = [binary, "--workload", path, "--engine", engine, "--mode", mode, "--warmup", "3",
            "--min-samples", "15", "--max-samples", "15", "--target-ms", "0"]
    proc = subprocess.run(args, capture_output=True, text=True)
    if proc.returncode:
        return None
    row = json.loads(proc.stdout)
    return row["median_ns"] if row.get("success") else None


def label(binary):
    return os.path.basename(os.path.dirname(binary)) or binary


if __name__ == "__main__":
    bins = sys.argv[1:] or ["./build/guillotine-wasm-bench"]
    engines = [("guillotine-wasm", b) for b in bins]
    if os.path.exists("/tmp/bins/guillotine-compare"):
        engines.append(("guillotine", "/tmp/bins/guillotine-compare"))
    os.makedirs("/tmp/mb", exist_ok=True)
    for mode in ("warm", "cold"):
        print(f"== {mode}: ns per iteration above the empty loop (empty row: whole loop iteration)")
        print(f"{'case':14}" + "".join(f"{label(b):>14}" for _, b in engines))
        base = {}
        for name, body in BODIES.items():
            path = f"/tmp/mb/{name}.json"
            json.dump(workload(name, body), open(path, "w"))
            cells = []
            for engine, binary in engines:
                t = run(binary, engine, path, mode)
                if t is None:
                    cells.append(f"{'fail':>14}")
                    continue
                if name == "empty":
                    base[binary] = t
                    cells.append(f"{t / N:14.2f}")
                else:
                    cells.append(f"{(t - base.get(binary, 0)) / N:14.2f}")
            print(f"{name:14}" + "".join(cells), flush=True)
