"""Inventory Go 1.22.12 packages, import checks and source checks independently."""
import argparse
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
import hashlib
import json
import os
from pathlib import Path
import re
import sys
from tempfile import TemporaryDirectory

from runner import DEFAULT_COMPILER, ENV, EXE_SUFFIX, ROOT, run


VERSION = "go1.22.12"
PUBLIC_COUNT = 162
TARGET = {k: ENV[k] for k in ("GOOS", "GOARCH", "GOAMD64", "CGO_ENABLED")}
FIXTURES = ROOT / "tests" / "stdlib"
POSITION = re.compile(rb"\.go:[1-9]\d*:[1-9]\d*:")
NON_GO = ("CFiles", "CXXFiles", "MFiles", "HFiles", "FFiles", "SFiles", "SwigFiles",
          "SwigCXXFiles", "SysoFiles", "EmbedFiles")

if "GOCAML_STDLIB" in ENV:
    # The candidate is invoked from a fresh directory for each case.
    ENV["GOCAML_STDLIB"] = str(Path(ENV["GOCAML_STDLIB"]).resolve())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def library_digests(compiler):
    directory = Path(ENV.get("GOCAML_STDLIB", compiler.parent / "_stdlib"))
    return {file: digest(directory / file) if (directory / file).is_file() else None
            for file in ("catalog.tsv", "libgocamlstd.a")}


def go(*args, cwd=ROOT, seconds=60):
    result = run(["go", *args], cwd, compiling=True, seconds=seconds)
    if result.rc:
        raise RuntimeError(f"go {args[0]} failed: {result.summary()}")
    return result.out.decode("utf8")


def require_version():
    version = go("env", "GOVERSION").strip()
    if version != VERSION:
        source = "GO122 or build.cmd setup" if os.name == "nt" else "PATH"
        raise RuntimeError(f"need {VERSION} via {source}, found {version}")


def inventory():
    # go list returns a stream of JSON objects, with no delimiting array.
    data = go("list", "-json", "std")
    decoder = json.JSONDecoder()
    offset = 0
    items = {}
    while offset < len(data):
        if data[offset].isspace():
            offset += 1
            continue
        obj, offset = decoder.raw_decode(data, offset)
        name = obj["ImportPath"]
        if (not obj.get("Standard") or not obj.get("Goroot") or obj.get("Error")
                or obj.get("Incomplete") or obj.get("CgoFiles") or name in items):
            raise RuntimeError(f"unexpected go list record: {name}")
        parts = name.split("/")
        # Vendored paths can also contain an internal component. Count once.
        group = ("vendor" if "vendor" in parts else
                 "internal" if "internal" in parts else "public")
        items[name] = dict(
            group=group, directory=obj["Dir"], go_files=obj.get("GoFiles", []),
            non_go={key: obj[key] for key in NON_GO if obj.get(key)},
            test_files=len(obj.get("TestGoFiles", [])) + len(obj.get("XTestGoFiles", [])))
    count = sum(v["group"] == "public" for v in items.values())
    if count != PUBLIC_COUNT:
        raise RuntimeError(f"expected {PUBLIC_COUNT} public packages for {VERSION}, found {count}")
    return items


def blank_imports(packages):
    lines = ["package main", *(f'import _ "{p}"' for p in packages), "func main() {}"]
    return ("\n".join(lines) + "\n").encode("utf8")


def build_imports(path, work, output):
    """Keep the CGO=0 result separate from the Windows external-link check."""
    result = run(["go", "build", "-o", output, path], work, compiling=True, seconds=300)
    if result.rc == 0 and output.is_file():
        return {"CGO_ENABLED=0": "linked"}
    # The pinned Windows runtime/race object references the native Sleep
    # import. Only this specific failure permits a second reference build.
    known = b'internal error: import symbol "__imp_Sleep" with no underlying sym'
    if not (os.name == "nt" and result.rc == 1 and not output.exists()
            and result.err.splitlines()[-1:] == [known]):
        raise RuntimeError(f"Go joint import build failed: {result.summary()}")
    external = run(["go", "build", "-ldflags=-linkmode=external -extldflags=-lsynchronization",
                    "-o", output, path], work, compiling=True, seconds=300, extra_env={"CGO_ENABLED": "1"})
    if external.rc or not output.is_file():
        raise RuntimeError(f"Go external import build failed: {external.summary()}")
    return {"CGO_ENABLED=0": result.err.decode("utf8", "replace"), "CGO_ENABLED=1": "linked"}


def probe(compiler, work, files):
    try:
        result = run([compiler, "--check", *files], work, compiling=True, seconds=15,
                     extra_env={"PATH": ""})
    except (TimeoutError, OverflowError) as exc:
        return dict(status="limit", reason=str(exc))
    if result.rc == 0 and not result.err:
        return dict(status="accepted")
    if result.rc == 1 and POSITION.search(result.err):
        line = result.err.decode("utf8", "replace").splitlines()[0]
        return dict(status="rejected", diagnostic=line,
                    reason=line.partition(": error: ")[2] or line)
    return dict(status="unexpected", reason=result.summary())


def inspect(task):
    compiler, name, entry = task
    with TemporaryDirectory(prefix="gocaml-std-") as directory:
        work = Path(directory)
        if entry["group"] == "public":
            program = work / "main.go"
            program.write_bytes(blank_imports([name]))
            entry["blank_import"] = probe(compiler, work, [program])
        else:
            entry["blank_import"] = dict(status="restricted")
        files = [Path(entry["directory"]) / f for f in entry["go_files"]]
        entry["source"] = (probe(compiler, work, files) if files else
                           dict(status="no_go_files"))
        return name, entry


