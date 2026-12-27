"""Build, test and install the native Windows x64 compiler and its fixed SDK."""
import argparse
import hashlib
import os
from pathlib import Path
import platform
import shutil
import stat
import subprocess
import sys
from tempfile import TemporaryDirectory

from install_windows import digest

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / "_windows"
BIN = OUT / "bin"
SDK = ("catalog.tsv", "catalog-cgo.tsv", "libgocamlstd.a")
STAMP = OUT / "sdk.sha256"
COMPILER_STAMP = OUT / "compiler.sha256"
DUNE_DIR = OUT / "dune"
GO_VERSION = "go1.22.12 windows/amd64"


def run(*args, env=None, cwd=ROOT, capture=False):
    proc = subprocess.run(args, cwd=cwd, env=env, check=True,
                          stdout=subprocess.PIPE if capture else None)
    if capture:
        return proc.stdout.decode("utf-8").strip()


def require_tool(name):
    value = shutil.which(name + ".exe")
    if not value:
        raise SystemExit(f"{name}.exe missing. See docs/INSTALL.md for the Windows prerequisites.")
    return Path(value).absolute()


def tools():
    clang = require_tool("clang")
    for name in ("opt", "llc", "ld.lld"):
        require_tool(name)
    target = run(clang, "-dumpmachine", capture=True)
    if not target.startswith("x86_64-") or not ("mingw" in target or "windows-gnu" in target):
        raise SystemExit(f"Expected x64 MinGW-w64 Clang, found {target}. Put WinLibs bin first on PATH.")
    return clang


def dune(action, *targets):
    from setup_windows import active_opam
    managed = active_opam()
    OUT.mkdir(exist_ok=True)
    env = dict(os.environ, GOCAML_PYTHON=sys.executable, GOCAML_CLANG=str(tools()))
    # Some opam switches omit the MinGW command shims. For OCaml builds
    # only, make the switch's own archiver, cross-GCC and cygpath available.
    if managed:
        cygwin = Path(env["OPAMROOT"]) / ".cygwin/root/bin"
        env["PATH"] = str(cygwin) + os.pathsep + env["PATH"]
    command = ["dune", action, "--build-dir", DUNE_DIR]
    command.extend(targets)
    if managed or not shutil.which("dune.exe"):
        command = [managed or require_tool("opam"), "exec", "--", *command]
    run(*command, env=env)


def minigo(*, test=False):
    dune("build", "bin/minigo.exe")
    with TemporaryDirectory(dir=OUT) as temp:
        staged = Path(temp) / "minigo.exe"
        shutil.copyfile(DUNE_DIR / "default/bin/minigo.exe", staged)
        staged.replace(ROOT / staged.name)
    print(f"Built {ROOT / 'minigo.exe'}", flush=True)
    if test:
        run(sys.executable, "-X", "utf8", "integration/minigo_cli.py", ROOT / "minigo.exe")


def core():
    dune("build", "bin/main.exe")
    exe = DUNE_DIR / "default/bin/main.exe"
    # Verify this is a working native compiler outside the opam environment.
    minimal = dict(os.environ, PATH=str(Path(os.environ["SystemRoot"]) / "System32"))
    if "windows/amd64" not in run(exe, "--version", capture=True, env=minimal):
        raise SystemExit("Expected native windows/amd64 OCaml. Check the active opam switch.")
    BIN.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=OUT) as temp:
        staged = Path(temp) / "gocaml.exe"
        shutil.copyfile(exe, staged)
        checksum = digest(staged)
        staged.replace(BIN / staged.name)
        COMPILER_STAMP.write_text(checksum + "\n", encoding="ascii")
    print(f"Built {BIN / 'gocaml.exe'}", flush=True)


def compiler_valid():
    try:
        return COMPILER_STAMP.read_text("ascii").strip() == digest(BIN / "gocaml.exe")
    except (FileNotFoundError, UnicodeDecodeError):
        return False


def sdk_digests():
    return [digest(BIN / "_stdlib" / name) for name in SDK]


