"""Native Windows x64 runtime probes and differential tests against Go 1.22.12."""
import argparse
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory

sys.dont_write_bytecode = True
from check import ROOT, check_layout, check_malformed_owners, runtime_abi


HERE = ROOT / "tests_backend"
TRIPLE = "x86_64-w64-windows-gnu"
CFLAGS = ["--target=" + TRIPLE, "-std=c11", "-O2", "-Wall", "-Wextra", "-Werror"]
LINK = ["-fuse-ld=lld", "-Wl,--no-insert-timestamp"]


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def invoke(work, env, *args, build=True):
    p = subprocess.run(args, cwd=work, env=env, capture_output=True,
                       timeout=90 if build else 20)
    if build and p.returncode:
        raise RuntimeError(f"{args!r} failed: {p.stdout[:500]!r} {p.stderr[:1200]!r}")
    return p.returncode, p.stdout, p.stderr


def check_coff(binary, executable):
    data = binary.read_bytes()
    offset = 0
    if executable:
        require(data[:2] == b"MZ", f"missing DOS header in {binary}")
        pe = int.from_bytes(data[60:64], "little")
        require(data[pe:pe + 4] == b"PE\0\0", f"missing PE header in {binary}")
        offset = pe + 4
    require(data[offset:offset + 2] == b"\x64\x86", f"wrong machine in {binary}")
    require(data[offset + 4:offset + 8] == bytes(4), f"nonzero timestamp in {binary}")


def runtime(work, env):
    source = ROOT / "runtime/runtime.c"
    obj = work / "runtime.o"
    invoke(work, env, "clang", *CFLAGS, "-c", source, "-o", obj)
    check_coff(obj, False)
    exe = work / "probe.exe"
    invoke(work, env, "clang", *CFLAGS, HERE / "windows_console.c", obj, *LINK, "-o", exe)
    check_coff(exe, True)
    expected = "界\0🙃".encode() + b"\xff\n-9223372036854775808 18446744073709551615\n"
    observed = invoke(work, env, exe, build=False)
    require(observed == (0, expected, expected), f"redirected output differs: {observed!r}")
    observed = invoke(work, env, exe, "bounds", build=False)
    require(observed == (2, b"", b"panic: runtime error: index out of range "
                         b"[18446744073709551615] with length 4\n"),
            f"bounds panic differs: {observed!r}")
    # Use a hidden, independent console. Pipes cannot test the Unicode API.
    startup = subprocess.STARTUPINFO()
    startup.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    startup.wShowWindow = subprocess.SW_HIDE
    subprocess.run([exe, "console"], cwd=work, env=env, check=True, timeout=15,
                   startupinfo=startup, creationflags=subprocess.CREATE_NEW_CONSOLE)
    owner = work / "owners.exe"
    invoke(work, env, "clang", *CFLAGS, HERE / "bridge/owners.c", obj, *LINK, "-o", owner)
    invoke(work, env, owner)
    check_malformed_owners(owner, env)
    ir = work / "runtime.ll"
    invoke(work, env, "clang", *CFLAGS, "-S", "-emit-llvm", source, "-o", ir)
    print("Windows console, redirected bytes, 64-bit panic, COFF and owner checks passed")
    return runtime_abi(ir.read_text(encoding="utf8"), "define")


def check_outputs(work, env, compiler, case, level, binary, abi):
    check_coff(binary, True)
    for flag, suffix in [("--emit-llvm", ".ll"), ("-S", ".s"), ("-c", ".o"), ("", ".exe")]:
        a, b = work / ("first" + suffix), work / ("second" + suffix)
        if not flag:
            a = binary
        else:
            invoke(work, env, compiler, level, flag, "-o", a, case)
        invoke(work, env, compiler, level, *([flag] if flag else []), "-o", b, case)
        require(a.read_bytes() == b.read_bytes(), f"{case.name} {level} {suffix} is not reproducible")
        if flag == "-c":
            check_coff(a, False)
        if flag == "--emit-llvm":
            ir = a.read_text(encoding="utf8")
            require(f'target triple = "{TRIPLE}"' in ir and "extern_weak" not in ir,
                    "invalid Windows target or weak reference")
            if level == "-O0":
                check_layout(a, abi)
                hooks = "ptr null, ptr null" if case.parent == HERE else (
                    "ptr @gocaml_backing, ptr @gocaml_unpin")
                require(f"call void @gocaml_runtime_init({hooks})" in ir, f"incorrect hooks for {case}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--runtime-only", action="store_true")
    parser.add_argument("--compiler", type=Path, default=ROOT / "_windows/bin/gocaml.exe")
    parser.add_argument("--go", type=Path, default=shutil.which("go"))
    parser.add_argument("--bridge", action="store_true", help="also test the prebuilt SDK")
    parser.add_argument("--jobs", type=int, default=2)
    args = parser.parse_args()
    if os.name != "nt" or args.jobs < 1:
        parser.error("requires Windows and a positive worker count")
    env = {k: v for k, v in os.environ.items()
           if not k.startswith(("GO", "CGO_")) or k == "GOCAML_TOOLCHAINS"}
    env.update(GOTRACEBACK="none", TZ="UTC", GOMAXPROCS="2", GOENV="off",
               GOFLAGS="", GOWORK="off", GOOS="windows", GOARCH="amd64", GOAMD64="v1", CGO_ENABLED="0",
               GOPROXY="off", GOSUMDB="off", GOTOOLCHAIN="local")
    path = os.pathsep.join(p for p in env["PATH"].split(os.pathsep)
                           if p and not shutil.which("go", path=p))
    native = dict(env, PATH=path)
    require(shutil.which("go", path=path) is None, "Go remains on candidate PATH")
    with TemporaryDirectory() as folder:
        work = Path(folder)
        abi = runtime(work, native)
        if args.runtime_only:
            return
        if args.go is None:
            parser.error("pass --go with the Go 1.22.12 executable")
        go = args.go.resolve()
        env["GOROOT"] = str(go.parent.parent)
        version = invoke(work, env, go, "env", "GOVERSION")[1].strip()
        require(version == b"go1.22.12", f"unexpected oracle {version!r}")
    compiler = args.compiler.resolve()
    cases = sorted(HERE.glob("*.go"))
    if args.bridge:
        cases += sorted((HERE / "bridge").glob("*.go"))

    def compare(case):
        with TemporaryDirectory() as folder:
            work = Path(folder)
            reference = work / "reference.exe"
            invoke(work, env, go, "build", "-o", reference, case)
            expected = invoke(work, env, reference, build=False)
            for level in ("-O0", "-O2"):
                output = work / (level[1:] + ".exe")
                invoke(work, native, compiler, level, "-o", output, case)
                actual = invoke(work, native, output, build=False)
                require(actual == expected, f"{case.name} {level}: {actual!r} vs {expected!r}")
                if case.name in ("strings.go", "api.go"):
                    check_outputs(work, native, compiler, case, level, output, abi)
        return case.name

    with ThreadPoolExecutor(max_workers=args.jobs) as pool:
        for name in pool.map(compare, cases):
            print(name, "O0 O2 OK", flush=True)
    print(f"{len(cases)} Windows programs passed at both optimization levels")


if __name__ == "__main__":
    main()
