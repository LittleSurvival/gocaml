"""Replay reviewed Go 1.22.12 Example functions against their original Output."""
import argparse
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
import json
import os
from pathlib import Path
import re
import shutil
from tempfile import TemporaryDirectory

from runner import DEFAULT_COMPILER, ENV, EXE_SUFFIX, run
from stdlib_survey import TARGET, VERSION, digest, go, library_digests, require_version


# Deterministic examples, without network access or external filesystem I/O.
EXAMPLES = (
    ("bytes", "ExampleBuffer_Bytes"),
    ("bytes", "ExampleBuffer_Next"),
    ("bytes", "ExampleClone"),
    ("crypto/sha256", "ExampleSum256"),
    ("encoding/base64", "ExampleEncoding_EncodeToString"),
    ("encoding/hex", "ExampleEncodeToString"),
    ("encoding/json", "ExampleValid"),
    ("errors", "ExampleNew"),
    ("hash/crc32", "ExampleMakeTable"),
    ("html", "ExampleEscapeString"),
    ("math/bits", "ExampleAdd64"),
    ("math/bits", "ExampleOnesCount16"),
    ("net/url", "ExampleQueryEscape"),
    ("path", "ExampleExt"),
    ("regexp", "ExampleQuoteMeta"),
    ("regexp", "ExampleRegexp_FindString"),
    ("slices", "ExampleBinarySearch"),
    ("sort", "ExampleInts"),
    ("strconv", "ExampleAppendBool"),
    ("strings", "ExampleCount"),
    ("time", "ExampleDuration_Hours"),
    ("unicode", "ExampleToUpper"),
    ("unicode/utf8", "ExampleDecodeRuneInString"),
    ("path", "ExampleSplit"),
    ("strings", "ExampleCut"),
)
# Only execute the reviewed function bodies from the pinned GOROOT.
# Expected output always comes from the original example comment.
REVIEWED = "8f782ecb58109ad5b4b0d7b06b83cd92eaa7a8bd2416f34c68b1d38ee653f419"
OFFLINE = dict(GOPROXY="off", GOSUMDB="off", GOVCS="*:off", GOTRACEBACK="none", TZ="UTC")


def extract(root, package, name):
    filename = "example_math_test.go" if name == "ExampleAdd64" else "example_test.go"
    path = Path("src") / package / filename
    raw = (root / path).read_bytes()
    # These gofmt-formatted declarations have no nested unindented closing braces.
    pattern = rb"^func " + name.encode() + rb"\(\) \{.*?^}\n"
    match = re.search(pattern, raw, re.MULTILINE | re.DOTALL)
    if not match:
        raise ValueError(f"missing {path} {name}")
    body = match[0]
    line = raw.count(b"\n", 0, match.start()) + 1
    output = re.search(rb"\n\t// Output:([^\n]*)\n((?:\t//[^\n]*\n)*)}\n\Z", body)
    if not output:
        raise ValueError(f"missing ordered Output at {path}:{line} {name}")
    comments = [output[1]]
    comments.extend(s.removeprefix(b"\t//").removeprefix(b" ") for s in output[2].splitlines())
    expected = b"\n".join(comments).decode("utf8").strip()
    helper = "os" if name == "ExampleBuffer_Bytes" else "fmt"
    header = f'package main\nimport "{package}"\nimport "{helper}"\n'.encode()
    source = header + body + f"func main() {{ {name}() }}\n".encode()
    record = dict(package=package, name=name, source=path.as_posix(), line=line,
                  sha256=sha256(body).hexdigest(), expected=expected)
    return record, source, body


def execute(task):
    record, source, compiler, tools = task
    with TemporaryDirectory(prefix="gocaml-example-") as folder:
        work = Path(folder)
        (work / "main.go").write_bytes(source)
        reference = None
        results = {}
        for label, cmd in [("Go", ["go", "build"]), ("-O0", [compiler, "-O0"]),
                           ("-O2", [compiler, "-O2"])]:
            stage = "compile"
            try:
                binary = work / (("reference" if label == "Go" else label[1:]) + EXE_SUFFIX)
                env = OFFLINE if label == "Go" else dict(OFFLINE, PATH=tools)
                built = run([*cmd, "-o", binary, "main.go"], work, compiling=True,
                            seconds=45, extra_env=env)
                if built.rc or not binary.is_file():
                    raise ValueError(built.summary())
                stage = "run"
                actual = run([binary], work, seconds=5, extra_env=dict(OFFLINE, PATH=tools))
                # Go's testing/example.go compares TrimSpace(stdout) with
                # TrimSpace(Output). Also check exact bytes against the Go process.
                if actual.rc or actual.err or actual.out.decode("utf8").strip() != record["expected"]:
                    raise ValueError(f"Output mismatch: {actual.summary()}")
                if label == "Go":
                    reference = actual
                elif reference is not None and actual != reference:
                    raise ValueError(f"expected {reference.summary()}, got {actual.summary()}")
                results[label] = dict(status="passed", stdout=actual.out.decode("utf8"))
            except (ValueError, OSError, OverflowError) as exc:
                results[label] = dict(status="failed", stage=stage, reason=str(exc))
        record["results"] = results
        record["passed"] = all(r["status"] == "passed" for r in results.values())
        return record


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=DEFAULT_COMPILER)
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--json", type=Path, help="save provenance, output and failure details")
    args = parser.parse_args()
    if args.jobs < 1:
        parser.error("--jobs must be positive")
    compiler = args.compiler.resolve()
    require_version()
    root = Path(go("env", "GOROOT").strip())
    reviewed = [extract(root, *entry) for entry in EXAMPLES]
    if sha256(b"".join(body for _, _, body in reviewed)).hexdigest() != REVIEWED:
        parser.error("Go example bodies differ from the reviewed release")
    report = dict(version=VERSION, target=TARGET, compiler=digest(compiler),
                  sdk=library_digests(compiler))
    with TemporaryDirectory(prefix="gocaml-example-tools-") as folder:
        # WinLibs tools need their adjacent DLLs and MinGW sysroot. The
        # Windows runner has already isolated these directories from Go.
        windows = os.name == "nt"
        tools = ENV["PATH"] if windows else folder
        for name in ("opt", "llc", "clang", "ld.lld" if windows else "ld"):
            path = shutil.which(name, path=ENV["PATH"])
            if not path:
                parser.error(f"required native tool missing: {name}")
            if not windows:
                (Path(folder) / name).symlink_to(path)
        if shutil.which("go", path=tools):
            parser.error("Go found on the native tool PATH")
        tasks = [(record, source, compiler, tools) for record, source, _ in reviewed]
        with ProcessPoolExecutor(max_workers=args.jobs) as pool:
            records = list(pool.map(execute, tasks))
    if digest(compiler) != report["compiler"] or library_digests(compiler) != report["sdk"]:
        parser.error("compiler or standard library changed during testing, rerun")
    for case in records:
        print("PASS" if case["passed"] else "FAIL",
              f'{case["source"]}:{case["line"]}', case["name"])
        for label, result in case["results"].items():
            if result["status"] != "passed":
                print(" ", label, result["stage"], result["reason"])
    count = sum(case["passed"] for case in records)
    packages = len({case["package"] for case in records if case["passed"]})
    print(f"{count}/{len(records)} upstream examples passed in {packages} packages")
    if args.json:
        report.update(passed=count, packages_passed=packages, cases=records)
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, ensure_ascii=False, indent=2) + "\n", encoding="utf8")
    return int(count != len(records))


if __name__ == "__main__":
    raise SystemExit(main())
