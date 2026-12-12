"""Exercise the LLVM bridge ABI with a separately linked C test double."""
from pathlib import Path
from shutil import copy
from subprocess import run
from tempfile import TemporaryDirectory
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.dont_write_bytecode = True
sys.path.insert(0, str(HERE.parent))
from check import instrument, observe


INVALID = b"0 0 0 0 -2147483648 0 -9223372036854775808 9223372036854775808\n"
FLOATS = (b"true false false true true true\n"
          b"2 7 -13 -2 -2 5 -5\n" + INVALID * 2 +
          b"-2 254 -2 65534 -2 4294967294 -2 18446744073709551614\n")
EXCHANGE = (b"true x\0y 33 33 98 false true\n35 2 66\n77\n" + FLOATS * 2 +
            b"0 0 0 0 -2147483648 0 -9223372036854775808 13835058055282163712\n" +
            INVALID + b"0 0 0 0 -2147483648 3 4294967299 4294967299\n-127 8193\n")


def test(work):
    def invoke(*args, **kwargs):
        return run(args, cwd=work, check=True, timeout=60, **kwargs)

    files = ["ir.ml", "erase.ml", "llvm.ml"]
    for name in files:
        copy(ROOT / "lib" / name, work)
    copy(HERE / "program.ml", work)
    invoke("ocamlfind", "ocamlopt", "-package", "zarith", "-linkpkg",
           *files, "program.ml", "-o", "generate")
    sanitizer = ["-fsanitize=address,undefined", "-fno-sanitize-recover=all"]
    invoke("gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
           *sanitizer, HERE / "owners.c", ROOT / "runtime/runtime.c", "-o", "owners")
    invoke("./owners")
    print("weak allocator and owner table OK")
    failures = {
        "cap": "makeslice: cap out of range",
        "tag": "invalid bridge result tag",
        "offset": "invalid bridge slice offset",
        "length": "invalid bridge slice size",
        "alias": "invalid bridge slice alias",
        "root": "invalid bridge slice alias",
        "string": "unexpected bridge owner",
        "callback": "invalid pinned bridge result",
        "alignment": "invalid pinned bridge slice",
    }
    for case, reason in failures.items():
        result = run(["./owners", case], cwd=work, capture_output=True, timeout=10)
        expected = f"panic: runtime error: {reason}\n".encode()
        if (result.returncode, result.stdout, result.stderr) != (2, b"", expected):
            raise SystemExit(f"unsafe result for malformed {case}: {result!r}")
    print(len(failures), "malformed descriptors rejected")
    for case, expected in [("bare", FLOATS), ("bridge", EXCHANGE)]:
        # The bare build deliberately links neither the Go library nor the stub.
        native = [ROOT / "runtime/runtime.c"]
        if case == "bridge":
            native.append(HERE / "stub.c")
        for opt, passes in [("O0", "verify"), ("O2", "verify,default<O2>,verify")]:
            with (work / "input.ll").open("wb") as output:
                invoke("./generate", case, opt, stdout=output)
            ir = work / "module.ll"
            invoke("opt", "-S", f"-passes={passes}", "input.ll", "-o", ir)
            for source, flags in [(ir, []), (instrument(ir), sanitizer)]:
                invoke("llc", f"-O={opt[1]}", "-filetype=obj", "-relocation-model=pic",
                       source, "-o", "module.o")
                invoke("gcc", "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror",
                       *flags, "module.o", *native, "-o", "native")
                result = observe(work / "native")
                if result != (0, b"", expected):
                    raise SystemExit(f"{case} {opt} {source.name} mismatch: {result!r}")
                print(case, opt, source.name, "OK")


if __name__ == "__main__":
    with TemporaryDirectory() as path:
        test(Path(path))
