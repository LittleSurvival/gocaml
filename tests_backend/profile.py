"""Measure LLVM verification/optimization and codegen for dense array values."""
import argparse
from pathlib import Path
import statistics
import subprocess
import tempfile
import time

from check import ROOT, observe, run


def fixture(n):
    fields = ','.join(str(i + 1) for i in range(n))
    return f"""package main
func bump(x [{n}]int) [{n}]int {{ x[{n - 1}]++; return x }}
func main() {{
    x := [{n}]int{{{fields}}}
    println(bump(x)[{n - 1}], x[{n - 1}])
}}
"""


def profile(tmp, compiler, sizes, repeats):
    runtime = tmp / 'runtime.o'
    run('clang', '-O2', '-c', 'runtime/runtime.c', '-o', runtime)
    print('elements,level,median_ms,peak_KiB,ir_bytes,object_bytes')
    src, ir, bc, obj, rss, exe, ref = (tmp / p for p in
        ('main.go', 'module.ll', 'module.bc', 'module.o', 'rss', 'exe', 'ref'))
    for n in sizes:
        src.write_text(fixture(n), encoding='utf-8')
        run('go', 'build', '-o', ref, src)
        expected = observe(ref)
        run(compiler, '--emit-llvm', '-o', ir, src)
        for level in (0, 2):
            passes = 'verify' if level == 0 else 'verify,default<O2>,verify'
            elapsed = []
            peak = 0
            for _ in range(repeats):
                start = time.perf_counter()
                for cmd in (
                    ['opt', '-S', '-passes=' + passes, ir, '-o', bc],
                    ['llc', f'-O={level}', '-relocation-model=pic',
                     '-filetype=obj', bc, '-o', obj],
                ):
                    subprocess.run(['/usr/bin/time', '-f', '%M', '-o', rss, *cmd],
                                   check=True, timeout=60)
                    peak = max(peak, int(rss.read_text(encoding='utf-8')))
                elapsed.append((time.perf_counter() - start) * 1000)
            run('clang', obj, runtime, '-o', exe)
            if observe(exe) != expected:
                raise SystemExit(f'mismatch for [{n}]int at -O{level}')
            print(f'{n},O{level},{statistics.median(elapsed):.1f},{peak},'
                  f'{ir.stat().st_size},{obj.stat().st_size}')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'gocaml')
    parser.add_argument('--sizes', type=int, nargs='+', default=[16, 512, 1024])
    parser.add_argument('--repeats', type=int, default=3)
    args = parser.parse_args()
    if args.repeats < 1 or not all(1 <= n <= 4096 for n in args.sizes):
        parser.error('choose positive repeats and array sizes between 1 and 4096')
    with tempfile.TemporaryDirectory() as work:
        profile(Path(work), args.compiler.resolve(), args.sizes, args.repeats)
