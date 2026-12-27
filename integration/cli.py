"""Exercise all output modes without installing Go tools in the compiler PATH."""
from pathlib import Path
from tempfile import TemporaryDirectory
import os
import re
import shutil
import subprocess

from standalone import check_assembly

ROOT = Path(__file__).resolve().parents[1]
COMPILER = ROOT / 'gocaml'


def check(work):
    tools = work / 'tools'
    tools.mkdir()
    for name in ('opt', 'llc', 'llvm-link', 'clang', 'ld', 'gcc', 'as'):
        (tools / name).symlink_to(shutil.which(name))
    env = dict(os.environ, PATH=str(tools))
    source = work / "測 試.go"
    data = b'package main\nfunc main(){println("result",6*7)}\n'
    source.write_bytes(data)

    def compile_go(*args, ok=True):
        p = subprocess.run([COMPILER, *args, source], capture_output=True,
                           cwd=work, timeout=30, env=env)
        if (p.returncode == 0) != ok:
            raise AssertionError((args, p.returncode, p.stderr))
        return p

    def command(*args):
        return subprocess.run(args, cwd=work, capture_output=True, check=True, timeout=30)

    def verify_program(path):
        result = command(path)
        assert (result.stdout, result.stderr) == (b'', b'result 42\n')

    check_assembly(COMPILER, work, env)
    compile_go('--check')
    assert not (work / 'a.out').exists()
    compile_go()
    verify_program(work / 'a.out')
    for flag in ('-O0', '-O2'):
        ll = compile_go(flag, '--emit-llvm', '-o', '-').stdout
        assert re.search(rb'(?m)^define (?:noundef )?i32 @main\(\)', ll)
        assert ll == compile_go(flag, '--emit-llvm', '-o', '-').stdout
        out = work / "程式"
        compile_go(flag, '-o', out)
        verify_program(out)
        compile_go(flag, '-o', 'second')
        assert out.read_bytes() == (work / 'second').read_bytes()
        for mode, name in [('-S', 'out.s'), ('-c', 'out.o')]:
            compile_go(flag, mode, '-o', name)
            compile_go(flag, mode, '-o', 'second')
            assert (work / name).read_bytes() == (work / 'second').read_bytes()
            command('clang', name, ROOT / 'runtime/runtime.c', '-o', out)
            verify_program(out)
    compile_go('-o', source, ok=False)
    assert source.read_bytes() == data
    init = work / 'init.go'
    init.write_text('package main\nfunc init(){ println("once") }', encoding='utf8')
    compile_go(init, '-o', out)
    assert command(out).stderr == b'once\nresult 42\n'
    for duplicate in (init, './init.go'):
        problem = compile_go(init, duplicate, '-o', out, ok=False)
        assert b'duplicate input' in problem.stderr
        assert command(out).stderr == b'once\nresult 42\n'
    source.write_text('package lib\nfunc Twice(x int) int {return 2*x}', encoding='utf8')
    compile_go('--check')
    compile_go(ok=False)
    for method, call in [('String', 'fmt.Println(T(3))'), ('Error', 'panic(T(3))'),
                         ('String', 'fmt.Println(new(T))'),
                         ('Error', 'fmt.Println(&struct{ X T }{})'),
                         ('String', 'fmt.Println(struct{ X *T }{new(T)})')]:
        source.write_text('package main\nimport "fmt"\ntype T int\n'
                          f'func (T) {method}() string {{return "custom"}}\n'
                          f'func main(){{fmt.Println(T(3).{method}()); {call}}}', encoding='utf8')
        assert b'implicit Error or String' in compile_go('--check', ok=False).stderr
    source.write_text('package main\nfunc main(){\n a := ;\n b := ;\n}', encoding='utf8')
    previous = out.read_bytes()
    result = compile_go('-o', out, ok=False)
    assert result.stderr.count(b': error: ') >= 2, result.stderr
    assert out.read_bytes() == previous
    assert not list(work.glob('*.part'))
    print("CLI modes, repeatability, no-Go PATH, UTF-8, diagnostics, output preservation passed")


if __name__ == '__main__':
    with TemporaryDirectory() as path:
        check(Path(path))
