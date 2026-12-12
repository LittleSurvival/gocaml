"""Exercise make install/uninstall using only a disposable build tree and prefixes."""
from hashlib import sha256
import os
from pathlib import Path
import shutil
import stat
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
LINK = "../lib/gocaml/gocaml"
SDK = ("catalog.tsv", "catalog-cgo.tsv", "libgocamlstd.a")
PAYLOAD = ("gocaml", *(f"_stdlib/{name}" for name in SDK))
SOURCE = """package main

import "fmt"
import "strings"
import "unicode/utf8"

func main() {
    text := strings.ToUpper(strings.TrimSpace("  go 語言🦊  "))
    fmt.Println(text, utf8.RuneCountInString(text))
}
"""


def require(ok, message):
    if not ok:
        raise AssertionError(message)


def run(command, cwd, env, fail=False):
    result = subprocess.run(command, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                            capture_output=True, timeout=60)
    ok = result.returncode > 0 if fail else result.returncode == 0
    require(ok, (command, result.returncode, result.stdout, result.stderr))
    return result


def digest(path):
    return sha256(path.read_bytes()).digest()


def installed(prefix, hashes):
    link = prefix / "bin/gocaml"
    private = prefix / "lib/gocaml"
    require(link.is_symlink() and os.readlink(link) == LINK, f"wrong command link: {link}")
    require(link.resolve(strict=True) == private / "gocaml", "link escaped installation")
    for name, expected in hashes.items():
        path = private / name
        require(path.is_file() and not path.is_symlink(), f"missing installed file: {path}")
        require(digest(path) == expected, f"changed payload: {path}")
        mode = 0o755 if name == "gocaml" else 0o644
        require(stat.S_IMODE(path.stat().st_mode) == mode, f"wrong permissions: {path}")
    require(not list(private.glob(".install.*")), "staging files left in installation")


def removed(prefix):
    for path in [prefix / "bin/gocaml", *(prefix / "lib/gocaml" / name for name in PAYLOAD)]:
        require(not os.path.lexists(path), f"uninstall left {path}")


def outside_project(work, prefix):
    tools = work / "tools"
    tools.mkdir(exist_ok=True)
    for name in ("opt", "llc", "clang", "ld"):
        if not (tools / name).exists():
            location = shutil.which(name)
            require(location, f"missing native tool: {name}")
            (tools / name).symlink_to(location)
    client = work / "外部 專案"
    client.mkdir(exist_ok=True)
    env = dict(PATH=os.pathsep.join((str(prefix / "bin"), str(tools))),
               HOME=str(client), TMPDIR=str(client), LC_ALL="C.UTF-8")
    require(shutil.which("go", path=env["PATH"]) is None, "found Go on isolated PATH")
    require(shutil.which("gocaml", path=env["PATH"]) == str(prefix / "bin/gocaml"),
            "installed command is not discoverable")
    program = client / "範例 檔案.go"
    program.write_text(SOURCE, encoding="utf8")
    run(["gocaml", "--check", program], client, env)
    for level in ("-O0", "-O2"):
        output = client / f"輸出{level}"
        output.unlink(missing_ok=True)
        run(["gocaml", level, "-o", output, program], client, env)
        result = run([output], client, env)
        require((result.stdout, result.stderr) == ("GO 語言🦊 6\n".encode(), b""),
                (level, result.stdout, result.stderr))


