"""Coverage-guided mutation of the OCaml compiler, without executing mutant programs."""
import argparse
from contextlib import contextmanager
import ctypes
import hashlib
import os
from pathlib import Path
import random
import re
from tempfile import TemporaryDirectory

from runner import build, run
from verify import DIAG, HERE, examples


MAP_SIZE = 65536  # OCaml 4.14 runtime/afl.c
MARK = bytes([0]) + bytes([1]) * 255


@contextmanager
def coverage_map():
    libc = ctypes.CDLL(None, use_errno=True)
    libc.shmat.restype = ctypes.c_void_p
    shm_id = libc.shmget(0, MAP_SIZE, 0o600)
    if shm_id == -1:
        raise OSError(ctypes.get_errno(), "shmget failed")
    addr = libc.shmat(shm_id, None, 0)
    # Linux keeps the segment until the last attached process exits.
    if libc.shmctl(shm_id, 0, None) == -1:
        raise OSError(ctypes.get_errno(), "shmctl(IPC_RMID) failed")
    if addr == ctypes.c_void_p(-1).value:
        raise OSError(ctypes.get_errno(), "shmat failed")
    try:
        yield shm_id, addr
    finally:
        libc.shmdt(ctypes.c_void_p(addr))


def mutate(data, rng):
    tokens = list(re.finditer(rb"\w+|[^\s]", data))
    if not tokens:
        return b"package main"
    start, end = rng.choice(tokens).span()
    token = rng.choice(tokens).group()
    alternatives = [b"", token, token * 2, b"\n", b"/*\n*/", b"_", b"iota", b":=",
                    b"0xff", b"1 << 63", b"0b_1", b"(", b")", b"\x00", b"\xff",
                    b"continue", b"==", b"++", b"&^", b"return", b'"\\xff"']
    action = rng.randrange(3)
    if action == 0:
        index = rng.randrange(len(data))
        return data[:index] + bytes([data[index] ^ (1 << rng.randrange(8))]) + data[index+1:]
    if action == 1:
        end = start
    return (data[:start] + rng.choice(alternatives) + data[end:])[:8192]


def substitute(data, rng):
    """Bias some trials toward syntactically intact expressions."""
    choices = [
        (rb"\b[0-9]+\b", [b"0", b"1", b"31", b"64", b"255", b"256", b"9223372036854775808"]),
        (rb"\b(?:true|false)\b", [b"true", b"false"]),
        (rb"\b(?:int|uint|byte|rune|u?int(?:8|16|32|64))\b", [b"int", b"int8", b"uint16", b"byte", b"int64"]),
        (rb"==|!=|<=|>=", [b"==", b"!=", b"<=", b">="]),
        (rb"&&|\|\|", [b"&&", b"||"]),
        (rb"<<|>>", [b"<<", b">>"]),
        (rb"\b(?:len|cap)\b", [b"len", b"cap"]),
    ]
    rng.shuffle(choices)
    for pattern, replacements in choices:
        matches = list(re.finditer(pattern, data))
        if matches:
            token = rng.choice(matches)
            replacement = rng.choice([r for r in replacements if r != token.group()])
            return data[:token.start()] + replacement + data[token.end():]
    return mutate(data, rng)


def test(compiler, data, work, coverage):
    path = work / "mutation.go"
    ir = work / "mutation.ll"
    ir.unlink(missing_ok=True)
    path.write_bytes(data)
    shm_id, addr = coverage
    ctypes.memset(addr, 0, MAP_SIZE)
    result = run([compiler, "--emit-llvm", "-o", ir, path], work,
                 seconds=3, compiling=True, extra_env={"__AFL_SHM_ID": str(shm_id)})
    if result.rc:
        if result.rc < 0 or ir.exists() or not DIAG.search(result.err):
            raise RuntimeError(f"unhandled rejection {result.summary()}")
    else:
        if not ir.is_file():
            raise RuntimeError("successful emission produced no IR")
        verified = run(["opt", "-passes=verify", "-disable-output", ir], work, compiling=True)
        if verified.rc:
            raise RuntimeError(f"invalid IR {verified.summary()}")
        optimized = work / "optimized.ll"
        optimized.unlink(missing_ok=True)
        opt = run([compiler, "-O2", "--emit-llvm", "-o", optimized, path], work,
                  seconds=5, compiling=True, extra_env={"__AFL_SHM_ID": str(shm_id)})
        if opt.rc or not optimized.is_file():
            raise RuntimeError(f"optimized emission failed {opt.summary()}")
        verified = run(["opt", "-passes=verify", "-disable-output", optimized], work, compiling=True)
        if verified.rc:
            raise RuntimeError(f"invalid optimized IR {verified.summary()}")
        reference = build(None, [path], work / "oracle", None)
        if reference.rc:
            raise RuntimeError(f"gocaml emitted IR but Go rejected input {reference.summary()}")
    # Index zero is set by the runtime on startup, even without instrumentation.
    marked = ctypes.string_at(addr + 1, MAP_SIZE - 1).translate(MARK)
    return int.from_bytes(marked, "little"), result.rc == 0


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--compiler", type=Path, required=True, help="OCaml -afl-instrument native binary")
    parser.add_argument("--trials", type=int, default=128)
    parser.add_argument("--seed", type=int, default=1729)
    parser.add_argument("--deep", action="store_true", help="add aggregate fixtures and token substitution")
    args = parser.parse_args()
    compiler = args.compiler.resolve()
    if args.trials < 1 or not os.access(compiler, os.X_OK):
        parser.error("need a positive trial count and an executable compiler")

    rng = random.Random(args.seed)
    suites = ["core", "semantic", "challenge"]
    if args.deep:
        suites.extend(["named", "range", "slices", "structs", "methods"])
    seeds = [next(iter(case.sources.values()))
             for suite in suites
             for case in examples(suite) if len(case.sources) == 1]
    corpus, emitted = [], []
    seen = accepted = 0
    with TemporaryDirectory(prefix="gocaml-mutate-") as td, coverage_map() as coverage:
        for i in range(len(seeds) + args.trials):
            seed = i < len(seeds)
            if seed:
                data = seeds[i]
            elif args.deep and emitted and (i - len(seeds)) % 5 == 0:
                data = substitute(rng.choice(emitted), rng)
            else:
                data = mutate(rng.choice(corpus), rng)
            try:
                hits, ok = test(compiler, data, Path(td), coverage)
            except (RuntimeError, TimeoutError, OverflowError) as failure:
                target = HERE / "failures" / hashlib.sha256(data).hexdigest()[:16]
                target.mkdir(exist_ok=True, parents=True)
                (target / "mutation.go").write_bytes(data)
                (target / "failure.txt").write_text(f"seed {args.seed} step {i}\n{failure}\n", encoding="utf8")
                raise SystemExit(f"FAIL {target}: {failure}") from failure
            if not hits:
                parser.error("no coverage recorded, rebuild with ocamlopt -afl-instrument")
            if hits & ~seen:
                corpus.append(data)
                if ok:
                    emitted.append(data)
                seen |= hits
            if not seed:
                accepted += ok
            if i == len(seeds) - 1:
                print(f"seeds={len(seeds)} initial bitmap slots={seen.bit_count()}")
    print(f"seed={args.seed} mutations={args.trials} emitted={accepted} "
          f"rejected={args.trials - accepted} corpus={len(corpus)} bitmap slots={seen.bit_count()}")


if __name__ == "__main__":
    main()
