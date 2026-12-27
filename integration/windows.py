"""Run the native Windows CLI and installer from a disposable prefix."""
import os
from pathlib import Path
import shutil
import stat
import struct
import subprocess
import sys
from tempfile import TemporaryDirectory
from unittest.mock import patch

from standalone import check_assembly

ROOT = Path(__file__).resolve().parents[1]
BUILD = ROOT / "_windows" / "bin"
DRIVER = ROOT / "scripts" / "windows.py"
SOURCE = '''package main

import "example/twice"

func main() { println("中文 🦊", twice.F(21)) }
'''
DEPENDENCY = "package twice\nfunc F(x int) int { return x * 2 }\n"
RECURSIVE = '''package main

func recurse(n int) int {
    var a [4096]int
    a[n] = n
    if n == 0 { return 0 }
    return recurse(n-1) + a[n]
}

func main() { println(recurse(70)) }
'''
SDK = '''package main

import "fmt"
import "strings"
import "runtime"

func main() { fmt.Println(runtime.GOOS, runtime.GOARCH, strings.ToUpper("編譯 Go")) }
'''


def require(ok, *info):
    if not ok:
        raise AssertionError(info)


def run(args, cwd, env=None, *, fail=False):
    result = subprocess.run(args, env=env, cwd=cwd, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=120)
    require(result.returncode == 0 if not fail else 0 < result.returncode < 256,
            args, result.returncode, result.stdout, result.stderr)
    return result


def check_pe(path):
    with path.open("rb") as f:
        require(f.read(2) == b"MZ", path)
        f.seek(60)
        f.seek(struct.unpack("<I", f.read(4))[0])
        require(f.read(6) == b"PE\x00\x00\x64\x86", "expected x64 PE", path)
        f.seek(18, 1)
        require(f.read(2) == b"\x0b\x02", "expected PE32+", path)


