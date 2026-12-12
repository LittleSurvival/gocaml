"""Inventory diagnostics on a Go 1.22 testdir subset. No source program is run."""
import argparse
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
import json
import os
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory

from runner import ROOT, run
from verify import DIAG

# Go 1.22 src/cmd/internal/testdir/testdir_test.go enumerates these directories.
DIRS = (".", "ken", "chan", "interface", "syntax", "dwarf", "fixedbugs", "codegen",
        "runtime", "abi", "typeparam", "typeparam/mdempsky", "arenas")


def selected(testdir):
    for directory in DIRS:
        for path in sorted((testdir / directory).glob("*.go")):
            if path.name.startswith(("_", ".")):
                continue
            data = path.read_bytes().lstrip()
            recipe = data.partition(b"\n")[0].strip()
            if recipe not in (b"// run", b"// compile"):
                continue
            if re.search(rb"(?m)^//(?:go:build| *\+build)\s", data):
                continue
            yield str(path.relative_to(testdir)), recipe[3:].decode()


def inspect(task):
    compiler, testdir, name, recipe = task
    row = dict(file=name, recipe=recipe)
    with TemporaryDirectory(prefix="gocaml-survey-") as work:
        try:
            result = run([compiler, "--check", testdir / name], work,
                         compiling=True, seconds=5)
        except (TimeoutError, OverflowError) as error:
            return dict(row, status="limit", reason=str(error))
        if result.rc == 0 and not result.err:
            return dict(row, status="accepted")
        if result.rc > 0 and DIAG.search(result.err):
            text = result.err.decode("utf8", "replace").splitlines()[0]
            reason = text.partition(": error: ")[2] or text
            return dict(row, status="rejected", diagnostic=text, reason=reason)
        return dict(row, status="unexpected", reason=result.summary())


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "gocaml")
    parser.add_argument("--jobs", type=int, default=4)
    parser.add_argument("--json", type=Path, help="record per-file diagnostics")
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    if not os.access(compiler, os.X_OK) or args.jobs < 1:
        parser.error("need an executable compiler and positive job count")
    env = run(["go", "env", "GOROOT"], ROOT, compiling=True)
    if env.rc:
        parser.error(env.summary())
    testdir = Path(os.getenv("GOCAML_GO_TESTDIR", Path(os.fsdecode(env.out.strip())) / "test")).resolve()
    tasks = [(compiler, testdir, *pair) for pair in selected(testdir)]
    if not tasks:
        parser.error(f"no // run or // compile inputs under {testdir}")
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        rows = list(pool.map(inspect, tasks, chunksize=8))
    print(f"{testdir} {len(rows)} single-file probes (--check only)")
    for recipe in ("run", "compile"):
        counts = Counter(r["status"] for r in rows if r["recipe"] == recipe)
        print(f"{recipe}: {dict(counts)}")
    reasons = Counter(r["reason"] for r in rows if r["status"] == "rejected")
    print("Most frequent first diagnostics")
    for reason, count in reasons.most_common(12):
        print(f"{count:5d}  {reason}")
    issues = [r for r in rows if r["status"] not in ("accepted", "rejected")]
    for row in issues:
        print(row)
    if args.json:
        args.json.write_text(json.dumps(rows, indent=2, ensure_ascii=False) + "\n", encoding="utf8")
    return int(bool(issues))


if __name__ == "__main__":
    sys.exit(main())
