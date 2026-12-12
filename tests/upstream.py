"""Fetch pinned inputs, then run unmodified upstream programs and the GoAWK Go suite."""
import argparse
import hashlib
import os
from pathlib import Path
import sys
from tempfile import TemporaryDirectory
import urllib.request
import zipfile

HERE = Path(__file__).resolve().parent
CACHE = HERE / "upstream-cache"
EULER = ("https://raw.githubusercontent.com/hermanschaaf/go-euler/"
         "b817538360935373b9a23fa409690840368e1c1d/")
TARGETS = {
    "euler": ("48.go", EULER + "48.go",
              "acef6d5ea7256cbe90d54cb432c27da4da731dca6e5d924f7f3729dc5795f605"),
    "collatz": ("14.go", EULER + "14.go",
                "c46f698eeedc2f7709c0389650bdaf88728973c5f5d66e643b25544d6d6d1be3"),
    "goawk": ("goawk-v1.28.0.zip",
              "https://proxy.golang.org/github.com/benhoyt/goawk/@v/v1.28.0.zip",
              "83d6d593f1c413a2a185b533503d6301aac83ee43d749afa22ef8d9fdbbe225c"),
}


def longest_chain(limit):
    """Count steps until reaching an already computed smaller start."""
    lengths = [0] * limit
    best = 1
    for start in range(2, limit):
        value, steps = start, 0
        while value >= start:
            value = 3 * value + 1 if value & 1 else value // 2
            steps += 1
        lengths[start] = steps + lengths[value]
        if lengths[start] > lengths[best]:
            best = start
    return best


def fetch(name, offline):
    filename, url, digest = TARGETS[name]
    path = CACHE / filename
    if path.exists():
        data = path.read_bytes()
    else:
        if offline:
            raise FileNotFoundError(f"missing {path}, use --fetch-only first")
        with urllib.request.urlopen(url, timeout=45) as response:
            data = response.read(16 << 20)
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f"SHA-256 mismatch for {url}")
    if not path.exists():
        CACHE.mkdir(exist_ok=True)
        path.write_bytes(data)
    return path


def exercise(name, archive, compiler, work):
    from runner import ENV, EXE_SUFFIX, Result, run
    env = {k: ENV[k] for k in ("PATH", "LC_ALL", "GOENV", "GOFLAGS", "GOWORK", "GOTOOLCHAIN",
                              "CGO_ENABLED", "GOPROXY", "GOMAXPROCS", "GOOS", "GOARCH", "GOAMD64")}
    home = work / "home"
    home.mkdir()
    env.update(HOME=str(home), USER="compiler", GOCACHE=str(Path.home() / ".cache" / "go-build"))
    if os.name == "nt":
        for key in ("SystemRoot", "ComSpec", "LOCALAPPDATA", "TEMP", "TMP", "USERPROFILE"):
            env[key] = os.environ[key]
        env["GOCACHE"] = str(Path(os.environ["LOCALAPPDATA"]) / "go-build")

    if name == "goawk":
        with zipfile.ZipFile(archive) as z:
            z.extractall(work)
        package = work / "github.com/benhoyt/goawk@v1.28.0"
        source = package / "goawk.go"
        reference_input = "."
        # Real invocation documented in goawk.go.
        values = work / "values.txt"
        values.write_bytes(b"foo 12\nbar 34\nbaz 56\n")
        argv = ["{ sum += $2 } END { print sum }", values]
        expected = Result(0, b"102\n", b"")
    else:
        package = work
        source = package / archive.name
        source.write_bytes(archive.read_bytes())
        reference_input = source
        argv = []
        if name == "collatz":
            answer = longest_chain(1_000_000)
        else:
            answer = sum(pow(i, i, 10**10) for i in range(1, 1001)) % 10**10
        expected = Result(0, f"{answer}\n".encode(), b"")

    def test_go(args):
        tests = run(["go", "test", "-count=1", *args], package,
                    env=env, compiling=True, seconds=120)
        print(tests.out.decode("utf8", "replace"), end="")
        if tests.rc:
            print(f"FAIL {name} go test {tests.summary()}")
        return tests.rc == 0

    passed = True
    levels = ["go"] if compiler is None else ["go", "-O0", "-O2"]
    for level in levels:
        exe = work / f"out-{level}{EXE_SUFFIX}"
        cmd = (["go", "build", "-o", exe, reference_input] if level == "go"
               else [compiler, level, "-o", exe, source])
        compiled = run(cmd, package, compiling=True, env=env)
        if compiled.rc or not exe.is_file():
            print(f"FAIL {name} {level} compilation {compiled.summary()}")
            passed = False
            continue
        result = run([exe, *argv], package, env=env)
        if result != expected:
            print(f"FAIL {name} {level} execution {result.summary()}, expected {expected.summary()}")
            passed = False
        else:
            print(f"PASS {name} {level} {result.summary()}", flush=True)
        if name == "goawk":
            # GoAWK's own test driver is always built with gc. Its -goawk
            # flag selects the externally built executable for CLI tests.
            args = ["./..."] if level == "go" else [".", "-args", "-goawk", exe]
            if not test_go(args):
                passed = False
    return passed


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", choices=TARGETS)
    from runner import DEFAULT_COMPILER
    parser.add_argument("--compiler", default=DEFAULT_COMPILER, type=Path)
    parser.add_argument("--reference-only", action="store_true")
    parser.add_argument("--offline", action="store_true")
    parser.add_argument("--fetch-only", action="store_true")
    args = parser.parse_args()
    compiler = None if args.reference_only else args.compiler.resolve()
    if not args.fetch_only and compiler and not os.access(compiler, os.X_OK):
        parser.error(f"compiler missing or not executable: {compiler}")
    if not args.fetch_only:
        from stdlib_survey import require_version
        try:
            require_version()
        except (OSError, RuntimeError, OverflowError) as error:
            parser.error(str(error))
    passed = True
    for name in [args.project] if args.project else TARGETS:
        path = fetch(name, args.offline)
        print(f"verified {path.name} SHA-256", flush=True)
        if args.fetch_only:
            continue
        with TemporaryDirectory(prefix="gocaml-upstream-") as td:
            if not exercise(name, path, compiler, Path(td)):
                passed = False
    return int(not passed)


if __name__ == "__main__":
    sys.exit(main())