def cli(work, compiler):
    check_pe(compiler)
    tool = Path(shutil.which("opt.exe")).parent
    path = os.pathsep.join(map(str, (compiler.parent, tool, Path(os.environ["SystemRoot"]) / "System32")))
    env = dict(os.environ, PATH=path, TMP=str(work), TEMP=str(work))
    for key in ("GOCAML_STDLIB", "GOROOT", "GOPATH", "OCAMLLIB", "OPAMROOT"):
        env.pop(key, None)
    require(not shutil.which("go", path=path), "Go leaked onto test PATH")
    check_assembly(compiler, work, env)
    require(not shutil.which("ocamlopt", path=path), "OCaml leaked onto test PATH")
    require(Path(shutil.which("gocaml.exe", path=path)).samefile(compiler), compiler)
    source = work / "測試 主檔.go"
    dep = work / "相依 套件.go"
    source.write_text(SOURCE, encoding="utf-8")
    dep.write_text(DEPENDENCY, encoding="utf-8")
    package = ["--package", f"example/twice={dep}"]
    output = work / "輸出 程式.exe"
    default = work / "a.exe"
    expected = "中文 🦊 42\n".encode()

    def compile_go(*args, fail=False):
        return run([compiler, *args], work, env, fail=fail)

    def execute(exe):
        check_pe(exe)
        result = run([exe], work, env)
        require((result.stdout, result.stderr) == (b"", expected), result)

    require(b"windows/amd64" in compile_go("--version").stdout, "wrong host target")
    # No build-time DLLs should be necessary for --check or --version.
    minimal = dict(env, PATH=str(Path(os.environ["SystemRoot"]) / "System32"))
    run([compiler, *package, "--check", source], work, minimal)
    resolved = run([os.environ["COMSPEC"], "/d", "/c", "gocaml --version"], work, env)
    require(b"windows/amd64" in resolved.stdout, resolved)
    compile_go(*package, "--check", source)
    require(not default.exists(), "check created output")
    compile_go(*package, source)
    execute(default)
    for level in ("-O0", "-O2"):
        args = [*package, level, source]
        ll = compile_go(*args, "--emit-llvm", "-o", "-").stdout
        require(b'target triple = "x86_64-w64-windows-gnu"' in ll and b"\r\r" not in ll, ll[:120])
        require(ll == compile_go(*args, "--emit-llvm", "-o", "-").stdout, "unstable IR")
        for mode, suffix in [("-c", ".obj"), ("-S", ".s"), (None, ".exe")]:
            artifact = work / ("輸出" + suffix)
            cmd = [*args, *([mode] if mode else []), "-o"]
            compile_go(*cmd, artifact)
            repeated = work / ("second" + suffix)
            compile_go(*cmd, repeated)
            require(artifact.read_bytes() == repeated.read_bytes(), "not reproducible", level, mode)
            if mode == "-c":
                require(artifact.read_bytes()[:2] == b"\x64\x86", "not x64 COFF")
            if mode:
                run(["clang", "-fuse-ld=lld", artifact, ROOT / "runtime/runtime.c", "-o", output], work, env)
                execute(output)
            else:
                execute(artifact)

    before = output.read_bytes()
    for protected in (source, dep, str(source).upper()):
        error = compile_go(*package, source, "-o", protected, fail=True)
        require(b"overwrite an input" in error.stderr, error)
    repeated = compile_go(*package, source, str(source).upper(), "--check", fail=True)
    require(b"duplicate input" in repeated.stderr, repeated)
    require(source.read_text(encoding="utf8") == SOURCE and dep.read_text(encoding="utf8") == DEPENDENCY,
            "an input was overwritten")
    source.write_text("package main\nfunc main() { println(notDefined) }\n", encoding="utf-8")
    failure = compile_go("-o", output, source, fail=True)
    require((str(source) + ":2:").encode() in failure.stderr and b": error: " in failure.stderr,
            failure.stderr)
    require(output.read_bytes() == before and not list(work.glob("*.part*")), "partial publication")

    # An ordinary output path below MAX_PATH may cross it while staging.
    deep = work / ("x" * (236 - len(str(work))))
    deep.mkdir()
    nested = deep / "deep.exe"
    source.write_text(RECURSIVE, encoding="utf-8")
    for level in ("-O0", "-O2"):
        compile_go(level, "-o", nested, source)
        result = run([nested], work, env)
        require((result.stdout, result.stderr) == (b"", b"2485\n"), result)
    require(list(deep.iterdir()) == [nested], "temporary linker output remains")

    source.write_text(SDK, encoding="utf-8")
    compile_go("-O2", "-o", output, source)
    check_pe(output)
    result = run([output], work, env)
    require((result.stdout, result.stderr) == ("windows amd64 編譯 GO\n".encode(), b""), result)
    previous = output.read_bytes()
    compile_go("-O2", "-o", default, source)
    require(default.read_bytes() == previous, "PE export table depends on output name")
    wrong = work / "other-sdk"
    wrong.mkdir()
    catalog = (compiler.parent / "_stdlib/catalog.tsv").read_bytes()
    (wrong / "catalog.tsv").write_bytes(catalog.replace(b"windows".hex().encode(), b"linux".hex().encode()))
    env["GOCAML_STDLIB"] = str(wrong)
    mismatch = compile_go("-o", output, source, fail=True)
    require(b"SDK target" in mismatch.stderr, mismatch)
    require(output.read_bytes() == previous, "wrong SDK overwrote a working program")
    (wrong / "catalog.tsv").write_bytes(b"A\tname\tbad\t4\n")
    malformed = compile_go("--check", source, fail=True)
    require(b"catalog.tsv:1" in malformed.stderr and b"malformed" in malformed.stderr, malformed)


def install_test(work):
    prefix = work / "安裝 位置"
    exe = prefix / "bin/gocaml.exe"

    def driver(action, *, fail=False):
        cmd = [sys.executable, "-X", "utf8", DRIVER, action, "--prefix", prefix]
        if action == "install":
            cmd.append("--no-build")
        return run(cmd, work, fail=fail)

    exe.parent.mkdir(parents=True)
    exe.write_bytes(b"not owned\n")
    for action in ("install", "uninstall"):
        driver(action, fail=True)
        require(exe.read_bytes() == b"not owned\n", "installation clobbered unrelated files")
    exe.unlink()
    driver("install")
    driver("install")
    require(exe.read_bytes() == (BUILD / "gocaml.exe").read_bytes(), "wrong compiler installed")
    # Keep an image mapping open deterministically without racing --version.
    suspended = subprocess.Popen([exe, "--version"], creationflags=0x00000004)
    try:
        for action in ("install", "uninstall"):
            driver(action, fail=True)
            require(exe.exists() and not list(prefix.glob(".install-*")), "in-use compiler was moved")
    finally:
        suspended.kill()
        suspended.wait(timeout=15)
    old = (exe.parent / "_stdlib/catalog.tsv")
    data = old.read_bytes()
    old.write_bytes(b"local changes")
    for action in ("install", "uninstall"):
        driver(action, fail=True)
        require(old.read_bytes() == b"local changes", "overwrote local changes")
    old.write_bytes(data)
    moved = work / "搬移 後"
    prefix.rename(moved)
    prefix = moved
    exe = prefix / "bin/gocaml.exe"
    cli(work, exe)
    unrelated = prefix / "bin/_stdlib/other"
    unrelated.write_bytes(b"keep")
    driver("uninstall")
    driver("uninstall")
    require(unrelated.read_bytes() == b"keep" and not exe.exists(), "unsafe uninstall")
    require(not (unrelated.parent / "libgocamlstd.a").exists(), "SDK remains")


