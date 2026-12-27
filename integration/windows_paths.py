"""Check that Windows paths stay filenames through LLVM and final publication."""
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory, gettempdir


BIN = Path(__file__).resolve().parents[1] / "_windows/bin"
PROGRAM = b'package main\nfunc main() { println("ok") }\n'
LIBRARY = b'package main\nimport "strings"\nfunc main() { println(strings.ToUpper("ok")) }\n'


def require(condition, *detail):
    if not condition:
        raise AssertionError(detail)


def extended(path):
    # Python must be able to create and clean the test tree even when the
    # host hasn't enabled long paths. Give gocaml ordinary paths throughout.
    raw = str(path)
    if raw.startswith("\\\\"):
        return Path("\\\\?\\UNC\\" + raw[2:])
    return Path("\\\\?\\" + raw)


def check(work):
    env = dict(os.environ, TEMP=str(work), TMP=str(work))
    env.pop("GOCAML_STDLIB", None)

    def compile_go(*args, fail=False, **extra):
        result = subprocess.run([BIN / "gocaml.exe", *args], cwd=work, env={**env, **extra},
                                capture_output=True, timeout=60)
        require(0 < result.returncode < 256 if fail else result.returncode == 0,
                args, result.returncode, result.stderr)
        return result

    def nested(length):
        path = work
        while len(str(path)) < length:
            path /= "x" * min(120, max(1, length - len(str(path)) - 1))
        extended(path).mkdir(parents=True, exist_ok=True)
        return path

    src = work / "main.go"
    src.write_bytes(PROGRAM)
    output = work / "normal.exe"
    compile_go(src, "-o", output)
    expected = output.read_bytes()
    require(expected[:2] == b"MZ", "invalid reference PE")
    ir = compile_go(src, "--emit-llvm", "-o", "-").stdout
    require(b"target triple" in ir, "missing IR")

    # LLVM treats a leading hyphen as an option even for a compiler-created file.
    for folder in ("-scratch 記錄", str(nested(250)), str(nested(280))):
        directory = extended(work / folder)
        directory.mkdir(exist_ok=True)
        before = set(directory.iterdir())
        for args in ([], ["--emit-llvm", "-o", "-"]):
            result = compile_go(src, *args, TEMP=folder, TMP=folder)
            if args:
                require(result.stdout == ir, folder, "changed IR")
            else:
                require((work / "a.exe").read_bytes() == expected, folder, "changed PE")
        require(set(directory.iterdir()) == before, folder, "leaked temporary output")

    deep = nested(280)
    source = deep / "套件.go"
    extended(source).write_bytes(PROGRAM)
    compile_go("--check", str(source) + ". ")
    compile_go("--check", str(deep) + r"\.\..\\" + deep.name + r"\套件.go")
    if work.drive.endswith(":"):
        compile_go("--check", str(source)[2:])
        compile_go("--check", work.drive + str(source.relative_to(work)))
        # A drive-relative tool search entry resolves against the caller's
        # directory and must not be accepted as an absolute tool location.
        tool = shutil.which("opt.exe")
        if tool and Path(tool).drive.lower() == work.drive.lower():
            relative = work.drive + os.path.relpath(Path(tool).parent, work)
            missing = compile_go("--emit-llvm", src, fail=True, PATH=relative,
                                 GOCAML_TOOLCHAINS=str(work), ProgramFiles=str(work))
            require(b"opt.exe missing" in missing.stderr, missing)
    for directory in (nested(250), deep):
        target = directory / "compiled program.exe"
        compile_go(source, "-o", target)
        require(extended(target).read_bytes() == expected, "wrong long-path result")
        require(not list(extended(directory).glob("*.part*")), directory, "partial output")
    # Long paths must retain the same identity through distinct names,
    # including a hard link that cannot be detected by comparing strings.
    linked = deep / "second name.go"
    os.link(extended(source), extended(linked))
    for alias in (str(source).upper(), str(source) + ". ", str(linked)):
        error = compile_go(source, "-o", alias, fail=True)
        require(b"overwrite an input" in error.stderr and extended(source).read_bytes() == PROGRAM, error)
        error = compile_go("--check", source, alias, fail=True)
        require(b"duplicate input" in error.stderr, error)
    require(extended(source).samefile(extended(linked)), "input hard link replaced")

    src.write_bytes(LIBRARY)
    compile_go(src, "-o", output)
    expected = output.read_bytes()
    sdk = work / "-library 套件"
    shutil.copytree(BIN / "_stdlib", sdk)
    for folder in (sdk.name, str(deep / "sdk")):
        path = work / folder
        if path != sdk:
            sdk.rename(extended(path))
        compile_go(src, "-o", "library.exe", GOCAML_STDLIB=folder)
        require((work / "library.exe").read_bytes() == expected, folder, "changed SDK output")


if __name__ == "__main__":
    if sys.platform != "win32":
        raise SystemExit("Requires native Windows Python")
    parent = Path(gettempdir()).resolve()
    with TemporaryDirectory(prefix="gocaml-paths-", dir=extended(parent)) as temp:
        check(parent / Path(temp).name)
    print("Windows relative SDK, temporary, source and output path checks passed")
