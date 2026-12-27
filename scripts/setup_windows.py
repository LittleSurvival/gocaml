"""Optional, per-user build dependencies for native 64-bit Windows."""
import os
from pathlib import Path
import shutil
import subprocess
from zipfile import ZipFile
from install_windows import digest, staging

CACHE = Path(os.environ.get("GOCAML_TOOLCHAINS", Path(os.environ["LOCALAPPDATA"]) / "gocaml/toolchains"))
WINLIBS = CACHE / "winlibs/mingw64/bin"
SHARED_WINLIBS = Path(os.environ["ProgramFiles"]) / "gocaml/toolchains/winlibs/mingw64/bin"
OPAM = CACHE / "opam.exe"
OPAMROOT = CACHE / "opam"
SWITCH = "native"
GO = CACHE / "go/bin"
WINLIBS_URL = ("https://github.com/brechtsanders/winlibs_mingw/releases/download/"
               "14.2.0posix-12.0.0-ucrt-r3/"
               "winlibs-x86_64-posix-seh-gcc-14.2.0-llvm-19.1.7-mingw-w64ucrt-12.0.0-r3.zip")
WINLIBS_HASH = "982be78644b2fe40187e11b209333d58d3cf17be87d87be62a7bc24f18040594"
GO_URL = "https://go.dev/dl/go1.22.12.windows-amd64.zip"
GO_HASH = "2ceda04074eac51f4b0b85a9fcca38bcd49daee24bed9ea1f29958a8e22673a6"
OPAM_URL = "https://github.com/ocaml/opam/releases/download/2.6.1/opam-2.6.1-x86_64-windows.exe"
OPAM_HASH = "2548f0592abfa728432c85ef6d08bf97c295c1859ddca61876e33884336c130c"


def check_archive(target, go):
    tools = [target / "bin/go.exe"] if go else [
        target / "mingw64/bin" / (name + ".exe")
        for name in ("opt", "llc", "llvm-link", "clang", "ld.lld", "gcc", "g++", "llvm-ar")]
    for tool in tools:
        if not tool.is_file() or not tool.stat().st_size:
            raise RuntimeError(f"Incomplete toolchain. Move {target} aside and rerun setup. Missing {tool}.")


def fetch(url, expected, target, archive=False):
    go = target == GO.parent
    if target.exists():
        if archive and (target / ".sha256").is_file() and (target / ".sha256").read_text("ascii") == expected:
            check_archive(target, go)
            return
        if not archive and target.is_file() and digest(target) == expected:
            return
        raise RuntimeError(f"Unexpected file or toolchain at {target}. Move it aside before setup.")
    print(f"Fetching {url.rsplit('/', 1)[-1]}...", flush=True)
    with staging(target.parent) as temp:
        path = temp / "download"
        subprocess.run([Path(os.environ["SystemRoot"]) / "System32/curl.exe",
                        "-fsSL", "--retry", "3", "--proto", "=https", "--output", path, url], check=True)
        if digest(path) != expected:
            raise RuntimeError(f"Checksum failed for {url}")
        if archive:
            unpacked = temp / "unpacked"
            with ZipFile(path) as src:
                src.extractall(unpacked)
            path = unpacked / "go" if go else unpacked
            check_archive(path, go)
            (path / ".sha256").write_text(expected, encoding="ascii")
        path.rename(target)


def setup_system():
    """Provide the same code generator for other users of a system install."""
    target = SHARED_WINLIBS.parent.parent
    target.parent.mkdir(parents=True, exist_ok=True)
    fetch(WINLIBS_URL, WINLIBS_HASH, target, archive=True)
    print(f"Shared Windows code generation tools ready in {target}")


def opam_store():
    # On Windows opam 2.6 automatically redirects paths with spaces.
    redirect = OPAMROOT / "redirected-opamroot"
    if not redirect.exists():
        return OPAMROOT
    store = Path(redirect.read_text("utf-8").strip())
    if not store.is_absolute():
        raise RuntimeError(f"Invalid opam root in {redirect}")
    return store


def setup():
    git = shutil.which("git.exe")
    if not git:
        raise RuntimeError("Install Git for Windows before running build.cmd setup.")
    if not CACHE.is_absolute():
        raise RuntimeError("GOCAML_TOOLCHAINS must be an absolute path.")
    CACHE.mkdir(parents=True, exist_ok=True)
    fetch(OPAM_URL, OPAM_HASH, OPAM)
    fetch(GO_URL, GO_HASH, GO.parent, archive=True)
    if not (SHARED_WINLIBS / "opt.exe").is_file() or (WINLIBS / "opt.exe").is_file():
        fetch(WINLIBS_URL, WINLIBS_HASH, WINLIBS.parent.parent, archive=True)
    else:
        check_archive(SHARED_WINLIBS.parent.parent, go=False)
    jobs = str(min(8, os.cpu_count() or 2))
    env = {k: v for k, v in os.environ.items() if not k.startswith(("OCAML", "OPAM"))}
    env.update(OPAMROOT=str(OPAMROOT), OPAMJOBS=jobs, OPAMYES="1", OPAMNOENVNOTICE="true")

    def opam(*args):
        subprocess.run([OPAM, *args], env=env, cwd=CACHE, check=True)

    if not (opam_store() / "config").exists():
        # opam requires --git-location to exclude Bash. Git is already
        # available on PATH when the runner exposes Git/bin directly.
        git_dir = Path(git).parent
        git_option = ("--no-git-location" if (git_dir / "bash.exe").is_file()
                      else "--git-location=" + str(git_dir))
        opam("init", "-yn", "--bare", "--cygwin-internal-install",
             git_option, "default", "https://opam.ocaml.org")
    # Git Bash also provides sh.exe. Its /usr/bin does not contain the
    # MinGW compiler installed by opam's private Cygwin during switch setup.
    cygwin = opam_store() / ".cygwin/root/bin"
    env["PATH"] = str(cygwin) + os.pathsep + env["PATH"]
    if not (opam_store() / SWITCH / ".opam-switch/switch-config").exists():
        opam("switch", "create", SWITCH, "ocaml-base-compiler.5.3.0", "-y")
    opam("install", "--switch=" + SWITCH, "-y", "ocaml-base-compiler.5.3.0",
         "dune.3.25.0", "zarith.1.14", "uucp.18.0.0")
    print(f"Windows build tools ready in {CACHE}")


def activate():
    """A private setup affects only build.cmd and its children."""
    for tools in (WINLIBS, SHARED_WINLIBS):
        if (tools / "opt.exe").is_file():
            check_archive(tools.parent.parent, go=False)
            os.environ["PATH"] = str(tools) + os.pathsep + os.environ["PATH"]
            break
    if (GO / "go.exe").is_file():
        os.environ.setdefault("GO122", str(GO))
    if active_opam():
        os.environ.update(OPAMROOT=str(opam_store()), OPAMSWITCH=SWITCH)


def active_opam():
    return OPAM if (opam_store() / SWITCH / "bin/dune.exe").is_file() else None
