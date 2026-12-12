"""Go and gocaml differential tests, executed in temporary build directories."""
import argparse
import hashlib
import os
import random
import re
import sys
from concurrent.futures import ProcessPoolExecutor
from dataclasses import dataclass
from pathlib import Path
from tempfile import TemporaryDirectory

from generate_slices import programs as slice_programs
from runner import DEFAULT_COMPILER, EXE_SUFFIX, ROOT, build, run
from stdlib_survey import require_version

HERE = ROOT / "tests"
# Keep this list explicit so regressions cannot silently remove accepted inputs.
OFFICIAL = tuple((HERE / "official-run.txt").read_text(encoding="utf8").splitlines())
BUILD = ("fixedbugs/bug110.go", "fixedbugs/bug155.go", "fixedbugs/issue5002.go",
         "fixedbugs/issue5841.go", "fixedbugs/issue60582.go", "fixedbugs/issue64826.go")
DIAG = re.compile(rb"[^\s:]+\.go:[1-9]\d*:[1-9]\d*:")


@dataclass
class Case:
    name: str
    sources: dict[str, bytes]
    invalid: bool = False
    merged: bytes | None = None
    importcfg: bytes | None = None
    model: bytes | None = None


class Failure(Exception):
    def __init__(self, kind, message):
        self.kind = kind
        super().__init__(message)


def examples(suite):
    if suite in ("official", "compile"):
        env = run(["go", "env", "GOROOT"], ROOT, compiling=True)
        if env.rc:
            raise RuntimeError(env.summary())
        testdir = Path(os.getenv("GOCAML_GO_TESTDIR", Path(os.fsdecode(env.out.strip())) / "test"))
        manifest = OFFICIAL + BUILD
        if suite == "compile":
            manifest = (HERE / "official-compile.txt").read_text(encoding="utf8").splitlines()
            exports = run(["go", "list", "-export", "-f",
                           "packagefile {{.ImportPath}}={{.Export}}", "fmt"], ROOT, compiling=True)
            if exports.rc:
                raise RuntimeError(exports.summary())
        for name in manifest:
            path = testdir / name
            if not path.is_file():
                raise SystemExit(f"missing {path}, use the Go 1.22.12 test directory "
                                 "(see GOCAML_GO_TESTDIR in docs/verification/TESTING.md)")
            src = path.read_bytes()
            directive = b"// compile" if suite == "compile" else b"// build" if name in BUILD else b"// run"
            if src.splitlines()[0].rstrip() != directive:
                raise ValueError(f"unexpected directive in {path}")
            if suite == "compile":
                yield Case(f"compile/{name}", {path.name: src}, importcfg=exports.out)
                continue
            if name in BUILD:
                # The upstream recipe requires only a build. We additionally
                # compare behavior for this reviewed, deterministic subset.
                yield Case(f"official/build/{name}", {path.name: src})
                continue
            golden = path.with_suffix(".out")
            yield Case(f"official/{name}", {path.name: src},
                       merged=golden.read_bytes() if golden.exists() else b"")
        return
    location = ROOT / "integration" if suite == "semantic" else HERE
    for category in ("valid", "invalid"):
        for path in sorted((location / suite / category).glob("*")):
            files = sorted(path.glob("*.go")) if path.is_dir() else [path]
            if files and all(f.suffix == ".go" for f in files):
                yield Case(path.relative_to(location).as_posix(),
                           {f.name: f.read_bytes() for f in files}, category == "invalid")


def generated(count, seed):
    rng = random.Random(seed)

    def expr(n):
        if n == 0:
            return rng.choice(["x", "y", "z"])
        op = rng.choice(["+", "-", "*", "^", "&", "&^", "|", "<<", ">>", "/", "%"])
        if op in ("<<", ">>"):
            rhs = str(rng.choice([0, 1, 31, 63, 64, 65]))
        elif op in ("/", "%"):
            rhs = rng.choice(["x", "y", "z"])
        else:
            rhs = expr(n - 1)
        return f"({expr(n - 1)} {op} {rhs})"

    for i in range(count):
        a, b, c = (rng.choice([-1, 1]) * rng.randint(1, 2**32) for _ in range(3))
        e = expr(4)
        # Pure expressions and wrapping integers make addition of zero valid.
        src = f"""package main
func main() {{
    x, y, z := {a}, {b}, {c}
    println(x, y, z)
    result := {e}
    println(result, (0 + {e}) == result)
}}
"""
        yield Case(f"fuzz/{seed}/{i}", {"main.go": src.encode()})


