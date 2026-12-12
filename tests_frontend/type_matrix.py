"""Compare Go 1.22 go/types and gocaml acceptance, including an IR check.

Run from the project root with Python 3.10+ and Go 1.22.12.
On Windows, build.cmd test-full prepares the native checker first.
No generated program is executed. Earlier 1.22 releases have integer-range
differences, reported as failures here. See docs/verification/TESTING.md.
"""
from itertools import product
import os
from pathlib import Path
import subprocess

ROOT = Path(__file__).resolve().parents[1]
PACKAGE = ("package p; var n int; var i int32; var s string; var b bool; var u byte; var w uint; "
           "func pair()(int,int){ return 0,0 }; func q(x int, y int) {}; func f(){ %s }")
NUMBERS = ("1", "-1", "256", "1<<63", "1<<64", "'a'", "'a'<<32", "n", "i", "w", "u",
           "1<<n", "'a'<<n", "-1<<n", "1<<63<<n", "1<<62<<n", "1<<u", "^u", "0",
           "int8(-1)", "uint8(1)")


def scalars():
    xs = NUMBERS + ("b", "s", "true", "1==1", "1<n", '"a"', '"ab"[:1]', "s[0]")
    for a, op, b in product(xs, "<< >> < == != / & && + &^ || %".split(), xs):
        yield f"_={a} {op} {b}"
    for func, a, b in product(("min", "max"), xs, xs):
        yield f"_={func}({a},{b})"
    for func, a in product("int uint bool string int8 int32 int64 min max len".split(), xs):
        yield f"_={func}({a})"
    for a, b in product(xs, xs):
        yield f"switch {a} {{case {b}:}}"
        yield f"_=s[{a}:{b}]"
    for dst, bound in product("u _ n w i b s".split(), xs):
        yield f"for {dst} = range {bound} {{}}"


def arrays():
    nums = NUMBERS + ("s[0]", "s[1]", '"a"[0]', "len(s)", 'len("a")', "min(n)",
                      "max(0,n)", "min(1,n,0)", "min(pair())", "cap([1]int{})", "len([1]int{0})")
    values = ("[1]int{1}", "[...]int{1}", "[...]int{}", "[0]bool{}", "[1]int{n}", "[1]byte{0}",
              "[1]int{min(1,n)}", "[1]int{min(n)}", "[1]int{min(pair())}", "[1]int{max(1,n,0)}",
              "[1]int{len(s)}", "[1]byte{s[0]}", "[1]byte{min(s[0],1)}", "[1]int{1/n}",
              "[1]bool{b}", "[1]int{len([1]int{n})}")
    for a, i in product(values, nums):
        yield f"_={a}[{i}]"
    for i in nums:
        yield f"var z [{i}]int; _=z"
        yield f"var z [2]int; z[{i}] += 1"
        yield f"var z [2]int; z[{i}] <<= 1"
    for i, j in product(nums, nums):
        yield f"var z [2]int; z[{i}] = {j}"
    for lhs, func, a in product(("_", "const k"), ("len", "cap"), values):
        yield f"{lhs}={func}({a})"
    for lhs, a in product("n _ n,_ n,n n,u n,b".split(), values):
        yield f"for {lhs} = range {a} {{}}"
    operands = NUMBERS + ("min(n)", "min(pair())")
    for ty, func, a, b in product(("int8", "int32", "uint", "int"), ("min", "max"),
                                   operands, operands):
        yield f"var t {ty}; t = {func}({a},{b}); _=t"