def shared_test(work):
    """Files moved from staging must remain accessible to ordinary users."""
    import hashlib
    import setup_windows as setup
    from zipfile import ZipFile

    shared = work / "shared"
    shared.mkdir()
    acl = Path(os.environ["SystemRoot"]) / "System32/icacls.exe"
    run([acl, shared, "/grant", "*S-1-5-32-545:(OI)(CI)(RX)"], work)

    def verify_readable(path):
        run([acl, path, "/save", work / "acl"], work)
        descriptor = (work / "acl").read_text("utf-16-le").splitlines()[1]
        require(";;;BU)" in descriptor, "lost BUILTIN\\Users permission", path, descriptor)

    archive = work / "tools.zip"
    with ZipFile(archive, "w") as z:
        for tool in ("opt", "llc", "llvm-link", "clang", "ld.lld", "gcc", "g++", "llvm-ar"):
            z.writestr(f"mingw64/bin/{tool}.exe", b"tool fixture")
    tools = shared / "toolchains/winlibs/mingw64/bin"

    def download(cmd, *, check):
        require(check and cmd[-1] == setup.WINLIBS_URL, "incorrect download command")
        shutil.copyfile(archive, cmd[cmd.index("--output") + 1])

    with (patch.object(setup, "SHARED_WINLIBS", tools),
          patch.object(setup, "WINLIBS_HASH", hashlib.sha256(archive.read_bytes()).hexdigest()),
          patch.object(setup.subprocess, "run", side_effect=download) as curl):
        setup.setup_system()
        setup.setup_system()
        require(curl.call_count == 1, "did not reuse shared tools")
    verify_readable(tools / "opt.exe")
    (tools / "opt.exe").unlink()
    with patch.object(setup, "SHARED_WINLIBS", tools), patch.object(
            setup, "WINLIBS_HASH", hashlib.sha256(archive.read_bytes()).hexdigest()):
        try:
            setup.setup_system()
        except RuntimeError:
            pass
        else:
            raise AssertionError("corrupt toolchain accepted")
    return shared, verify_readable


def opam_test(work):
    import setup_windows as setup

    # opam redirects roots that contain spaces to its own file store.
    root, store = work / "private opam", work / "opam-store"
    root.mkdir()
    (root / "redirected-opamroot").write_text(str(store), encoding="utf8")
    dune = store / setup.SWITCH / "bin/dune.exe"
    dune.parent.mkdir(parents=True)
    dune.touch()
    with patch.object(setup, "OPAMROOT", root), patch.dict(os.environ):
        setup.activate()
        require(os.environ["OPAMROOT"] == str(store), "redirected opam switch was lost")

    # Hosted Windows runners also put Git Bash on PATH. Verify that opam
    # sees its own /usr/bin during switch creation and package installation.
    cygwin = store / ".cygwin/root/bin"
    cygwin.mkdir(parents=True)
    (cygwin / "sh.exe").touch()
    git = work / "Git/bin"
    git.mkdir(parents=True)
    for name in ("git.exe", "bash.exe", "sh.exe"):
        (git / name).touch()
    with (patch.object(setup, "OPAMROOT", root), patch.object(setup, "CACHE", work),
          patch.object(setup, "fetch"), patch.object(setup.subprocess, "run") as run_opam,
          patch.dict(os.environ, PATH=str(git))):
        setup.setup()
        calls = run_opam.call_args_list
        require([call.args[0][1] for call in calls] == ["init", "switch", "install"],
                "unexpected opam commands")
        require("--no-git-location" in calls[0].args[0], "registered Git Bash with opam")
        for call in calls[1:]:
            path = call.kwargs["env"]["PATH"]
            require(Path(shutil.which("sh.exe", path=path)) == cygwin / "sh.exe",
                    "Git Bash took precedence over opam Cygwin")
        require(os.environ["PATH"] == str(git), "setup changed the caller's PATH")