def check(case, compiler, work):
    files = []
    for name, src in case.sources.items():
        path = work / name
        path.write_bytes(src)
        files.append(path)

    if case.importcfg is not None:
        cfg = work / "importcfg"
        cfg.write_bytes(case.importcfg)
        ref = run(["go", "tool", "compile", "-e", "-p=p", f"-importcfg={cfg}", *files],
                  work, compiling=True)
        if ref.rc:
            raise Failure("reference", f"go tool compile failed {ref.summary()}")
        if compiler:
            checked = run([compiler, "--check", *files], work, compiling=True)
            if checked.rc:
                raise Failure("check", checked.summary())
        return

    def execute(exe):
        result = run([exe], work)
        if case.merged is not None:
            combined = run([exe], work, combined=True)
            if combined.rc or combined.out != case.merged:
                raise Failure(f"{exe.name}-golden", f"upstream .out mismatch {combined.summary()}")
        return result

    oracle = work / ("oracle" + EXE_SUFFIX)
    ref = build(None, files, oracle, None)
    if case.invalid:
        if ref.rc <= 0 or not DIAG.search(ref.err):
            raise Failure("reference", f"expected Go diagnostic, got {ref.summary()}")
    else:
        if ref.rc:
            raise Failure("reference", f"go build failed {ref.summary()}")
        expected = execute(oracle)
        if expected.rc:
            raise Failure("reference", f"Go program failed {expected.summary()}")
        if case.model is not None and (expected.out != case.model or expected.err):
            raise Failure("reference", f"slice model disagrees with Go {expected.summary()}")
        if case.name.startswith("fuzz/") and not expected.err.endswith(b" true\n"):
            raise Failure("reference", f"metamorphic property failed {expected.summary()}")

    if compiler is None:
        return
    checked = run([compiler, "--check", *files], work, compiling=True)
    if case.invalid:
        if checked.rc <= 0 or not DIAG.search(checked.err):
            raise Failure("diagnostic", f"expected positioned rejection {checked.summary()}")
    elif checked.rc:
        raise Failure("check", checked.summary())
    for flag in ("-O0", "-O2"):
        output = work / (flag[1:] + EXE_SUFFIX)
        output.unlink(missing_ok=True)
        actual = build(compiler, files, output, flag)
        if case.invalid:
            if actual.rc <= 0 or not DIAG.search(actual.err) or output.exists():
                raise Failure(f"{flag}-rejection", f"expected positioned rejection {actual.summary()}")
            continue
        if actual.rc or not output.is_file():
            raise Failure(f"{flag}-build", actual.summary())
        observed = execute(output)
        if expected != observed:
            raise Failure(f"{flag}-run", f"Go {expected.summary()} vs gocaml {observed.summary()}")


def reduce_lines(case, compiler, work, failure):
    """Bounded delta debugging on single-file cases, preserving Go acceptance."""
    name, src = next(iter(case.sources.items()))
    lines = src.splitlines(keepends=True)
    n = 2
    left = 30
    while len(lines) > 1 and left:
        chunk = (len(lines) + n - 1) // n
        for pos in range(0, len(lines), chunk):
            if not left:
                break
            left -= 1
            candidate = lines[:pos] + lines[pos + chunk:]
            try:
                check(Case(case.name, {name: b"".join(candidate)}), compiler, work)
            except Failure as diff:
                if diff.kind == failure.kind:
                    lines = candidate
                    n = max(n - 1, 2)
                    break
            except (OSError, OverflowError):
                pass
        else:
            if n >= len(lines):
                break
            n = min(len(lines), 2 * n)
    return b"".join(lines)


def verify(arg):
    case, compiler, shrink = arg
    with TemporaryDirectory(prefix="gocaml-test-") as td:
        work = Path(td)
        try:
            check(case, compiler, work)
            return case.name, None
        except (Failure, OSError, OverflowError) as error:
            label = hashlib.sha256(case.name.encode() + b"".join(case.sources.values())).hexdigest()[:16]
            saved = HERE / "failures" / label
            saved.mkdir(exist_ok=True, parents=True)
            for name, src in case.sources.items():
                (saved / name).write_bytes(src)
            (saved / "failure.txt").write_text(f"{case.name}\n{error}\n", encoding="utf8")
            if (shrink and isinstance(error, Failure) and error.kind != "reference"
                    and not case.invalid and not case.name.startswith("official/")
                    and case.merged is None and case.importcfg is None
                    and len(case.sources) == 1):
                reduced = reduce_lines(case, compiler, work, error)
                (saved / "reduced.go").write_bytes(reduced)
            return case.name, f"{error} (see {saved.relative_to(ROOT)})"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
    parser.add_argument("--reference-only", action="store_true")
    parser.add_argument("--suite", action="append",
                        choices=("core", "official", "challenge", "semantic", "range", "named", "compile",
                                 "slices", "structs", "methods"))
    parser.add_argument("--filter", default="", help="substring in case path")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--fuzz", type=int, default=0, help="extra generated programs")
    parser.add_argument("--slice-fuzz", type=int, default=0, help="generated slice aliasing sequences")
    parser.add_argument("--no-reduce", action="store_true")
    args = parser.parse_args()
    compiler = None if args.reference_only else args.compiler.resolve()
    if compiler and not os.access(compiler, os.X_OK):
        parser.error(f"compiler missing or not executable: {compiler}")
    if args.jobs < 1 or min(args.fuzz, args.slice_fuzz) < 0:
        parser.error("expected positive jobs and nonnegative fuzz count")
    try:
        require_version()
    except (OSError, RuntimeError, OverflowError) as error:
        parser.error(str(error))
    cases = []
    for suite in args.suite or ["core"]:
        batch = list(examples(suite))
        if not batch:
            parser.error(f"empty suite: {suite}")
        cases.extend(batch)
    cases.extend(generated(args.fuzz, args.seed))
    for name, source, expected in slice_programs(args.slice_fuzz, args.seed):
        cases.append(Case(name, {"main.go": source}, model=expected))
    cases = [case for case in cases if args.filter in case.name]
    if not cases:
        parser.error("no matching cases")
    tasks = [(c, compiler, not args.no_reduce) for c in cases]
    failed = 0
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for name, error in pool.map(verify, tasks):
            failed += error is not None
            print(f"FAIL {name}: {error}" if error else f"PASS {name}", flush=True)
    mode = "Go vs -O0/-O2"
    if any(case.importcfg is not None for case in cases):
        mode = "Go vs --check" if all(c.importcfg is not None for c in cases) else "mixed checks"
    print(f"{'reference only' if compiler is None else mode}: "
          f"{len(tasks) - failed} passed, {failed} failed")
    return int(bool(failed))


if __name__ == "__main__":
    sys.exit(main())
