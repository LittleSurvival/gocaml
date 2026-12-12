"""Cross-package fixtures and a separate opt-in cgo inventory check."""
from pathlib import Path
import sys
from tempfile import TemporaryDirectory

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "tests"))
from runner import DEFAULT_COMPILER, EXE_SUFFIX, run


def check(work, name, cgo="0", exit_code=0):
    env = dict(CGO_ENABLED=cgo, GOTRACEBACK="none")
    source = ROOT / name
    binary = work / ("program" + EXE_SUFFIX)
    oracle = ["go", "build"]
    if cgo == "1":
        if EXE_SUFFIX:
            oracle.append("-ldflags=-linkmode=external -extldflags=-lsynchronization")
        disabled = run([DEFAULT_COMPILER, "--check", source], work, compiling=True)
        if disabled.rc != 1 or b"runtime/cgo" not in disabled.err:
            raise RuntimeError(f"cgo should be opt-in: {disabled.summary()}")
    for tool in (oracle, [DEFAULT_COMPILER, "-O0"], [DEFAULT_COMPILER, "-O2"]):
        binary.unlink(missing_ok=True)
        result = run([*tool, "-o", binary, source], work, compiling=True, extra_env=env)
        if result.rc:
            raise RuntimeError(f"{tool} {name}: {result.summary()}")
        actual = run([binary, "繁體中文"], work, extra_env=env)
        if tool[0] == "go":
            expected = actual
            if expected.rc != exit_code or not (expected.out or expected.err):
                raise RuntimeError(f"unexpected oracle: {expected.summary()}")
        elif actual != expected:
            raise RuntimeError(f"{tool} {name}: {actual.summary()} vs {expected.summary()}")
    print(f"{name} CGO_ENABLED={cgo} passed")


if __name__ == "__main__":
    with TemporaryDirectory() as path:
        work = Path(path)
        check(work, "examples/stdlib.go")
        check(work, "integration/sdk/interop.go")
        check(work, "integration/sdk/unsigned.go", exit_code=2)
        check(work, "integration/sdk/cgo.go", cgo="1")
