"""Find the MinGW GMP archive used by the native OCaml switch."""
from pathlib import Path
import shutil
import subprocess


def output(*args):
    return subprocess.check_output(args).decode("utf-8").strip()


cc = output("ocamlopt", "-config-var", "c_compiler")
archive = output(cc, "-print-file-name=libgmp.a")
if archive.startswith("/"):
    archive = output("cygpath", "-w", archive)
if not Path(archive).is_absolute() or not Path(archive).is_file():
    raise SystemExit("Static libgmp.a not found in the Windows OCaml toolchain")
shutil.copyfile(archive, "libgmp.a")
