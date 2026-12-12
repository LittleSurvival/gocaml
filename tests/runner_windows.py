"""Windows x64 test jobs. Apply limits only to subprocesses started here."""
import ctypes as c
from ctypes.wintypes import DWORD, HANDLE
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def locate_go(env):
    if "GO122" in env:
        return Path(env["GO122"]) / "go.exe"
    cache = Path(env.get("GOCAML_TOOLCHAINS", Path(env["LOCALAPPDATA"]) / "gocaml/toolchains"))
    candidates = [cache / "go/bin/go.exe", Path.home() / "sdk/go1.22.12/bin/go.exe"]
    if found := shutil.which("go.exe", path=env["PATH"]):
        candidates.append(Path(found))
    return next((p for p in candidates if p.is_file()), candidates[0])


def configure(env):
    # Resolve the reference tool separately. Neither gocaml nor its programs
    # should see the Go toolchain in the test PATH.
    go = locate_go(env)
    for key in ("GO122", "GOROOT", "GOEXPERIMENT", "GO111MODULE"):
        env.pop(key, None)
    if "GOCAML_STDLIB" in env:
        env["GOCAML_STDLIB"] = str(Path(env["GOCAML_STDLIB"]).resolve())
    paths = [Path(tool).parent for name in ("opt", "llc", "clang", "ld.lld", "gcc")
             if (tool := shutil.which(name + ".exe"))]
    cache = Path(env.get("GOCAML_TOOLCHAINS", Path(env["LOCALAPPDATA"]) / "gocaml/toolchains"))
    for base in (cache, Path(env["PROGRAMFILES"]) / "gocaml/toolchains"):
        tools = base / "winlibs/mingw64/bin"
        if (tools / "opt.exe").is_file():
            paths.insert(0, tools)
            break
    paths.append(Path(env["SYSTEMROOT"]) / "System32")
    env["PATH"] = os.pathsep.join(map(str, dict.fromkeys(paths)))
    if shutil.which("go", path=env["PATH"]):
        raise RuntimeError("Go found inside a native tool directory")
    env.setdefault("GOCACHE", str(Path(env["LOCALAPPDATA"]) / "go-build"))
    return go.resolve()


# WinNT.h JOBOBJECT_EXTENDED_LIMIT_INFORMATION and Psapi.h PROCESS_MEMORY_COUNTERS.
class JobLimits(c.Structure):
    _fields_ = [
        ("process_time", c.c_int64), ("job_time", c.c_int64), ("flags", DWORD),
        ("minimum_ws", c.c_size_t), ("maximum_ws", c.c_size_t), ("active", DWORD),
        ("affinity", c.c_size_t), ("priority", DWORD), ("scheduling", DWORD),
        ("io_counters", c.c_uint64 * 6), ("process_memory", c.c_size_t),
        ("job_memory", c.c_size_t), ("peak_process", c.c_size_t), ("peak_job", c.c_size_t),
    ]


class MemoryCounters(c.Structure):
    _fields_ = [("size", DWORD), ("faults", DWORD), ("peak_ws", c.c_size_t),
                ("remaining", c.c_size_t * 7)]


kernel = c.WinDLL("kernel32", use_last_error=True)
kernel.CreateJobObjectW.restype = HANDLE
psapi = c.WinDLL("psapi", use_last_error=True)


def check(ok):
    if not ok:
        raise c.WinError(c.get_last_error())


def execute(cmd, cwd, env, compiling, combined, timeout, metrics):
    mib = 1 << 20
    limits = JobLimits()
    limits.flags = 0x2000 | 0x100  # KILL_ON_JOB_CLOSE | PROCESS_MEMORY
    limits.process_memory = mib * (4096 if compiling else 2048)
    with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
        job = HANDLE(kernel.CreateJobObjectW(None, None))
        check(job)
        try:
            check(kernel.SetInformationJobObject(job, 9, c.byref(limits), c.sizeof(limits)))
            start = time.perf_counter_ns()
            with subprocess.Popen(cmd, cwd=cwd, env=env, stdin=subprocess.DEVNULL,
                                  stdout=stdout, stderr=stdout if combined else stderr) as p:
                # Match the Linux runner's post-spawn execution limit. Keep
                # process creation in the wall time used for benchmarking.
                deadline = time.perf_counter() + timeout
                # CPython retains this owned process handle after exit. No PID
                # lookup or access to an unrelated process is necessary.
                child = HANDLE(int(p._handle))
                if not kernel.AssignProcessToJobObject(job, child) and p.poll() is None:
                    error = c.WinError(c.get_last_error())
                    p.kill()
                    raise error
                while p.poll() is None:
                    left = deadline - time.perf_counter()
                    if left <= 0:
                        check(kernel.TerminateJobObject(job, 1))
                        raise TimeoutError(f"{cmd[0]} exceeded {timeout} seconds")
                    try:
                        p.wait(timeout=min(left, 0.05))
                    except subprocess.TimeoutExpired:
                        if any(os.fstat(f.fileno()).st_size >= mib for f in (stdout, stderr)):
                            check(kernel.TerminateJobObject(job, 1))
                            raise OverflowError(f"{cmd[0]} produced at least 1 MiB of output")
                if metrics is not None:
                    elapsed = (time.perf_counter_ns() - start) / 1e6
                    counters = MemoryCounters()
                    check(psapi.GetProcessMemoryInfo(child, c.byref(counters), c.sizeof(counters)))
                    metrics.update(ms=elapsed, rss_KiB=counters.peak_ws // 1024)
        finally:
            kernel.CloseHandle(job)
        stdout.seek(0)
        stderr.seek(0)
        out, err = stdout.read(mib), stderr.read(mib)
        if max(len(out), len(err)) >= mib:
            raise OverflowError(f"{cmd[0]} produced at least 1 MiB of output")
        return p.returncode, out, err
