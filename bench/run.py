"""Linux CLI measurements with identical fixtures, warmed caches and checked output."""
import argparse
from concurrent.futures import ProcessPoolExecutor
import json
import os
from pathlib import Path
import platform
import re
import statistics
import sys
from tempfile import TemporaryDirectory
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent / "tests"))
from runner import ROOT, build, run  # noqa: E402


def compile_one(tool, src, exe):
    compiler, flag = tool
    exe.unlink(missing_ok=True)
    metrics = {}
    result = build(compiler, [src], exe, flag, metrics)
    if result.rc or not exe.is_file():
        raise RuntimeError(f"{tool} on {src.name}: {result.summary()}")
    return metrics


def execute(exe, expected=None, metrics=None):
    observed = run([exe], exe.parent, metrics=metrics, seconds=10)
    if observed.rc or expected is not None and observed != expected:
        raise RuntimeError(f"{exe} gave {observed.summary()}, expected {expected}")
    return observed


def repeated_build(task):
    tool, source, exe = task
    return compile_one(tool, source, exe)


def benchmark(program, tools, repeats, jobs):
    original = program.read_bytes()
    edited, changes = re.subn(rb"\bn := (\d+)\b",
                             lambda m: b"n := " + str(int(m[1]) + 1).encode(), original)
    if changes != 1:
        raise ValueError(f"{program} must have one edited input n")
    with TemporaryDirectory(prefix="gocaml-bench-") as td:
        base = Path(td)
        src = base / "main.go"
        exe = base / "out"
        oracle = {}
        for source in [original, edited]:
            src.write_bytes(source)
            compile_one((None, "go"), src, exe)
            oracle[source] = execute(exe)
        if oracle[original] == oracle[edited]:
            raise ValueError(f"{program} changed input didn't change output")

        for tool in tools:
            src.write_bytes(original)
            compile_one(tool, src, exe)
            execute(exe, oracle[original])
            size = exe.stat().st_size
            samples = []
            for _ in range(repeats):
                normal = compile_one(tool, src, exe)
                runtime = {}
                execute(exe, oracle[original], runtime)
                src.write_bytes(edited)
                delta = compile_one(tool, src, exe)
                execute(exe, oracle[edited])
                src.write_bytes(original)
                samples.append(dict(build_ms=normal["ms"], build_rss_KiB=normal["rss_KiB"],
                                    run_ms=runtime["ms"], run_rss_KiB=runtime["rss_KiB"],
                                    edited_ms=delta["ms"]))

            rates = {}
            for workers in sorted({1, jobs}):
                tasks = [(tool, src, base / f"parallel{i}") for i in range(jobs * repeats)]
                with ProcessPoolExecutor(max_workers=workers) as pool:
                    # Spawn the workers before measuring a fixed batch.
                    list(pool.map(repeated_build, tasks[:workers]))
                    start = time.perf_counter()
                    list(pool.map(repeated_build, tasks))
                    rates[workers] = len(tasks) / (time.perf_counter() - start)
                for _, _, path in tasks:
                    execute(path, oracle[original])

            summary = {k: round(statistics.median(s[k] for s in samples), 3)
                       for k in samples[0]}
            print(f"{program.stem} {tool[1]} {summary} bytes={size} "
                  f"builds/s={ {k: round(v, 2) for k, v in rates.items()} }", flush=True)
            yield dict(program=program.stem, compiler=tool[1], samples=samples, medians=summary,
                       binary_bytes=size, builds_per_second=rates)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, default=ROOT / "gocaml")
    parser.add_argument("--reference-only", action="store_true")
    parser.add_argument("--repeats", type=int, default=3)
    parser.add_argument("--jobs", type=int, default=2)
    parser.add_argument("--json", type=Path, help="store raw measurements")
    args = parser.parse_args()
    if min(args.jobs, args.repeats) < 1:
        parser.error("jobs and repeats must be positive")
    tools = [(None, "go")]
    if not args.reference_only:
        tools += [(args.compiler.resolve(), flag) for flag in ("-O0", "-O2")]
    cpu = next(line.partition(":")[2].strip()
               for line in Path("/proc/cpuinfo").read_text().splitlines()
               if line.startswith("model name"))
    info = dict(kernel=platform.release(), cpu=cpu, cpus=len(os.sched_getaffinity(0)),
                go=run(["go", "version"], ROOT).out.decode().strip(), gomaxprocs=2,
                jobs=args.jobs, repeats=args.repeats)
    print(info)
    rows = []
    for path in sorted((HERE / "programs").glob("*.go")):
        rows.extend(benchmark(path, tools, args.repeats, args.jobs))
    if args.json:
        args.json.write_text(json.dumps(dict(environment=info, results=rows), indent=2) + "\n")


if __name__ == "__main__":
    main()
