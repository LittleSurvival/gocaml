"""Verify generated LLVM modules and link with a separately built C runtime."""
import argparse
import os
from pathlib import Path
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def run(*argv):
    subprocess.run(argv, check=True, timeout=60, cwd=ROOT)


def observe(path):
    result = subprocess.run([path], env=dict(os.environ, GOTRACEBACK="none"),
                            capture_output=True, timeout=5, cwd=path.parent)
    return result.returncode, result.stdout, result.stderr


def check(tmp, compiler, sanitize):
    runtime = tmp / 'runtime.o'
    flags = ['-fsanitize=address,undefined', '-fno-sanitize-recover=all'] if sanitize else []
    run('gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', *flags,
        '-c', 'runtime/runtime.c', '-o', runtime)
    for test in sorted((ROOT / 'tests_backend').glob('*.go')):
        native = tmp / 'native'
        reference = tmp / 'reference'
        ir = tmp / 'module.ll'
        obj = tmp / 'module.o'
        run('go', 'build', '-o', reference, test)
        expected = observe(reference)
        run(compiler, '--emit-llvm', '-o', ir, test)
        run('opt', '-passes=verify', '-disable-output', ir)
        for level in ['-O0', '-O2']:
            run('clang', level, '-c', ir, '-o', obj)
            run('gcc', *flags, obj, runtime, '-o', native)
            actual = observe(native)
            if actual != expected:
                raise SystemExit(f'{test.name} {level} mismatch: {actual!r} vs {expected!r}')
            print(test.name, level, 'OK')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'gocaml')
    parser.add_argument('--sanitize-runtime', action='store_true')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        check(Path(work), args.compiler.resolve(), args.sanitize_runtime)
