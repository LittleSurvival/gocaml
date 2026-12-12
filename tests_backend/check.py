"""Verify generated LLVM modules and link with a separately built C runtime."""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile


ROOT = Path(__file__).resolve().parents[1]


def run(*argv):
    subprocess.run(argv, check=True, timeout=60, cwd=ROOT)


def observe(path):
    result = subprocess.run([path], env=dict(os.environ, GOTRACEBACK="none"),
                            capture_output=True, timeout=5, cwd=path.parent)
    return result.returncode, result.stdout, result.stderr


def check_malformed_owners(owner, env=None):
    failures = {
        "cap": "makeslice: cap out of range",
        "tag": "invalid bridge result tag",
        "offset": "invalid bridge slice offset",
        "length": "invalid bridge slice size",
        "alias": "invalid bridge slice alias",
        "root": "invalid bridge slice alias",
        "string": "unexpected bridge owner",
        "callback": "invalid pinned bridge result",
        "alignment": "invalid pinned bridge slice",
    }
    for case, reason in failures.items():
        result = subprocess.run([owner, case], cwd=owner.parent, env=env,
                                capture_output=True, timeout=10)
        expected = f"panic: runtime error: {reason}\n".encode()
        if (result.returncode, result.stdout, result.stderr) != (2, b"", expected):
            raise SystemExit(f"unsafe result for malformed {case}: {result!r}")
    print(len(failures), "malformed descriptors rejected")


def runtime_abi(text, kind):
    signatures = {}
    for line in text.splitlines():
        if not line.startswith(kind + ' ') or not ('@gc_' in line or '@gocaml_runtime_init(' in line):
            continue
        prefix, rest = line.split('@', 1)
        name, params = rest.split('(', 1)
        args = params.split(')', 1)[0].split(',')
        signatures[name] = prefix.split()[-1], tuple(a.split()[0] for a in args if a)
    if not signatures:
        raise ValueError(f'no runtime signatures in {kind} lines')
    return signatures


def check_layout(ir, abi):
    text = ir.read_text(encoding='utf-8')
    declarations = runtime_abi(text, 'declare')
    if declarations != abi:
        raise SystemExit(f'runtime ABI mismatch: {declarations.items() ^ abi.items()}')
    label = None
    for line in text.splitlines():
        if match := re.match(r'^([\w.]+):', line):
            label = match.group(1)
        if ' = alloca ' in line and label != 'entry':
            raise SystemExit(f'non-entry alloca in block {label}: {line}')


def instrument(ir):
    # LLVM's ASan pass visits marked functions only. Keep the verified
    # original intact and instrument a separate module for the extra run.
    tagged = ir.with_name('tagged.ll')
    out = ir.with_name(ir.stem + '-asan.ll')
    text = ir.read_text(encoding='utf-8')
    marked, count = re.subn(r'^(define .*) \{$', r'\1 sanitize_address {',
                            text, flags=re.MULTILINE)
    if not count or count != len(re.findall(r'^define ', text, re.MULTILINE)):
        raise ValueError('could not mark all LLVM functions for ASan')
    tagged.write_text(marked, encoding='utf-8')
    run('opt', '-passes=verify,asan,verify', '-S', tagged, '-o', out)
    if '@__asan_init' not in out.read_text(encoding='utf-8'):
        raise ValueError('LLVM did not add ASan instrumentation')
    return out


def check(tmp, compiler, sanitize, generated):
    runtime = tmp / 'runtime.o'
    flags = ['-fsanitize=address,undefined', '-fno-sanitize-recover=all'] if sanitize else []
    run('gcc', '-std=c11', '-O2', '-Wall', '-Wextra', '-Werror', *flags,
        '-c', 'runtime/runtime.c', '-o', runtime)
    header = tmp / 'runtime.ll'
    run('clang', '-std=c11', '-S', '-emit-llvm', 'runtime/runtime.c', '-o', header)
    abi = runtime_abi(header.read_text(encoding='utf-8'), 'define')
    for test in sorted((ROOT / 'tests_backend').glob('*.go')):
        native = tmp / 'native'
        reference = tmp / 'reference'
        ir = tmp / 'module.ll'
        obj = tmp / 'module.o'
        run('go', 'build', '-o', reference, test)
        expected = observe(reference)
        run(compiler, '--emit-llvm', '-o', ir, test)
        run('opt', '-passes=verify', '-disable-output', ir)
        check_layout(ir, abi)
        optimized = tmp / 'optimized.ll'
        run(compiler, '-O2', '--emit-llvm', '-o', optimized, test)
        run('opt', '-passes=verify', '-disable-output', optimized)
        modules = [(ir, ('-O0', '-O2')), (optimized, ('-O0',))]
        if generated:
            modules += [(instrument(ir), ('-O0', '-O2')), (instrument(optimized), ('-O0',))]
        for module, levels in modules:
            for level in levels:
                run('clang', level, '-c', module, '-o', obj)
                run('gcc', *flags, obj, runtime, '-o', native)
                actual = observe(native)
                if actual != expected:
                    raise SystemExit(f'{test.name} {module.name} {level} mismatch: '
                                     f'{actual!r} vs {expected!r}')
                print(test.name, module.name, level, 'OK', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--compiler', type=Path, default=ROOT / 'gocaml')
    parser.add_argument('--sanitize-runtime', action='store_true')
    parser.add_argument('--sanitize-generated', action='store_true',
                        help='also instrument generated LLVM IR with AddressSanitizer')
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as work:
        check(Path(work), args.compiler.resolve(),
              args.sanitize_runtime or args.sanitize_generated, args.sanitize_generated)