def sdk_valid(key=None):
    try:
        values = STAMP.read_text("ascii").splitlines()
        return (len(values) == 1 + len(SDK) and (key is None or values[0] == key)
                and values[1:] == sdk_digests())
    except (FileNotFoundError, UnicodeDecodeError):
        return False


def go_tool():
    if "GO122" in os.environ:
        go = Path(os.environ["GO122"]).resolve() / "go.exe"
    elif (home := Path.home() / "sdk/go1.22.12/bin/go.exe").exists():
        go = home
    else:
        go = require_tool("go")
    # Only the pinned generator and bridge are compiled. Neither user sources
    # nor per-user Go settings and compiler options are part of this build.
    env = {k: v for k, v in os.environ.items() if not k.startswith(("GO", "CGO_"))}
    env.update(GOENV="off", GOFLAGS="", GOWORK="off", GOTOOLCHAIN="local",
               GOOS="windows", GOARCH="amd64", GOAMD64="v1", GOPROXY="off",
               CC="gcc", CXX="g++", CGO_ENABLED="0")
    version = run(go, "version", env=env, capture=True)
    if version != "go version " + GO_VERSION:
        raise SystemExit(f"SDK requires {GO_VERSION}, found {version}. Set GO122 to the Go 1.22.12 bin directory.")
    return go, env


def stdlib(*, test=False):
    go, env = go_tool()
    gcc = require_tool("gcc")
    ar = require_tool("llvm-ar")
    if run(gcc, "-dumpmachine", capture=True) != "x86_64-w64-mingw32":
        raise SystemExit("Expected x86_64-w64-mingw32 gcc for the Windows SDK.")
    sdk = BIN / "_stdlib"
    # Skip regeneration only for this target, toolchain and exact SDK sources.
    key = hashlib.sha256()
    for item in (GO_VERSION, str(go), str(gcc), str(ar), run(gcc, "-dumpfullversion", capture=True),
                 run(ar, "--version", capture=True)):
        key.update(item.encode() + b"\0")
    for source in (ROOT / "stdlib/generate.go", ROOT / "stdlib/bridge.go", Path(__file__)):
        key.update(source.read_bytes())
    if not test and sdk_valid(key.hexdigest()):
        return go
    OUT.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=OUT) as temp:
        work = Path(temp)
        run(go, "run", "stdlib/generate.go", work, env=env)
        shutil.copyfile(ROOT / "stdlib/bridge.go", work / "bridge.go")
        env["CGO_ENABLED"] = "1"
        if test:
            shutil.copyfile(ROOT / "tests_frontend/sdk_test.go", work / "sdk_test.go")
            run(go, "test", "-count=1", "-v", "-ldflags=-linkmode=external -extldflags=-lsynchronization",
                "exports.go", "sdk_test.go", cwd=work, env=env)
        run(go, "build", "-trimpath", "-buildmode=c-archive", "-ldflags=-s -w -buildid= -extar=llvm-ar",
            "-o", SDK[-1], "bridge.go", "exports.go", env=env, cwd=work)
        STAMP.unlink(missing_ok=True)
        sdk.mkdir(parents=True, exist_ok=True)
        for name in SDK:
            (work / name).replace(sdk / name)
        STAMP.write_text("\n".join([key.hexdigest(), *sdk_digests()]), encoding="ascii")
    print(f"Built {sdk}", flush=True)
    return go


