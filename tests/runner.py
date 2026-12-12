"""Linux test process control. Only run trusted fixtures; rlimits aren't a sandbox."""
import os
import resource
import select
import signal
import subprocess
import tempfile
import time
from pathlib import Path
from typing import NamedTuple


ROOT = Path(__file__).resolve().parent.parent
ENV = dict(os.environ, LC_ALL="C.UTF-8", GOENV="off", GOFLAGS="", GOWORK="off",
           GOTOOLCHAIN="local", CGO_ENABLED="0", GOPROXY="off", GOMAXPROCS="2",
           GOOS="linux", GOARCH="amd64", GOAMD64="v1")


class Result(NamedTuple):
    rc: int
    out: bytes
    err: bytes

    def summary(self):
        return f"exit={self.rc} stdout={self.out[:250]!r} stderr={self.err[:500]!r}"


def run(cmd, cwd, *, compiling=False, combined=False, seconds=None, metrics=None):
    timeout = seconds or (60 if compiling else 3)
    mib = 1 << 20
    cap = mib * (128 if compiling else 1)

    def limits():
        resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
        resource.setrlimit(resource.RLIMIT_CPU, (timeout, timeout + 1))
        resource.setrlimit(resource.RLIMIT_FSIZE, (cap, cap))
        memory = mib * (4096 if compiling else 2048)
        resource.setrlimit(resource.RLIMIT_AS, (memory, memory))

    with tempfile.TemporaryFile() as stdout, tempfile.TemporaryFile() as stderr:
        start = time.perf_counter_ns()
        with subprocess.Popen(cmd, cwd=cwd, env=ENV, preexec_fn=limits,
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
            _, status, usage = os.wait4(p.pid, 0)
            rc = p.returncode = os.waitstatus_to_exitcode(status)
            if metrics is not None:
                metrics.update(ms=(time.perf_counter_ns() - start) / 1e6, rss_KiB=usage.ru_maxrss)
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
