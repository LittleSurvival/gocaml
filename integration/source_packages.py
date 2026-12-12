"""Check direct package compilation without the Go toolchain or standard SDK."""
import argparse
from hashlib import sha256
from itertools import zip_longest
import json
import os
from pathlib import Path
import random
import re
import shutil
import sys
from tempfile import TemporaryDirectory

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
sys.path.insert(0, str(ROOT / "tests"))
from runner import DEFAULT_COMPILER, EXE_SUFFIX, run


OFFICIAL = {
    "utf16": "682e2c2fb4fe3ac9153db964bfe18c72942ff57d0adab7efcd62348c2d2d9902",
    "utf8": "8070cdd409b30d1c15094f079ab0f0496f3d731d12d3b4b04ad26c422adf4113",
}
CASES = (*OFFICIAL, "packages", "private", "cycle")
INVALID = {"private": rb"hidden|unexported|not exported", "cycle": rb"cycl(?:e|ic)"}
LOCATION = re.compile(rb"\.go:[1-9]\d*:[1-9]\d*:")


def require(condition, message):
    if not condition:
        raise AssertionError(message)


def oracle(args, cwd):
    return run(["go", *args], cwd, compiling=True, extra_env={"GO111MODULE": "on"})


def official_source(name):
    info = oracle(["list", "-json", f"unicode/{name}"], ROOT)
    require(info.rc == 0, info.summary())
    package = json.loads(info.out)
    require(package["Goroot"] and package["Standard"] and package["GoFiles"] == [f"{name}.go"],
            f"unexpected unicode/{name} package selection")
    path = Path(package["Dir"]) / f"{name}.go"
    source = path.read_bytes()
    require(sha256(source).hexdigest() == OFFICIAL[name],
            f"expected original Go 1.22.12 source: {path}")
    exported = set(re.findall(rb"(?m)^func ([A-Z]\w*)\(", source))
    fixture = (HERE / "source" / name / "main.go").read_bytes()
    tested = set(re.findall(rb"\bu\.([A-Z]\w*)\(", fixture))
    require(tested == exported, f"{name} API coverage mismatch: {tested ^ exported}")
    print(f"{path} ({len(exported)} public functions)", flush=True)
    return path


def vectors(name, seed):
    # Generate the same literals for the two compilers. Bias unit sequences
    # toward adjacent surrogate pairs and cross Decode's initial 64-rune buffer.
    rng = random.Random(seed)
    lines = ["package main", "func randomVectors() {"]
    for n in (1, 2, 63, 64, 65, 128):
        runes = [rng.choice((rng.randrange(0x110000), rng.randrange(0xd800, 0xe000),
                             rng.randrange(0x10000), rng.randrange(-2**31, 2**31)))
                 for _ in range(n)]
        values = ",".join(map(str, runes))
        if name == "utf16":
            units = [rng.choice((rng.randrange(0x10000), rng.randrange(0xd800, 0xe000)))
                     for _ in range(n)]
            lines.append("inspectRunes([]rune{" + values + "})")
            lines.append("inspectUnits([]uint16{" + ",".join(map(str, units)) + "})")
        else:
            lines.append("for _, r := range []rune{" + values + "} { inspectRune(r) }")
            valid = "".join(rng.choice("abcß漢🦊") for _ in range(n)).encode("utf8")
            for data in (valid, rng.randbytes(n)):
                lines.append("inspectBytes([]byte{" + ",".join(map(str, data)) + "})")
    return "\n".join([*lines, "}", ""])


def fixtures(name, work, seed):
    shutil.copytree(HERE / "source" / name, work)
    (work / "go.mod").write_text("module example.org\n\ngo 1.22\n", encoding="utf8")
    if name in OFFICIAL:
        (work / "vectors.go").write_text(vectors(name, seed), encoding="utf8")
        return [(f"unicode/{name}", official_source(name))]
    if name == "private":
        shutil.copytree(HERE / "source/packages/shared", work / "shared")
    # Neither command-line order nor main's import order should decide which
    # of two ready packages initializes first. Supply b before a deliberately.
    return [(f"example.org/{pkg}", path) for pkg in ("b", "a", "shared")
            for path in sorted((work / pkg).glob("*.go"))]


def reference(name, work):
    exe = work / ("go-reference" + EXE_SUFFIX)
    result = oracle(["build", "-o", exe, "."], work)
    if name in INVALID:
        require(result.rc == 1 and re.search(INVALID[name], result.err, re.I)
                and not exe.exists(), f"{name} Go rejection: {result.summary()}")
        return None
    require(result.rc == 0, f"{name} Go build: {result.summary()}")
    expected = run([exe], work)
    require(expected.rc == 0 and expected.err, f"{name} Go run: {expected.summary()}")
    if name == "packages":
        lines = expected.err.splitlines()
        require(lines.count(b"shared variables") == 1 and
                lines.index(b"a init 112") < lines.index(b"b init 113"),
                f"invalid initialization fixture: {expected.summary()}")
    return expected


