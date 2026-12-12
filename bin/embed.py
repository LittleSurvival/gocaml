"""Embed a relocatable runtime so the executable can be moved on its own."""
import sys
from pathlib import Path

data = Path(sys.argv[1]).read_bytes()
literal = "".join(f"\\x{x:02x}" for x in data)
Path(sys.argv[2]).write_text(f'let object_code = "{literal}"\n', encoding="ascii")
