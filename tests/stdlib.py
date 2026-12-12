"""Compare trusted standard-library calls against native Go 1.22.12."""
import argparse
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
import json
import os
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory

from runner import DEFAULT_COMPILER, EXE_SUFFIX, run
from stdlib_survey import (FIXTURES, TARGET, VERSION, blank_imports, build_imports, digest,
                           inventory, library_digests, require_version)


IMPORT = re.compile(r'^import[ \t]+(?:\w+[ \t]+)?"([^"]+)"[ \t]*(?:// (helper|ERROR))?$', re.M)
LOCATION = re.compile(rb"main\.go:([1-9]\d*):[1-9]\d*:")
KINDS = ("calls", "constants", "invalid")


def fixtures(kinds, match, public):
    for kind in KINDS:
        for path in sorted((FIXTURES / kind).glob("*.go")):
            text = path.read_text(encoding="utf8")
            imports = IMPORT.findall(text)
            packages = [name for name, marker in imports if marker != "helper"]
            name = path.relative_to(FIXTURES).as_posix()
            if match and match not in name and not any(match in p for p in packages):
                continue
            # Credit just the target package. For instance a strings.Reader
            # can feed a decoder without counting this as a test of strings.
            if kind != "invalid" and (len(packages) != 1 or any(p not in public for p, _ in imports)):
                raise ValueError(f"{name} needs a single public package under test")
            expected = [i for i, line in enumerate(text.splitlines(), 1) if "// ERROR" in line]
            if len(expected) != int(kind == "invalid"):
                raise ValueError(f"{name} needs one // ERROR marker only for negative cases")
            observed_kind = kind
            # The Windows log/syslog package contains only doc.go. Check
            # rejection at the symbol use and never credit an API call.
            if TARGET["GOOS"] == "windows" and kind != "invalid" and packages == ["log/syslog"]:
                expected = [i for i, line in enumerate(text.splitlines(), 1) if "syslog." in line]
                if len(expected) != 1:
                    raise ValueError(f"{name} needs one Linux-only syslog use")
                observed_kind = "invalid"
            if observed_kind not in kinds:
                continue
            yield dict(file=name, kind=observed_kind, packages=packages, sha256=digest(path),
                       error_line=expected[0] if expected else None)


class Mismatch(Exception):
    pass


def compile_case(cmd, work, error_line, output):
    status = run(cmd, work, compiling=True, seconds=120)
    if error_line is not None:
        location = LOCATION.search(status.err)
        if (status.rc != 1 or not location or int(location[1]) != error_line
                or output.exists()):
            raise Mismatch(f"expected rejection at main.go:{error_line}, got {status.summary()}")
    elif status.rc or (cmd[1] != "--check" and not output.is_file()):
        raise Mismatch(status.summary())


def execute(output):
    result = run([output], output.parent, seconds=5,
                 extra_env={"TZ": "UTC", "GOTRACEBACK": "none"})
    if result.rc:
        raise Mismatch(result.summary())
    return result


def check(task):
    case, compiler = task
    stage = "reference"
    try:
        with TemporaryDirectory(prefix="gocaml-stdlib-") as directory:
            work = Path(directory)
            path = work / "main.go"
            path.write_bytes((FIXTURES / case["file"]).read_bytes())
            if digest(path) != case["sha256"]:
                raise Mismatch("fixture changed while testing")
            line = case["error_line"]
            oracle = work / ("reference" + EXE_SUFFIX)
            compile_case(["go", "build", "-o", oracle, path], work, line, oracle)
            if line is None:
                expected = execute(oracle)
                if not (expected.out or expected.err):
                    raise Mismatch("positive fixture lacks observable output")
            if compiler is None:
                return dict(case, status="reference")
            stage = "check"
            compile_case([compiler, "--check", path], work, line, work / ("a.exe" if EXE_SUFFIX else "a.out"))
            for level in ("-O0", "-O2"):
                stage = level + "-build"
                output = work / (level[1:] + EXE_SUFFIX)
                compile_case([compiler, level, "-o", output, path], work, line, output)
                if line is None:
                    stage = level + "-run"
                    actual = execute(output)
                    if expected != actual:
                        raise Mismatch(f"Go {expected.summary()} vs gocaml {actual.summary()}")
            return dict(case, status="passed")
    except (OSError, Mismatch, TimeoutError, OverflowError) as exc:
        return dict(case, status="failed", stage=stage, reason=str(exc))