def named():
    # Both aliases and defined types can be used in nested scopes.
    setup = ("type (X int; Y int; Z = X; S string; B bool; T [1]int; V [1]int; W [1]X); "
             "var x X; var y Y; var z Z; var str S; var flag B; var a T; var d V; var g W; "
             "_,_,_,_,_,_,_,_=x,y,z,str,flag,a,d,g; ")
    values = ("1", "true", '"a"', "s", "n", "x", "y", "z", "str", "flag", "a", "d", "g",
              "n<1", "1<<n", "X(1)", "Y(1)", "Z(2)", 'S("ab")', "B(true)",
              "T{1}", "V{1}", "W{1}", "[1]int{1}", "[1]X{1}", "str[:]", "a[0]", "g[0]")
    for x, op, y in product(values, ("+", "==", "<", "&&", "<<"), values):
        yield setup + f"_={x} {op} {y}"
    for dst, x in product("x y z str flag a d g n s b".split(), values):
        yield setup + f"{dst} = {x}"
        yield setup + f"switch {dst} {{ case {x}: }}"
    for typ, x in product("X Y Z B S T V W int string bool".split(), values):
        yield setup + f"_={typ}({x})"
    for x in values:
        yield setup + f"if ({x}) {{}}"
        yield setup + f"switch {{ case {x}: }}"
        yield setup + f"for range ({x}) {{}}"
    yield "type A = A"
    yield "type A A"
    yield "type A [1]A"
    yield "type (A = B; B = A)"
    yield "type A int; {type A = A}"
    yield "type A int; {type A int; var y A; _=y}"
    yield "type A int; var x A; {type A int; var y A=x; _=y}"
    yield "type A int; type B A; var x B; var y A=x; _=y"
    yield "type A int; type B A; var x B; var y A=A(x); _=y"
    yield "type A [0]int; var a A; switch a { case [0]int{}: }"
    yield "type T bool; var x T = 2 < n; if !x {}"
    yield "type T bool; var x T = 2 < n && true; if x {}"
    yield "type T bool; var x T = !(2 < n); if x {}"


def slices():
    # Full slices are grammatical on any operand. Sema must reject a string.
    yield "var a,b,c int; var x = s[a:b:c]; _ = x"
    yield "var x = s[0:1:2]; _ = x"
    bounds = ("-1", "0", "1", "3", "n", "u", "b", "s", "1<<63", "1<<n")
    for low, high in product(bounds, bounds):
        yield f"var v []int; _ = v[{low}:{high}]"
        yield f"_ = make([]byte,{low},{high})"
    for low, high, maximum in product(("", "0", "2", "n"), bounds, bounds):
        yield f"var v []int; _ = v[{low}:{high}:{maximum}]"
    for ty, val in product(("int", "byte", "bool"), ("0", "256", "n", "u", "b", "s", "nil")):
        yield f"var v []{ty}; _ = append(v,{val})"
        yield f"_ = []{ty}{{0:{val}}}"
    for a, b in product(("int", "byte", "bool"), repeat=2):
        setup = f"var x []{a}; var y []{b}; "
        yield setup + "_ = append(x,y...)"
        yield setup + "_ = append(x,y)"
        yield setup + "_ = copy(x,y)"
        yield setup + "_ = x == y"
    yield "type X []int; var v X; _=append(v,1,2)"
    yield "type X []int; var v X; _=make(X,1); clear(v)"
    yield "var v []int; v=nil; _=v==nil"
    yield "var v []int; _=nil!=v"
    yield "var v []int; _=append(v)"
    yield "var v []int; _=append(v,1,v...)"
    yield "var v []int; _=append(v,nil...)"
    yield "var v []int; _=append(v,1,nil...)"
    yield "var v []int; _=copy(v,nil)"
    yield "var v []int; _=copy(nil,v)"
    yield "var v []int; _=clear(v)"
    yield "var v []int; _=v[0]; v[0]++"


def structs():
    setup = ("type P struct{X,Y int; OK bool}; type Q struct{X int; Y int; OK bool}; "
             "type Alias = P; type R struct{OK bool; X,Y int}; "
             "var p P; var q Q; var a Alias; var r R; var t struct{X,Y int; OK bool}; "
             "_,_,_,_,_=p,q,a,r,t; ")
    vals = ("p", "q", "a", "r", "t", "P{}", "Q{}", "Alias{X:1}", "R{}",
            "struct{X,Y int;OK bool}{}", "P{1,2,true}", "P{X:1, Y:2, OK:true}")
    for dst, x in product(("p", "q", "a", "r", "t"), vals):
        yield setup + f"{dst} = {x}"
        yield setup + f"_ = {dst} == {x}"
        yield setup + f"switch {dst} {{case {x}:}}"
    for ty, x in product(("P", "Q", "Alias", "R", "struct{X,Y int;OK bool}"), vals):
        yield setup + f"_ = {ty}({x})"
    for x, fld in product(vals, ("X", "OK", "Missing", "_")):
        yield setup + f"_ = {x}.{fld}"
        yield setup + f"{x}.{fld} = 1"
        yield setup + f"{x}.{fld}++"
    for entry in ("X:1", "Y:3,OK:true", "OK:1", "X:true", "X:0,X:1", "Z:0", "1",
                  "1,2", "1,2,3,4", "1,2,false", "1, Y:2", "X:1,2", "p.X:1", "0:2"):
        yield setup + f"_ = P{{{entry}}}"
    yield setup + "p.X,p.Y = p.Y,p.X"
    yield setup + "p.X,p = p.Y,p"
    yield setup + "p.X += p.Y"
    yield setup + "p.X,p.Y = pair()"
    yield setup + "p.X = len(s)"
    yield "type X struct{a,b int; a int}"
    yield "type X struct{_ int; _ bool}; _=X{1,true}"
    yield "type X struct{_ int}; _=X{_:1}"
    yield "type X struct{A int}; _ = X{A:1}.A"
    yield "type X struct{A int}; _ = X{A:1}.a"
    yield "type X struct{}; _ = X{} == struct{}{}"
    yield "type X struct{p X}"


