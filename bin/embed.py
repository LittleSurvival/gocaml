"""Embed the native object for executables and LLVM bitcode for standalone assembly."""
import sys
from pathlib import Path


def literal(path):
    return "".join(f"\\x{x:02x}" for x in Path(path).read_bytes())


obj, bitcode, output = sys.argv[1:]
Path(output).write_text(
    f'let object_code = "{literal(obj)}"\nlet bitcode = "{literal(bitcode)}"\n',
    encoding="ascii",
)