def merge_api_report(items, path, compiler_hash, library_hashes):
    report = json.loads(path.read_text(encoding="utf8"))
    if (report["go_version"] != VERSION or report["target"] != TARGET
            or report["compiler_sha256"] != compiler_hash
            or report["library_sha256"] != library_hashes):
        raise RuntimeError("API report is for a different compiler, library, target or Go version")
    for case in report["cases"]:
        fixture = (FIXTURES / case["file"]).resolve()
        if not fixture.is_relative_to(FIXTURES) or digest(fixture) != case["sha256"]:
            raise RuntimeError(f"API fixture changed: {case['file']}")
        if case["kind"] not in ("calls", "constants"):
            continue
        for name in case["packages"]:
            if name not in items or items[name]["group"] != "public":
                raise RuntimeError(f"unrecognized API package: {name}")
            items[name].setdefault(case["kind"], {})[case["file"]] = case["status"]
    return report.get("link_imports"), dict(Counter(r["status"] for r in report["cases"]))


def survey(compiler, jobs, api_report):
    require_version()
    fingerprint = digest(compiler)
    library_hashes = library_digests(compiler)
    items = inventory()
    public = [name for name, row in items.items() if row["group"] == "public"]
    # Validate all candidate import paths together using an external main
    # package. Do not run the aggregate or claim this exercises the APIs.
    with TemporaryDirectory(prefix="gocaml-std-go-") as directory:
        work = Path(directory)
        path = work / "main.go"
        path.write_bytes(blank_imports(public))
        reference = build_imports(path, work, work / ("imports" + EXE_SUFFIX))
    tasks = [(compiler, name, row) for name, row in items.items()]
    with ProcessPoolExecutor(max_workers=jobs) as pool:
        items = dict(pool.map(inspect, tasks))
    if fingerprint != digest(compiler) or library_hashes != library_digests(compiler):
        raise RuntimeError("compiler or standard library changed during survey, rerun")
    summary = dict(total=len(items), groups=dict(Counter(v["group"] for v in items.values())),
                   selected_go_files=sum(len(row["go_files"]) for row in items.values()),
                   go_blank_imports_linked=len(public), reference=reference)
    if api_report:
        summary["link_imports"], summary["fixtures"] = merge_api_report(
            items, api_report, fingerprint, library_hashes)
        print("Differential fixtures", summary["fixtures"])
        if summary["link_imports"]:
            print("Joint blank import execution", summary["link_imports"])
    print(f"{VERSION} {TARGET} std packages: {len(items)} {summary['groups']}")
    for mode, result in reference.items():
        if result == "linked":
            print(f"Survey importability check: Go {mode} linked all {len(public)} public packages")
        else:
            print(f"Go {mode} joint import linker failure: {result.splitlines()[-1]}")
    issues = []
    joint = summary.get("link_imports")
    if joint is not None and (joint.get("status") != "passed" or joint.get("count") != len(public)
                              or joint.get("executed") != ["go", "-O0", "-O2"]):
        issues.append(("joint blank import execution incomplete", joint))
    for kind in ("blank_import", "source"):
        summary[kind] = {}
        for group in summary["groups"]:
            subset = [v[kind] for v in items.values() if v["group"] == group]
            counts = dict(Counter(x["status"] for x in subset))
            summary[kind][group] = counts
            print(f"gocaml --check {kind} {group}: {counts}")
        for name, entry in items.items():
            status = entry[kind]["status"]
            if (status in ("limit", "unexpected") or
                    (kind == "blank_import" and entry["group"] == "public" and status != "accepted")):
                issues.append((kind, name, entry[kind]))
    for kind in ("calls", "constants"):
        if not api_report:
            summary[kind] = None
            print(f"API {kind}: not measured (supply --api-report)")
            continue
        attempted = [r[kind] for r in items.values() if kind in r]
        passed = sum("passed" in results.values() for results in attempted)
        all_passed = sum(set(results.values()) == {"passed"} for results in attempted)
        summary[kind] = dict(packages_tested=len(attempted), packages_with_pass=passed,
                             packages_all_passed=all_passed,
                             untested=sorted(p for p in public if kind not in items[p]))
        print(f"API {kind}: {len(attempted)} packages tested, {passed} with any passing "
              f"fixture, {all_passed} with all tested fixtures passing")
    for issue in issues:
        print(issue, file=sys.stderr)
    return (dict(go_version=VERSION, target=TARGET, compiler_sha256=fingerprint,
                 library_sha256=library_hashes,
                 summary=summary, packages=items), bool(issues))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
    parser.add_argument("--json", type=Path, help="write package-level observations")
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--api-report", type=Path, help="merge a matching stdlib.py --json run")
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    if args.jobs < 1 or not compiler.is_file() or not os.access(compiler, os.X_OK):
        parser.error("need an executable compiler and positive job count")
    try:
        report, failed = survey(compiler, args.jobs, args.api_report)
        if args.json:
            args.json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    except (OSError, ValueError, RuntimeError, KeyError, TimeoutError, OverflowError) as exc:
        parser.error(str(exc))
    return int(failed)


if __name__ == "__main__":
    sys.exit(main())
