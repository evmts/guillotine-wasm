"""Require solver counterexamples for three validated WAT mutations."""
from pathlib import Path
from shutil import copytree
from subprocess import run
from tempfile import TemporaryDirectory
from copies import copies
from prove import prove, paths
from wat import funcs, parse, sat


def control(file, name, before, after, expected):
    with TemporaryDirectory() as tmp:
        root = Path(tmp)
        copytree("src", root / "src")
        copytree("scripts", root / "scripts")
        path = root / "src" / file
        source = path.read_text()
        start = source.index("(func " + name)
        end = source.find("\n(func ", start + 1)
        if end < 0:
            end = len(source)
        code = source[start:end]
        if code.count(before) != 1:
            raise AssertionError((name, "mutation site changed"))
        path.write_text(source[:start] + code.replace(before, after) + source[end:])
        run(["./scripts/build.sh"], cwd=root, check=True)
        module, = parse((root / "build/guillotine.wat").read_text())
        mutant, = [f[2:] for f in module[1:] if f[:2] == ["func", name]]
        original = funcs[name]
        try:
            funcs[name] = mutant
            copies(prove, paths)
        except AssertionError as error:
            detail = error.args[0] if error.args else None
            if not isinstance(detail, tuple) or detail[:2] != (expected, sat):
                raise
            print(f"{expected} counterexample for {before} -> {after}")
        else:
            raise AssertionError((name, "mutation survived"))
        finally:
            funcs[name] = original


if __name__ == "__main__":
    copies(prove, paths)
    control("41_memory.wat", "$copy_padded", "(i32.const 0)", "(i32.const 1)", "copy.padded")
    control("57_interp_env.wat", "$op_mcopy", "(i64.const 3)", "(i64.const 4)", "copy.mcopy")
    control("57_interp_env.wat", "$op_mcopy", "(i32.const 96)", "(i32.const 64)", "copy.mcopy")