def tests(full):
    dune("runtest")
    go = stdlib(test=True)
    env = dict(os.environ, GO122=str(go.parent))
    env.pop("GOCAML_STDLIB", None)

    def test(script, *args):
        run(sys.executable, "-X", "utf8", script, *args, env=env)

    minigo(test=True)
    test("integration/windows.py")
    test("integration/windows_paths.py")
    test("tests/windows.py")
    if not full:
        test("tests/verify.py", "--suite", "core")
        test("tests/stdlib.py", "--quick", "--link-imports", "--json", OUT / "stdlib-quick.json")
    else:
        dune("build", "tests_frontend/scan_compare.exe", "tests_frontend/type_check.exe")
        test("tests_frontend/windows.py")
        test("tests/survey.py", "--negative")
        test("tests_backend/windows.py", "--compiler", BIN / "gocaml.exe", "--go", go, "--bridge")
        test("integration/source_packages.py")
        test("integration/stdlib_features.py")
        test("tests/verify.py", "--suite", "compile")
        test("tests/verify.py", "--suite", "core", "--suite", "official", "--suite", "challenge",
             "--suite", "semantic", "--suite", "named", "--suite", "range", "--suite", "slices",
             "--suite", "structs", "--suite", "methods", "--fuzz", "12", "--slice-fuzz", "6")
        test("tests/stdlib.py", "--link-imports", "--json", OUT / "stdlib-api.json")
        test("tests/stdlib_survey.py", "--api-report", OUT / "stdlib-api.json",
             "--json", OUT / "stdlib-survey.json")
        test("tests/stdlib_examples.py", "--json", OUT / "stdlib-examples.json")
        test("tests/stdlib_report.py")
    if not (compiler_valid() and sdk_valid()):
        raise RuntimeError("Compiler or SDK changed during testing. Rerun on a stable build.")


def retry_readonly(function, path, error):
    # Dune protects generated files with FILE_ATTRIBUTE_READONLY. Retry
    # only those unlinks and leave in-use or access-denied files alone.
    file = Path(path)
    if (function is not os.unlink or not isinstance(error[1], PermissionError)
            or not file.resolve().is_relative_to(OUT)
            or not file.lstat().st_file_attributes & stat.FILE_ATTRIBUTE_READONLY):
        raise error[1]
    file.chmod(stat.S_IWRITE)
    function(path)


def main():
    parser = argparse.ArgumentParser(description=__doc__, prog="build.cmd")
    actions = ("setup", "setup-system", "build", "core", "minigo", "stdlib", "install", "install-system", "uninstall",
               "uninstall-system", "test-minigo", "test", "test-full", "clean")
    parser.add_argument("action", choices=actions, nargs="?", default="build")
    parser.add_argument("--prefix", type=Path, help="custom installation root, leaves PATH unchanged")
    parser.add_argument("--no-build", action="store_true", help="install existing _windows/bin outputs")
    args = parser.parse_args()
    if os.name != "nt" or sys.maxsize <= 2**32 or platform.machine().lower() not in ("amd64", "x86_64"):
        parser.error("use native x64 Windows Python")
    action = args.action
    if args.no_build and not action.startswith("install"):
        parser.error("--no-build is only valid for installation")
    if args.prefix and "install" not in action:
        parser.error("--prefix is only valid with install and uninstall")
    if OUT.resolve() != OUT:
        raise RuntimeError(f"Refusing to follow redirected Windows output directory: {OUT}")
    if action == "clean":
        (ROOT / "minigo.exe").unlink(missing_ok=True)
        if OUT.exists():
            shutil.rmtree(OUT, onerror=retry_readonly)
        return
    if action in ("setup", "setup-system"):
        from setup_windows import setup, setup_system
        if action == "setup-system":
            setup_system()
        else:
            setup()
        return
    if args.no_build and not compiler_valid():
        raise RuntimeError("Missing or modified Windows compiler. Run build.cmd to rebuild it.")
    if args.no_build and not sdk_valid():
        raise RuntimeError("Missing or modified Windows SDK. Run build.cmd to rebuild it.")
    if not args.no_build and not action.startswith("uninstall"):
        from setup_windows import activate
        activate()
        if action in ("minigo", "test-minigo"):
            minigo(test=action == "test-minigo")
            return
        if action != "stdlib":
            core()
        if action.startswith("test"):
            tests(action == "test-full")
        elif action != "core":
            stdlib()
    if "install" in action:
        from install_windows import manage
        manage(BIN, SDK, args.prefix, action.endswith("-system"), action.startswith("uninstall"))


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        stream.reconfigure(encoding="utf-8", errors="backslashreplace")
    try:
        main()
    except (OSError, subprocess.CalledProcessError, RuntimeError, ValueError) as error:
        sys.exit(f"gocaml: {error}")