def check(work):
    build = work / "build"
    (build / "_stdlib").mkdir(parents=True)
    for name in ("Makefile", *PAYLOAD):
        shutil.copy2(ROOT / name, build / name)
    shutil.copytree(ROOT / "scripts", build / "scripts")
    hashes = {name: digest(build / name) for name in PAYLOAD}
    home = work / "測試 home"
    home.mkdir()
    # Do not inherit PREFIX, DESTDIR, MAKEFLAGS, GOCAML_STDLIB or the real HOME.
    env = dict(HOME=str(home), TMPDIR=str(work), PATH=os.defpath, LC_ALL="C.UTF-8")

    def make(action, stage=None, *, system=False, fail=False):
        require(action in ("install", "uninstall"), action)
        require(not system or stage, "system targets require a staging root")
        command = ["make", "-o", "all", action + ("-system" if system else "")]
        if stage:
            require(stage.resolve().is_relative_to(work), "unsafe staging directory")
            command.append(f"DESTDIR={stage}")
            if not system:
                command.append("PREFIX=/usr/local")
        return run(command, build, env, fail)

    local = home / ".local"
    make("install")
    installed(local, hashes)
    make("install")
    installed(local, hashes)

    # Omit a file from the update after changing an earlier payload. A failed
    # update must preserve the entire previous installation, including the SDK.
    missing = build / "_stdlib/catalog-cgo.tsv"
    saved = work / "saved-catalog"
    missing.rename(saved)
    catalog = build / "_stdlib/catalog.tsv"
    original = catalog.read_bytes()
    catalog.write_bytes(b"incomplete update\n")
    make("install", fail=True)
    installed(local, hashes)
    outside_project(work, local)
    catalog.write_bytes(original)
    saved.rename(missing)
    make("uninstall")
    removed(local)
    make("uninstall")

    # Try both first installation and recovery in a staged /usr/local.
    stage = work / "stage"
    missing.rename(saved)
    make("install", stage, fail=True)
    removed(stage / "usr/local")
    saved.rename(missing)
    make("install", stage)
    installed(stage / "usr/local", hashes)
    relocated = work / "移動後 stage"
    stage.rename(relocated)
    prefix = relocated / "usr/local"
    installed(prefix, hashes)
    outside_project(work, prefix)

    notes = [prefix / path for path in ("bin/other", "lib/gocaml/local.txt",
                                        "lib/gocaml/_stdlib/other.tsv")]
    for note in notes:
        note.write_bytes(b"unrelated\n")
    make("install", relocated, system=True)
    installed(prefix, hashes)
    make("uninstall", relocated, system=True)
    removed(prefix)
    # Unowned files make both SDK directories non-empty. They should not
    # prevent a new installation after the managed files have been removed.
    make("install", relocated)
    installed(prefix, hashes)
    make("uninstall", relocated)
    removed(prefix)
    for note in notes:
        require(note.read_bytes() == b"unrelated\n", f"changed unowned file: {note}")

    # A foreign command must survive both actions, including an unrelated link.
    bin_dir = local / "bin"
    bin_dir.mkdir(parents=True, exist_ok=True)
    cmd = bin_dir / "gocaml"
    cmd.write_bytes(b"another compiler\n")
    cmd.chmod(0o755)
    for action in ("install", "uninstall"):
        make(action, fail=True)
        require(not cmd.is_symlink() and cmd.read_bytes() == b"another compiler\n",
                "changed a pre-existing command")
    foreign = bin_dir / "other"
    cmd.rename(foreign)
    cmd.symlink_to("other")
    for action in ("install", "uninstall"):
        make(action, fail=True)
        require(cmd.is_symlink() and os.readlink(cmd) == "other" and
                foreign.read_bytes() == b"another compiler\n", "changed an unrelated link")
    cmd.unlink()
    private = local / "lib/gocaml"
    private.mkdir(parents=True, exist_ok=True)
    orphan = private / "gocaml"
    orphan.write_bytes(b"unmanaged installation\n")
    make("install", fail=True)
    make("uninstall")
    require(orphan.read_bytes() == b"unmanaged installation\n", "changed an orphaned binary")
    orphan.unlink()
    redirect = work / "unrelated"
    redirect.mkdir()
    (private / "_stdlib").symlink_to(redirect, target_is_directory=True)
    make("install", fail=True)
    require(not list(redirect.iterdir()), "installer followed a private SDK symlink")
    print("Isolated install, relocation, UTF-8 SDK without Go, recovery and uninstall passed")


if __name__ == "__main__":
    with TemporaryDirectory(prefix="gocaml-install-", dir="/tmp") as directory:
        check(Path(directory))
