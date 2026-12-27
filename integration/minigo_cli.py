"""Exercise the single-file Mini Go interface and link its assembly with GCC."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory


def check(compiler, work):
    src = Path("作業 one") / "answer.test.go"
    source = work / src
    source.parent.mkdir()
    asm = source.with_suffix(".s")
    data = b'package main\nimport "fmt"\nfunc main(){ p:=new(int); *p=42; fmt.Print(*p,"\\n") }\n'
    source.write_bytes(data)
    # Neither the compiler nor its output gets Go or a standard library SDK.
    if os.name == "nt":
        winlibs = Path(shutil.which("opt.exe")).parent
        path = os.pathsep.join(map(str, (winlibs, Path(os.environ["SystemRoot"]) / "System32")))
    else:
        tools = work / "tools"
        tools.mkdir()
        for name in ("opt", "llc", "llvm-link", "gcc", "as", "ld"):
            (tools / name).symlink_to(shutil.which(name))
        path = str(tools)
    env = dict(os.environ, PATH=path, GOCAML_STDLIB=str(work / "no-sdk"))
    assert not shutil.which("go", path=env["PATH"])
    # Disable the automatic Windows LLVM lookup as well as PATH for front-end checks.
    empty = str(work / "no-tools")
    frontend = dict(env, PATH=empty, GOCAML_TOOLCHAINS=empty, ProgramFiles=empty)

    def invoke(*args, code=0, tools=False):
        p = subprocess.run([compiler, *args], cwd=work, env=env if tools else frontend,
                           capture_output=True, timeout=30)
        if p.returncode != code or p.stdout or (code and not p.stderr):
            raise AssertionError((args, p.returncode, p.stdout, p.stderr))
        return p.stderr.decode("utf-8").replace("\r\n", "\n")

    for args in [(), ("--parse-only",), ("wrong.txt",), ("wrong.GO",), (src, src),
                 ("--check", src), ("--debug", "--debug", src),
                 ("--type-only", src, "--parse-only"), ("-o", "file.s", src)]:
        message = invoke(*args, code=1)
        assert "usage:" in message, (args, message)
    invoke("absent.go", code=1)
    assert not invoke("--parse-only", src)
    assert not invoke(src, "--type-only")
    assert not asm.exists()

    source.write_bytes(b"package main\nfunc f(n int) {}\nfunc main() { f() }\n")
    assert not invoke("--parse-only", src)
    for args in [("--type-only", src), (src,), ("--debug", src)]:
        error = invoke(*args, code=1)
        assert re.fullmatch(re.escape(str(src)) + r":3:15:\n[^\n]+\n", error), error
    source.write_bytes(b"package main\nfunc main( {\n")
    for args in [("--parse-only", src), ("--type-only", src), (src,)]:
        assert invoke(*args, code=1).startswith(f"{src}:2:")
    source.write_bytes(b"package main\nfunc main() { _ = -9223372036854775808 }\n")
    assert not invoke("--type-only", src)
    for n in (2**63, -(2**63)-1):
        source.write_text(f"package main\nfunc main() {{ _ = {n} }}\n", encoding="utf-8")
        assert "signed 64-bit" in invoke("--parse-only", src, code=1)
    source.write_bytes(b"package main\nfunc helper() {}\n")
    invoke("--type-only", src, code=1)
    assert not asm.exists()

    source.write_bytes(data)
    asm.write_bytes(b"keep")
    invoke("--type-only", src)
    invoke(src, code=1)  # Missing LLVM must not truncate an existing output.
    assert asm.read_bytes() == b"keep"
    binary = source.parent / ("result.exe" if os.name == "nt" else "result")
    for args in [(src,), ("--debug", src)]:
        debug = invoke(*args, tools=True)
        if "--debug" in args:
            assert "define i32 @main()" in debug
        else:
            assert not debug
        for flags in ([()] if os.name == "nt" else [(), ("-no-pie",)]):
            subprocess.run(["gcc", *flags, asm.name, "-o", binary.name],
                           cwd=source.parent, env=env, check=True, timeout=30)
            p = subprocess.run([binary], cwd=source.parent, env=frontend,
                               capture_output=True, timeout=10, check=True)
            assert (p.stdout, p.stderr) == (b"42\n", b""), p
        asm.unlink()
    assert source.read_bytes() == data
    assert set(work.iterdir()) == ({source.parent} if os.name == "nt" else {source.parent, tools})
    assert set(source.parent.iterdir()) == {source, binary}

    # An SDK built for the full compiler must not turn success into a link failure.
    sdk = compiler.parent / ("_windows/bin/_stdlib" if os.name == "nt" else "_stdlib")
    if (sdk / "catalog.tsv").is_file():
        env["GOCAML_STDLIB"] = str(sdk)
        source.write_bytes(b'package main\nimport "strings"\nfunc main(){ _ = strings.ToUpper("a") }\n')
        assert "with gocaml" in invoke(src, code=1, tools=True)
        assert not asm.exists()


if __name__ == "__main__":
    with TemporaryDirectory() as directory:
        check(Path(sys.argv[1]).resolve(), Path(directory))
    print("Mini Go CLI and standalone assembly passed")
