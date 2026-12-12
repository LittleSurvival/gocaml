"""Windows installation. Explicit prefixes never touch the registry."""
import ctypes
from contextlib import contextmanager
import errno
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
from uuid import uuid4
import winreg

MARKER = ".gocaml-install.json"


@contextmanager
def staging(parent):
    # Moves on NTFS keep the source ACL. Python 3.13+ makes TemporaryDirectory
    # private, which would prevent other accounts from using a shared install.
    # Inherit the installation root's ACL, without granting any new access.
    stage = parent / (".install-" + uuid4().hex)
    stage.mkdir()
    try:
        yield stage
    finally:
        if stage.resolve().parent != parent.resolve():
            raise RuntimeError(f"Unexpected staging path: {stage}")
        shutil.rmtree(stage)


def path_key(path):
    return os.path.normcase(os.path.normpath(os.path.expandvars(path.strip().strip('"'))))


def edit_path(value, directory, remove):
    """Preserve unrelated entries, registry expansion tokens and their spelling."""
    parts = value.split(";") if value else []
    for i, item in enumerate(parts):
        if path_key(item) == path_key(directory):
            if remove:
                del parts[i]
            return ";".join(parts)
    if remove:
        return value
    return ";".join([*parts, directory])


def change_path(directory, system, remove):
    root, key = (winreg.HKEY_LOCAL_MACHINE,
                 r"SYSTEM\CurrentControlSet\Control\Session Manager\Environment") if system else (
                     winreg.HKEY_CURRENT_USER, "Environment")
    with winreg.OpenKey(root, key, 0, winreg.KEY_QUERY_VALUE | winreg.KEY_SET_VALUE) as env:
        try:
            value, kind = winreg.QueryValueEx(env, "Path")
        except FileNotFoundError:
            value, kind = "", winreg.REG_EXPAND_SZ
        if kind not in (winreg.REG_SZ, winreg.REG_EXPAND_SZ):
            raise RuntimeError("Unexpected registry type for PATH")
        updated = edit_path(value, directory, remove)
        if updated == value:
            return False
        winreg.SetValueEx(env, "Path", 0, kind, updated)
    # Existing terminals keep their environment. Notify the desktop so new
    # processes inherit the new PATH without a logoff.
    ctypes.windll.user32.SendMessageTimeoutW(0xFFFF, 0x001A, 0, "Environment", 2, 2000, None)
    return True


def check_path(path):
    try:
        tag = getattr(path.lstat(), "st_reparse_tag", 0)
    except FileNotFoundError:
        return
    if tag in (stat.IO_REPARSE_TAG_SYMLINK, stat.IO_REPARSE_TAG_MOUNT_POINT):
        raise RuntimeError(f"Refusing to follow a symlink or junction at {path}")


def digest(path):
    result = hashlib.sha256()
    with path.open("rb") as src:
        for block in iter(lambda: src.read(1024 * 1024), b""):
            result.update(block)
    return result.hexdigest()


def manage(build, sdk, prefix, system, remove):
    custom = prefix is not None
    if not custom:
        root = Path(os.environ["ProgramFiles"]) if system else Path(os.environ["LOCALAPPDATA"]) / "Programs"
        prefix = root / "gocaml"
    prefix = prefix.absolute()
    binary = prefix / "bin"
    if not custom and ";" in str(binary):
        raise RuntimeError("Cannot add a directory containing ';' to PATH. Use --prefix instead.")
    files = ["gocaml.exe", *("_stdlib/" + name for name in sdk)]
    marker = binary / MARKER
    for path in (prefix, binary, binary / "_stdlib", marker, *(binary / name for name in files)):
        check_path(path)
    if prefix.resolve().is_relative_to(build.parent.resolve()):
        raise RuntimeError("Installation prefix must be separate from the build directory")
    registered = False
    scope = "prefix" if custom else "system" if system else "user"
    if marker.exists():
        info = json.loads(marker.read_text(encoding="utf-8"))
        if (not isinstance(info, dict) or info.get("format") != "gocaml-windows-v1"
                or not isinstance(info.get("sha256"), dict) or set(info["sha256"]) != set(files)
                or info.get("scope") != scope):
            raise RuntimeError(f"Incompatible installation at {binary}. Use the original install scope.")
        for name in [*files, MARKER]:
            path = binary / name
            if not path.exists():
                continue
            # Windows may allow renaming a running executable but refuse
            # to delete its backup. Check write access before any rename.
            with path.open("r+b"):
                pass
            if name != MARKER and digest(path) != info["sha256"][name]:
                raise RuntimeError(f"Modified file at {path}. Move it aside before proceeding.")
        registered = info.get("added_path") is True
    else:
        for name in files:
            if (binary / name).exists():
                raise RuntimeError(f"Unmanaged file at {binary / name}")
        if remove:
            return

    if not remove:
        for name in files:
            if not (build / name).is_file():
                raise RuntimeError(f"Missing {build / name}. Run build.cmd first.")
        (binary / "_stdlib").mkdir(parents=True, exist_ok=True)

    # Prepare the complete replacement before moving any installed files.
    # Only touch the named payload, retaining all unrelated files.
    with staging(prefix) as stage:
        backup = stage / "old"
        (backup / "_stdlib").mkdir(parents=True)
        if not remove:
            (stage / "_stdlib").mkdir()
            for name in files:
                shutil.copyfile(build / name, stage / name)
            info = dict(format="gocaml-windows-v1", scope=scope,
                        sha256={name: digest(stage / name) for name in files}, added_path=registered)
        saved, published = [], []
        path_changed = False
        try:
            for name in [*files, MARKER]:
                if (binary / name).exists():
                    (binary / name).replace(backup / name)
                    saved.append(name)
            if not remove:
                for name in files:
                    (stage / name).replace(binary / name)
                    published.append(name)
            if not custom and (not remove or registered):
                path_changed = change_path(str(binary), system, remove)
            if not remove:
                info["added_path"] |= path_changed
                (stage / MARKER).write_text(json.dumps(info, indent=2) + "\n", encoding="utf-8")
                (stage / MARKER).replace(marker)
        except BaseException:
            for name in published:
                (binary / name).unlink()
            for name in saved:
                (backup / name).replace(binary / name)
            if path_changed:
                change_path(str(binary), system, not remove)
            raise
    if remove:
        for path in (binary / "_stdlib", binary, *([] if custom else [prefix])):
            try:
                path.rmdir()
            except OSError as error:
                if error.errno not in (errno.ENOENT, errno.ENOTEMPTY, errno.EEXIST):
                    raise
    print("Removed" if remove else "Installed", binary / "gocaml.exe")
    if path_changed:
        print("PATH updated. Reopen your terminal for the change to take effect.")
