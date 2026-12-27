"""Check the native assembly as a standalone GCC input, without a Go toolchain."""
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]


def check_assembly(compiler, work, env):
    binary = "standalone.exe" if os.name == "nt" else "standalone"
    links = [()] if os.name == "nt" else [(), ("-no-pie",)]
    # MinGW as uses the ANSI code page for absolute temporary paths.
    # Let GCC use the system temp directory while keeping the compiler
    # and the assembly file in the Unicode test directory.
    gcc_env = env.copy()
    if os.name == "nt":
        for key in ("TMP", "TEMP", "TMPDIR"):
            gcc_env.pop(key, None)
            if key in os.environ:
                gcc_env[key] = os.environ[key]
    cases = [
        (ROOT / "tests/structs/valid/linked.go", 0,
         b"13 true true\n&{<nil>} true true\n<nil> <nil> &{<nil>}\n", b""),
        (ROOT / "integration/pointer_nil.go", 2, b"before store",
         b"panic: runtime error: invalid memory address or nil pointer dereference\n"),
    ]
    for source, code, stdout, stderr in cases:
        for level in ("-O0", "-O2"):
            subprocess.run([compiler, level, "-S", source, "-o", "standalone.s"],
                           cwd=work, env=env, timeout=60, check=True)
            for flags in links:
                subprocess.run(["gcc", *flags, "standalone.s", "-o", binary],
                               cwd=work, env=gcc_env, timeout=60, check=True)
                r = subprocess.run([work / binary], cwd=work, env=env,
                                   capture_output=True, timeout=10)
                if (r.returncode, r.stdout, r.stderr) != (code, stdout, stderr):
                    raise AssertionError((source.name, level, flags, r))