def link_imports(compiler, public):
    """Build and run an empty main with all public packages initialized together."""
    stage = "reference-build"
    executed = []
    try:
        with TemporaryDirectory(prefix="gocaml-std-link-") as directory:
            work = Path(directory)
            source = work / "main.go"
            source.write_bytes(blank_imports(sorted(public)))
            go = work / ("go-reference" + EXE_SUFFIX)
            reference = build_imports(source, work, go)
            stage = "reference-run"
            expected = execute(go)
            executed.append("go")
            if expected.out or expected.err:
                raise Mismatch(f"unexpected output from empty Go main: {expected.summary()}")
            if compiler is not None:
                stage = "check"
                compile_case([compiler, "--check", source], work, None, work / ("a.exe" if EXE_SUFFIX else "a.out"))
                for level in ("-O0", "-O2"):
                    stage = level + "-build"
                    output = work / (level[1:] + EXE_SUFFIX)
                    compile_case([compiler, level, "-o", output, source], work, None, output)
                    stage = level + "-run"
                    actual = execute(output)
                    executed.append(level)
                    if expected != actual:
                        raise Mismatch(f"Go {expected.summary()} vs gocaml {actual.summary()}")
        return dict(count=len(public), status="passed" if compiler else "reference",
                    executed=executed, reference=reference)
    except (OSError, Mismatch, RuntimeError, TimeoutError, OverflowError) as exc:
        return dict(count=len(public), status="failed", stage=stage, reason=str(exc), executed=executed)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
    parser.add_argument("--reference-only", action="store_true")
    parser.add_argument("--list", action="store_true", help="list fixtures and untested public packages")
    parser.add_argument("--kind", choices=KINDS, action="append")
    parser.add_argument("--quick", action="store_true", help="small SDK regression set")
    parser.add_argument("--filter", default="", help="substring of a case path or import")
    parser.add_argument("--link-imports", action="store_true",
                        help="also link and execute one empty main with every public blank import")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--json", type=Path, help="write per-case data for stdlib_survey.py")
    args = parser.parse_args()
    compiler = None if args.reference_only or args.list else args.compiler.resolve()
    if compiler and (not compiler.is_file() or not os.access(compiler, os.X_OK)):
        parser.error(f"compiler is not executable: {compiler}")
    if args.jobs < 1:
        parser.error("need a positive job count")
    try:
        require_version()
        fingerprint = digest(compiler) if compiler else None
        library_hashes = library_digests(compiler) if compiler else None
        public = {p for p, r in inventory().items() if r["group"] == "public"}
        cases = list(fixtures(dict.fromkeys(args.kind or KINDS), args.filter, public))
        if args.quick:
            quick = {"calls/runtime.go", "calls/strings.go", "calls/strconv.go",
                     "calls/bytes_buffer.go", "calls/encoding_hex.go", "calls/path_filepath.go",
                     "calls/log_syslog.go", "calls/slices_sort_func.go", "constants/os.go",
                     "invalid/argument_type.go", "invalid/method_arity.go"}
            cases = [case for case in cases if case["file"] in quick]
    except (OSError, ValueError, RuntimeError, TimeoutError, OverflowError) as exc:
        parser.error(str(exc))
    if not cases:
        parser.error("no matching cases")
    if args.list:
        for case in cases:
            print(case["file"], *case["packages"])
        calls = {c["packages"][0] for c in cases if c["kind"] == "calls"}
        print(f"{len(cases)} cases, {len(calls)} packages targeted for calls")
        print("no call selected:", *sorted(public - calls))
        return 0
    result = dict(go_version=VERSION, target=TARGET, compiler_sha256=fingerprint,
                  library_sha256=library_hashes, cases=[])
    if args.link_imports:
        result["link_imports"] = link_imports(compiler, public)
        print("joint public blank import execution", result["link_imports"], flush=True)
    with ProcessPoolExecutor(max_workers=args.jobs) as pool:
        for row in pool.map(check, [(c, compiler) for c in cases]):
            result["cases"].append(row)
            print(row["status"], row["file"], row.get("stage", ""), row.get("reason", ""),
                  flush=True)
    if compiler and (digest(compiler) != fingerprint or library_digests(compiler) != library_hashes):
        parser.error("compiler or standard library changed during testing, rerun")
    for kind in KINDS:
        rows = [r for r in result["cases"] if r["kind"] == kind]
        if rows:
            counts = dict(Counter(r["status"] for r in rows))
            packages = {p for r in rows if r["status"] != "failed" for p in r["packages"]}
            print(f"{kind}: {counts}", f"({len(packages)} packages)" if kind != "invalid" else "")
    if args.json:
        args.json.write_text(json.dumps(result, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    return int(any(r["status"] == "failed" for r in result["cases"]) or
               result.get("link_imports", {}).get("status") == "failed")


if __name__ == "__main__":
    sys.exit(main())