METHOD_PACKAGE = ("package p; type T int; type A = T; type B T; type R struct { X T }; "
                  "type C = int; var x T; var y A; var z B; var r R; var n int; "
                  "func pair()(int,int){return 1,2}; func xt()(T,int,int){return 0,1,2}; %s")


def methods():
    local = ("T", "A", "B", "R")
    types = (*local, "(T)", "C", "int", "string", "[1]int", "struct{X T}")
    names = ("X", "M", "_", "_foo", "init", "main", "int", "T", "t")
    bodies = ("(){}", "(v int) {}", "(x int) (v T) { return }")
    for ty, method, first, body in product(types, names, ("", "v ", "_ "), bodies):
        yield f"func ({first}{ty}) {method}{body}"
    receivers = ("x", "y", "z", "r", "x+y", "(x)", "(T)", "(A)", *local,
                 "R{}", "R{}.X", "[1]T{}[0]", "T(1)", "A(1)")
    arguments = ("", "1", "1,2", "x,2", "r,2", "r,1,2", "x,1,2", "1,2,3", "pair()", "xt()")
    for ty, recv, name, args in product(local, receivers, ("M", "m", "X"), arguments):
        yield (f"func (v {ty}) M(i,j int) int {{return i + j}}; "
               f"func f(){{ _=({recv}).{name}({args}) }}")
    for ty, other, name in product(local, local, ("M", "_", "X")):
        yield f"func ({ty}) {name}(){{}}; func ({other}) {name}(){{}}"


def run(command, source, env):
    result = subprocess.run(command, cwd=ROOT, input=source.encode("utf-8"), env=env,
                            check=True, stdout=subprocess.PIPE, timeout=120)
    return result.stdout.decode("utf-8").splitlines()


def compare(cases, package, go_tool, checker, env):
    source = "".join(package % case + "\n" for case in cases)
    ref = run([go_tool, "run", "tests_frontend/types_ref.go"], source, env)
    actual = run(checker, source, env)
    accepted = rejected = unsupported = conflicts = failures = 0
    for case, go, ocaml in zip(cases, ref, actual, strict=True):
        if go == ocaml == "ok":
            accepted += 1
        elif go.startswith('"') and ": error: " in ocaml:
            rejected += 1
        elif go == "ok:large-array" and ": error: array exceeds limit of 4096 elements" in ocaml:
            unsupported += 1
            print("UNSUPPORTED", case, ocaml)
        elif go == "ok:noninteger-shift" and ": error: shift requires integer operands" in ocaml:
            conflicts += 1
            if conflicts == 1:
                print("GO/TYPES CONFLICT (typed noninteger shift count)", case, ocaml)
        else:
            if failures < 20:
                print("FAIL", package % case, "\n  go/types", go, "\n  gocaml", ocaml)
            failures += 1
    print(f"type checks={len(cases)} accepted={accepted} rejected={rejected} "
          f"unsupported={unsupported} reference_conflicts={conflicts} failures={failures}")
    if failures:
        raise SystemExit(1)


def matrix(go, checker, env):
    compare([*scalars(), *arrays(), *named(), *slices(), *structs()], PACKAGE, go, checker, env)
    compare(list(methods()), METHOD_PACKAGE, go, checker, env)


if __name__ == "__main__":
    if os.name == "nt":
        from windows import TOOLS, native_tools

        go, env = native_tools()
        matrix(go, [TOOLS / "type_check.exe"], env)
    else:
        subprocess.run(["go", "version"], check=True)
        matrix("go", ["dune", "exec", "tests_frontend/type_check.exe"], None)
