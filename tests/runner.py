"""Native test process control. Resource limits are for trusted fixtures only."""
import os
from contextlib import nullcontext
import subprocess
import tempfile
import time
from pathlib import Path
from typing import NamedTuple


ROOT = Path(__file__).resolve().parent.parent
EXE_SUFFIX = ".exe" if os.name == "nt" else ""
DEFAULT_COMPILER = ROOT / ("_windows/bin/gocaml.exe" if EXE_SUFFIX else "gocaml")
ENV = dict(os.environ, LC_ALL="C.UTF-8", GOENV="off", GOFLAGS="", GOWORK="off",
           GOTOOLCHAIN="local", CGO_ENABLED="0", GOPROXY="off", GOMAXPROCS="2",
           GOOS="windows" if EXE_SUFFIX else "linux", GOARCH="amd64", GOAMD64="v1")

if os.name == "nt":
    if __package__:
        from . import runner_windows
    else:
        import runner_windows
    GO = runner_windows.configure(ENV)
else:
    import resource
    import select
    import signal
    GO = "go"


class Result(NamedTuple):
    rc: int
    out: bytes
    err: bytes

    def summary(self):
        return f"exit={self.rc} stdout={self.out[:250]!r} stderr={self.err[:500]!r}"


def run(cmd, cwd, *, compiling=False, combined=False, seconds=None, metrics=None,
        extra_env=None, env=ENV):
    timeout = seconds or (60 if compiling else 3)
    mib = 1 << 20
    cap = mib * (128 if compiling else 1)
    if os.name == "nt":
        if cmd[0] in ("go", "go.exe"):
            cmd = [GO, *cmd[1:]]
        return Result(*runner_windows.execute(cmd, cwd, env | (extra_env or {}), compiling,
                                              combined, timeout, metrics))

    def limits():
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        resource.setrlimit(resource.RLIMIT_CPU, (timeout, timeout + 1))
        resource.setrlimit(resource.RLIMIT_FSIZE, (cap, cap))
        memory = mib * (4096 if compiling else 2048)
        resource.setrlimit(resource.RLIMIT_AS, (memory, memory))

    # Start the RSS sampler after exec so it doesn't count the Python worker's
    # inherited heap in a small executable's high-water mark.
    sampler = tempfile.NamedTemporaryFile() if metrics is not None else nullcontext()
    with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr, sampler as rss:
        if metrics is not None:
            cmd = ["/usr/bin/time", "-o", rss.name, "-f", "%M", "--", *cmd]
        start = time.perf_counter_ns()
        with subprocess.Popen(cmd, cwd=cwd, env=env | (extra_env or {}), preexec_fn=limits,
                              start_new_session=True, stdin=subprocess.DEVNULL,
                              stdout=stdout, stderr=stdout if combined else stderr) as p:
            fd = os.pidfd_open(p.pid)
            try:
                ready, _, _ = select.select([fd], [], [], timeout)
            finally:
                os.close(fd)
            if not ready:
                os.killpg(p.pid, signal.SIGKILL)
                p.wait()
                raise TimeoutError(f"{cmd[0]} exceeded {timeout} seconds") from None
            rc = p.wait()
            if metrics is not None:
                metrics.update(ms=(time.perf_counter_ns() - start) / 1e6,
                               rss_KiB=int(rss.read().splitlines()[-1]))
        stdout.seek(0)
        stderr.seek(0)
        out, err = stdout.read(mib), stderr.read(mib)
        if max(len(out), len(err)) >= mib:
            raise OverflowError(f"{cmd[0]} produced at least 1 MiB of output")
        return Result(rc, out, err)


def build(compiler, files, out, level, metrics=None):
    if compiler is None:
        args = ["go", "build"]
    else:
        args = [compiler, level]
    return run([*args, "-o", out, *files], out.parent, compiling=True, metrics=metrics)
