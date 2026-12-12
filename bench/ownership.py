"""Compare identical executables with and without link-time event counters."""
import argparse
import json
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "bench/programs/sieve.go"

WRAPPERS = r"""
#include <stdio.h>
void __real_gc_retain(unsigned char *);
void __real_gc_release(unsigned char *);
static unsigned long retains, releases;
void __wrap_gc_retain(unsigned char *p) { ++retains; __real_gc_retain(p); }
void __wrap_gc_release(unsigned char *p) { ++releases; __real_gc_release(p); }
__attribute__((destructor)) static void report(void) {
    fprintf(stderr, "COUNTS %lu %lu\n", retains, releases);
}
"""


def run(*args):
    return subprocess.run(args, capture_output=True, check=True, timeout=60)


def measure(work, compilers, repeats):
    reference = work / "reference"
    run("go", "build", "-o", reference, SOURCE)
    expected = run(reference)
    wrapper = work / "count.c"
    wrapper.write_text(WRAPPERS, encoding="utf8")
    samples = []
    for i, compiler in enumerate(compilers):
        obj, instrumented, native = (work / f"{i}-{s}" for s in ("sieve.o", "counted", "native"))
        run(compiler.resolve(), "-O2", "-c", "-o", obj, SOURCE)
        run("clang", "-O2", obj, ROOT / "runtime/runtime.c", wrapper,
            "-Wl,--wrap=gc_retain,--wrap=gc_release", "-o", instrumented)
        observation = run(instrumented)
        stderr, tag, counts = observation.stderr.rpartition(b"COUNTS ")
        assert tag and (observation.stdout, stderr) == (expected.stdout, expected.stderr)
        retain, release = map(int, counts.split())
        run(compiler.resolve(), "-O2", "-o", native, SOURCE)
        samples.append(dict(retain=retain, release=release, binary_bytes=native.stat().st_size,
                            object_bytes=obj.stat().st_size, milliseconds=[]))
    # The measurements use the production executables, without wrappers.
    for trial in range(repeats + 1):
        for idx in range(len(samples)):
            i = (trial + idx) % len(samples)
            start = time.perf_counter_ns()
            result = run(work / f"{i}-native")
            elapsed = (time.perf_counter_ns() - start) / 1e6
            assert (result.stdout, result.stderr) == (expected.stdout, expected.stderr)
            if trial:
                samples[i]["milliseconds"].append(elapsed)
    for sample in samples:
        sample["median_ms"] = statistics.median(sample["milliseconds"])
    return samples


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, nargs="+", default=[ROOT / "gocaml"])
    parser.add_argument("--repeats", type=int, default=21)
    options = parser.parse_args()
    if options.repeats < 1:
        parser.error("provide a positive sample count")
    with tempfile.TemporaryDirectory() as td:
        print(json.dumps(measure(Path(td), options.compiler, options.repeats), indent=2))
