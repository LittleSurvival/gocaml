"""Compare native Windows front-end tools with the pinned Go scanner and go/types."""
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory


ROOT = Path(__file__).resolve().parents[1]
TOOLS = ROOT / "_windows/dune/default/tests_frontend"


def native_tools():
    if os.name != "nt":
        raise SystemExit("Windows front-end tests require native Windows Python")
    # runner resolves GO122 separately, drops inherited GOROOT/GOEXPERIMENT,
    # and retains the WinLibs GMP DLL without putting Go on the candidate PATH.
    sys.path.insert(0, str(ROOT / "tests"))
    from runner import ENV, GO

    env = dict(ENV, GO111MODULE="off", GOSUMDB="off")
    env.pop("GOCAML_STDLIB", None)
    version = subprocess.check_output([GO, "version"], env=env, cwd=ROOT, timeout=30).strip()
    if version != b"go version go1.22.12 windows/amd64":
        raise SystemExit(f"Expected Go 1.22.12 for Windows x64, got {version!r}")
    print(version.decode("ascii"), flush=True)
    return GO, env


def scan(go, env):
    with TemporaryDirectory(prefix="gocaml-scan-") as directory:
        source = Path(directory) / "source.txt"
        expected = subprocess.check_output([go, "run", ROOT / "tests_frontend/scan_ref.go", source],
                                           cwd=directory, env=env, timeout=120)
        # Preserve raw bytes, including the scanner's UTF-8 and CRLF input.
        subprocess.run([TOOLS / "scan_compare.exe", source], cwd=directory, env=env,
                       input=expected, check=True, timeout=60)


if __name__ == "__main__":
    from type_matrix import matrix

    go, env = native_tools()
    scan(go, env)
    matrix(go, [TOOLS / "type_check.exe"], env)
