"""Differential checks for the prebuilt standard library and long-lived slices."""
import argparse
import os
from pathlib import Path
from shutil import copy, copytree
from subprocess import run
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
from check import instrument

PANIC_CASES = {"failure.go", "sliceneg.go", "slicestore.go", "unicode.go"}


def exercise(compiler, work, sanitize):
    archive = work / "_stdlib/libgocamlstd.a"
    copytree(compiler.parent / "_stdlib", archive.parent)
    copy(compiler, work / "gocaml")
    env = dict(os.environ, GOCAML_STDLIB=str(archive.parent), GOGC="10",
               GOMAXPROCS="2", GOTRACEBACK="none", GOTOOLCHAIN="local")

    def invoke(*args):
        run(args, check=True, env=env, cwd=work, timeout=90)

    def observe(name):
        proc = run([work / name], env=env, cwd=work, timeout=45, capture_output=True)
        return proc.returncode, proc.stdout, proc.stderr

    flags = ["-fsanitize=address,undefined", "-fno-sanitize-recover=all"]
    if sanitize:
        invoke("gcc", "-std=c11", "-O2", *flags, "-c", ROOT / "runtime/runtime.c",
               "-o", "runtime.o")
    for case in sorted(HERE.glob("*.go")):
        invoke("go", "build", "-o", "oracle", case)
        expected = observe("oracle")
        if expected[0] != (2 if case.name in PANIC_CASES else 0) or not expected[2]:
            raise SystemExit(f"invalid reference result for {case.name}: {expected!r}")
        for level in ("-O0", "-O2"):
            invoke("./gocaml", level, "-o", "native", case)
            modes = ["native"]
            if sanitize:
                ir = work / "module.ll"
                invoke("./gocaml", level, "--emit-llvm", "-o", ir, case)
                invoke("llc", f"-O={level[-1]}", "-filetype=obj", "-relocation-model=pic",
                       instrument(ir), "-o", "module.o")
                invoke("gcc", *flags, "module.o", "runtime.o", archive, "-pthread",
                       "-lm", "-ldl", "-o", "sanitized")
                modes.append("sanitized")
            for mode in modes:
                actual = observe(mode)
                if actual != expected:
                    raise SystemExit(f"{case.name} {level} {mode}: {actual!r} vs {expected!r}")
                print(case.name, level, mode, "OK", flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "gocaml")
    parser.add_argument("--sanitize-generated", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as path:
        exercise(args.compiler.resolve(), Path(path), args.sanitize_generated)
