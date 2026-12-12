"""Exercise a prebuilt standard library using only the native toolchain."""
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
SDK = Path(os.environ.get("GOCAML_STDLIB", ROOT / "_stdlib")).resolve()
ARCHIVE = "libgocamlstd.a"
MAIN = """package main
import (
    "strings"
    "fmt"
    "math"
)
func main() {
    s := strings.ToUpper(strings.TrimSpace("  Abc漢  "))
    fmt.Println(s, digest(s), math.Sqrt(81.0) == 9)
}
"""
DIGEST = """package main
import (
    "crypto/sha256"
    "encoding/hex"
)
func digest(s string) string {
    h := sha256.New()
    n, err := h.Write([]byte(s))
    if err != nil || n != len(s) { return "failed write" }
    return hex.EncodeToString(h.Sum(nil))
}
"""


def check(work):
    # Relocate the compiler without its adjacent SDK. Both success and
    # failure paths must use the directory selected for this invocation.
    compiler = work / "gocaml"
    shutil.copy2(ROOT / "gocaml", compiler)
    sources = [work / "主 程式.go", work / "digest.go"]
    for path, src in zip(sources, (MAIN, DIGEST)):
        path.write_text(src, encoding="utf-8")
    tools = work / "tools"
    tools.mkdir()
    for tool in ("opt", "llc", "clang", "ld"):
        path = shutil.which(tool)
        if not path:
            raise RuntimeError(f"required native tool missing: {tool}")
        (tools / tool).symlink_to(path)
    env = dict(PATH=str(tools), HOME=str(work), TMPDIR=str(work), LC_ALL="C")
    assert shutil.which("go", path=env["PATH"]) is None

    def run(*args, status=0):
        result = subprocess.run(args, cwd=work, env=env, capture_output=True, timeout=60)
        if result.returncode != status:
            raise AssertionError((args, result.returncode, result.stdout, result.stderr))
        return result

    def compile_go(*args, status=0):
        result = run(compiler, *args, *sources, status=status)
        assert not result.stdout, result.stdout
        if status == 0:
            assert not result.stderr, result.stderr
        assert not list(work.glob("*.part")), "temporary output was not cleaned up"
        return result.stderr

    data = "ABC漢".encode("utf-8")
    expected = data + b" " + hashlib.sha256(data).hexdigest().encode("ascii") + b" true\n"

    def verify(executable):
        result = run(executable)
        assert (result.stdout, result.stderr) == (expected, b""), result

    missing = compile_go("--check", status=1)
    assert b":3:5: error: standard library unavailable" in missing, missing
    assert b'"strings"' in missing and b"make stdlib" in missing, missing
    assert not (work / "a.out").exists()

    sdk = work / "自訂 SDK"
    sdk.mkdir()
    env["GOCAML_STDLIB"] = str(sdk)
    shutil.copyfile(SDK / "catalog.tsv", sdk / "catalog.tsv")
    archive = sdk / ARCHIVE
    output = work / "測試程式"
    runtime = work / "runtime.o"
    run("clang", "-std=c11", "-O2", "-fPIC", "-c", ROOT / "runtime/runtime.c", "-o", runtime)

    # Type checking and code generation need only the catalog. Link each
    # intermediate artifact separately against the original, complete SDK.
    for level in ("-O0", "-O2"):
        compile_go(level, "--check")
        assert not (work / "a.out").exists()
        for mode, ext in (("--emit-llvm", "ll"), ("-S", "s"), ("-c", "o")):
            artifact = work / f"program{level}.{ext}"
            compile_go(level, mode, "-o", artifact)
            if ext == "ll":
                run("opt", "-passes=verify", "-disable-output", artifact)
            run("clang", artifact, runtime, SDK / ARCHIVE, "-pthread", "-lm", "-ldl", "-o", output)
            verify(output)

    # A failed link must leave a previously working executable intact.
    previous = output.read_bytes()
    missing = compile_go("-O0", "-o", output, status=1)
    assert b"standard library missing" in missing and b"make stdlib" in missing, missing
    assert output.read_bytes() == previous
    archive.write_bytes(b"invalid archive\n")
    damaged = compile_go("-O2", "-o", output, status=1)
    assert ARCHIVE.encode("ascii") in damaged, damaged
    assert output.read_bytes() == previous
    verify(output)
    unpublished = work / "new-output"
    compile_go("-o", unpublished, status=1)
    assert not unpublished.exists()

    shutil.copyfile(SDK / ARCHIVE, archive)
    for level in ("-O0", "-O2"):
        executable = work / f"linked{level}"
        compile_go(level, "-o", executable)
        verify(executable)
    print("SDK CLI passed: no Go in PATH, relocated SDK, both optimization levels, "
          "LLVM/assembly/object relinking, diagnostics and output preservation")


if __name__ == "__main__":
    with TemporaryDirectory() as path:
        check(Path(path))
