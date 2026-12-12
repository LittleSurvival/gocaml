"""Run Windows-only Go programs and panic regressions using native PE32+ binaries."""
import os
from pathlib import Path
import shutil
from tempfile import TemporaryDirectory

from runner import DEFAULT_COMPILER, ROOT, build, run
from stdlib import link_imports
from stdlib_survey import inventory, require_version


HERE = ROOT / "tests"
PANICS = ("divzero", "panic", "array_bound", "negshift", "panic_flag", "slice_make")


def execute(binary):
    with binary.open("rb") as exe:
        if exe.read(2) != b"MZ":
            raise ValueError(f"not a Windows binary: {binary}")
        exe.seek(60)
        exe.seek(int.from_bytes(exe.read(4), "little"))
        if exe.read(6) != b"PE\0\0\x64\x86":
            raise ValueError(f"not a Windows x64 binary: {binary}")
        exe.seek(18, 1)
        if exe.read(2) != b"\x0b\x02":
            raise ValueError(f"not PE32+: {binary}")
    return run([binary], binary.parent, seconds=15, extra_env={"GOTRACEBACK": "none", "TZ": "UTC"})


def compare(path, panic):
    with TemporaryDirectory(prefix="gocaml-win-") as temp:
        work = Path(temp)
        source = work / "main.go"
        shutil.copyfile(path, source)
        for level in ("go", "--check", "-O0", "-O2"):
            binary = work / (level + ".exe")
            if level == "--check":
                result = run([DEFAULT_COMPILER, level, source], work, compiling=True)
            else:
                compiler = None if level == "go" else DEFAULT_COMPILER
                result = build(compiler, [source], binary, level)
            if result.rc:
                raise RuntimeError(f"{path} {level}: {result.summary()}")
            if level == "--check":
                continue
            actual = execute(binary)
            if level == "go":
                reference = actual
                if actual.rc != (2 if panic else 0) or (panic and b"panic: " not in actual.err):
                    raise ValueError(f"{path} unexpected Go result: {actual.summary()}")
                if path.name == "utf8.go" and actual != (0, "windows amd64 6 GO 語言🦊\n".encode(),
                                                         "a\x00é\r\n尾\n".encode()):
                    raise ValueError(f"unexpected target or bytes: {actual.summary()}")
            elif actual != reference:
                raise ValueError(f"{path} Go {reference.summary()} vs {level} {actual.summary()}")
        print(f"PASS {path.relative_to(ROOT)}", flush=True)


def check_race_import():
    # Keep the Go 1.22.12 Windows internal linker failure isolated. All
    # remaining packages must also execute together with CGO_ENABLED=0.
    public = {name for name, row in inventory().items() if row["group"] == "public"}
    public.remove("runtime/race")
    for group in (public, {"runtime/race"}):
        result = link_imports(DEFAULT_COMPILER, group)
        if result["status"] != "passed" or result["executed"] != ["go", "-O0", "-O2"]:
            raise RuntimeError(f"Windows split import check failed: {result}")
        native = result["reference"]["CGO_ENABLED=0"]
        if group is public and native != "linked":
            raise RuntimeError(f"unexpected linker error without runtime/race: {native}")
        print(f"{len(group)} imports: Go CGO_ENABLED=0 {native.splitlines()[-1]}, "
              "gocaml -O0/-O2 passed", flush=True)


if __name__ == "__main__":
    if os.name != "nt":
        raise SystemExit("Requires native Windows Python")
    require_version()
    check_race_import()
    for name in ("platform", "utf8"):
        compare(HERE / "windows" / (name + ".go"), False)
    for name in PANICS:
        compare(ROOT / "tests_backend" / (name + ".go"), True)