def isolated_compiler(path, directory):
    compiler = directory / ("gocaml" + EXE_SUFFIX)
    shutil.copy2(path, compiler)
    tools, empty = directory / "tools", directory / "empty"
    tools.mkdir()
    empty.mkdir()
    env = dict(PATH=str(tools), HOME=str(directory), TMPDIR=str(directory),
               GOCAML_STDLIB=str(empty), GOROOT=str(empty), LC_ALL="C.UTF-8")
    if os.name == "nt":
        # Windows symlinks require extra privileges. Include the toolchain's
        # own DLL directory and only the system directory beside it.
        tools = Path(shutil.which("opt.exe")).parent
        system = os.environ["SystemRoot"]
        env.update(SystemRoot=system, TEMP=str(directory), TMP=str(directory),
                   PATH=os.pathsep.join((str(tools), str(Path(system) / "System32"))))
    else:
        for name in ("opt", "llc", "clang", "ld"):
            location = shutil.which(name)
            require(location, f"missing native tool: {name}")
            (tools / name).symlink_to(location)
    require(shutil.which("go", path=env["PATH"]) is None, "unexpected Go toolchain on PATH")
    return compiler, env


def compare(name, level, expected, actual):
    require(expected.rc == actual.rc, f"{name} {level}: {actual.summary()}")
    for stream in ("out", "err"):
        a, b = getattr(expected, stream), getattr(actual, stream)
        if a == b:
            continue
        for i, (x, y) in enumerate(zip_longest(a.splitlines(True), b.splitlines(True)), 1):
            if x != y:
                raise AssertionError(f"{name} {level} std{stream} line {i}: "
                                     f"Go {str(x)[:200]}, gocaml {str(y)[:200]}")


def candidate(name, work, mappings, expected, compiler, env):
    packages = [arg for package, path in mappings
                for arg in ("--package", f"{package}={path}")]
    sources = sorted(work.glob("*.go"))

    def compile_go(*options):
        result = run([compiler, *options, *packages, *sources], work,
                     compiling=True, env=env)
        if name in INVALID:
            require(result.rc == 1 and LOCATION.search(result.err)
                    and re.search(INVALID[name], result.err, re.I),
                    f"{name} {options} expected positioned rejection: {result.summary()}")
        else:
            require(result.rc == 0, f"{name} {options}: {result.summary()}")

    if name in OFFICIAL:
        missing = run([compiler, "--check", *sources], work, compiling=True, env=env)
        require(missing.rc == 1 and LOCATION.search(missing.err) and name.encode() in missing.err,
                f"{name} unexpectedly accessible without --package: {missing.summary()}")
    compile_go("--check")
    require(not (work / ("a.exe" if EXE_SUFFIX else "a.out")).exists(), "--check published an executable")
    if name not in INVALID:
        ir = work / "source.ll"
        compile_go("--emit-llvm", "-o", ir)
        require(not re.search(rb"\bcall\b[^\n]*@gocaml_call\(", ir.read_bytes()),
                f"{name} invoked the prebuilt standard library bridge")
    for level in ("-O0", "-O2"):
        exe = work / (level[1:] + EXE_SUFFIX)
        compile_go(level, "-o", exe)
        if name in INVALID:
            require(not exe.exists(), f"{name} unexpectedly published {exe.name}")
        else:
            require(exe.is_file(), f"{name} missing {exe.name}")
            compare(name, level, expected, run([exe], work, env=env))
    require(not list(Path(env["GOCAML_STDLIB"]).iterdir()), "empty SDK directory changed")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
    parser.add_argument("--reference-only", action="store_true")
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--case", choices=CASES, action="append")
    args = parser.parse_args()
    if not args.reference_only and not os.access(args.compiler, os.X_OK):
        parser.error(f"compiler missing or not executable: {args.compiler}")
    version = oracle(["env", "GOVERSION"], ROOT)
    require(version.rc == 0 and version.out.strip() == b"go1.22.12",
            f"need Go 1.22.12 on PATH, got {version.summary()}")
    print(f"Go 1.22.12 {'windows' if EXE_SUFFIX else 'linux'}/amd64, seed {args.seed}", flush=True)
    with TemporaryDirectory(prefix="gocaml-source-") as root:
        directory = Path(root)
        if not args.reference_only:
            compiler, env = isolated_compiler(args.compiler.resolve(), directory)
        for name in dict.fromkeys(args.case or CASES):
            work = directory / name
            mappings = fixtures(name, work, args.seed)
            expected = reference(name, work)
            if not args.reference_only:
                candidate(name, work, mappings, expected, compiler, env)
            mode = "Go reference" if args.reference_only else "Go vs isolated gocaml -O0/-O2"
            detail = "rejection" if expected is None else f"{len(expected.err)} stderr bytes"
            print(f"PASS {name}: {mode}, {detail}", flush=True)


if __name__ == "__main__":
    main()