def path_test(work):
    # Use the real installation code in both scopes but never open a real
    # registry key or broadcast environment updates from a test.
    sys.path.insert(0, str(ROOT / "scripts"))
    import install_windows as installer
    import windows as driver
    import winreg

    # Dune marks generated files read-only. Exercise the real clean command
    # on a disposable project so the compiler under test stays intact.
    project = work / "clean 專案"
    scripts = project / "scripts"
    scripts.mkdir(parents=True)
    for name in ("windows.py", "install_windows.py"):
        shutil.copyfile(ROOT / "scripts" / name, scripts / name)
    readonly = project / "_windows/dune/.actions/default/file"
    readonly.parent.mkdir(parents=True)
    readonly.write_bytes(b"generated")
    readonly.chmod(stat.S_IREAD)
    for _ in range(2):
        run([sys.executable, "-X", "utf8", scripts / "windows.py", "clean"], work)
        require(not (project / "_windows").exists() and scripts.exists(), "unsafe clean")

    shared, verify_readable = shared_test(work)
    opam_test(work)
    original = r"%SystemRoot%\System32;D:\Other Dir;%SystemRoot%"
    for system in (False, True):
        home = shared / "Program Files" if system else work / "Local"
        directory = (home if system else home / "Programs") / "gocaml/bin"
        prior = original if system else original + ';"' + str(directory).upper() + '"'
        current = prior

        def write(key, name, reserved, kind, data):
            nonlocal current
            require(name == "Path" and kind == winreg.REG_EXPAND_SZ, name, kind)
            current = data

        with (patch.dict(os.environ, {"ProgramFiles": str(home), "LOCALAPPDATA": str(home)}),
              patch.object(installer, "winreg") as registry,
              patch.object(installer, "ctypes")):
            for name in ("HKEY_CURRENT_USER", "HKEY_LOCAL_MACHINE", "REG_SZ",
                         "REG_EXPAND_SZ", "KEY_QUERY_VALUE", "KEY_SET_VALUE"):
                setattr(registry, name, getattr(winreg, name))
            registry.QueryValueEx.side_effect = lambda *_: (current, winreg.REG_EXPAND_SZ)
            registry.SetValueEx.side_effect = write
            for remove in (False, False, True, True):
                installer.manage(BUILD, driver.SDK, None, system, remove)
                if system and not remove:
                    verify_readable(directory / "gocaml.exe")
                    verify_readable(directory / "_stdlib/catalog.tsv")
                expected = prior if remove or not system else original + ";" + str(directory)
                require(current == expected, "incorrect PATH", current, expected)
            require(registry.SetValueEx.call_count == (2 if system else 0), "changed a pre-existing PATH")
            hive = winreg.HKEY_LOCAL_MACHINE if system else winreg.HKEY_CURRENT_USER
            require(all(c.args[0] == hive for c in registry.OpenKey.call_args_list), "wrong PATH scope")
    require(driver.sdk_valid(), "valid SDK rejected")
    require(driver.compiler_valid(), "valid compiler rejected")
    with (patch.object(driver, "COMPILER_STAMP", work / "compiler.sha256"),
          patch.object(driver, "BIN", work / "damaged")):
        shutil.copyfile(BUILD.parent / "compiler.sha256", driver.COMPILER_STAMP)
        driver.BIN.mkdir()
        (driver.BIN / "gocaml.exe").write_bytes(b"")
        require(not driver.compiler_valid(), "installation accepted a damaged compiler")
    with (patch.object(driver, "STAMP", work / "sdk.sha256"),
          patch.object(driver, "BIN", work / "damaged")):
        shutil.copyfile(BUILD.parent / "sdk.sha256", driver.STAMP)
        shutil.copytree(BUILD / "_stdlib", driver.BIN / "_stdlib")
        (driver.BIN / "_stdlib/libgocamlstd.a").write_bytes(b"")
        require(not driver.sdk_valid(), "cache accepted a damaged SDK")


if __name__ == "__main__":
    if sys.platform != "win32":
        raise SystemExit("Requires native Windows Python")
    with TemporaryDirectory(prefix="gocaml 中文 🦊 ") as tmp:
        install_test(Path(tmp))
        path_test(Path(tmp))
    print("Windows PE/COFF, CLI modes, relocation, no-Go PATH and install/uninstall passed")
