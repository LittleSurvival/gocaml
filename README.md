<div align="center">

<img src="docs/assets/logo.svg" alt="gocaml logo" width="120" height="120">

<p><b>English</b> | <a href="docs/i18n/README.zh-TW.md">繁體中文</a></p>

<h1>gocaml</h1>

<p><b>An ahead-of-time Go 1.22 compiler written in OCaml, producing native x86-64 executables for Windows and Linux</b></p>

<p>
    <a href="https://github.com/LittleSurvival/gocaml/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LittleSurvival/gocaml/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
    <img src="https://img.shields.io/badge/Go-1.22-00ADD8?style=flat-square&logo=go&logoColor=white" alt="Go 1.22">
    <img src="https://img.shields.io/badge/OCaml-4.14%20%7C%205.3-EC6813?style=flat-square&logo=ocaml&logoColor=white" alt="OCaml 4.14 and 5.3">
    <img src="https://img.shields.io/badge/LLVM-18%20%7C%2019-262D3A?style=flat-square&logo=llvm&logoColor=white" alt="LLVM 18 and 19">
    <img src="https://img.shields.io/badge/platform-linux%2Famd64-FCC624?style=flat-square&logo=linux&logoColor=black" alt="linux/amd64">
    <img src="https://img.shields.io/badge/platform-windows%2Famd64-0078D4?style=flat-square" alt="windows/amd64">
    <img src="https://img.shields.io/badge/status-experimental-orange?style=flat-square" alt="status: experimental">
    <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License"></a>
</p>

<p>
    <a href="#-quick-start">Quick start</a> •
    <a href="docs/INSTALL.md">Install</a> •
    <a href="#-language-support">Language support</a> •
    <a href="#-compiler-pipeline">Pipeline</a> •
    <a href="#-usage">Usage</a> •
    <a href="#-testing">Testing</a> •
    <a href="docs/README.md">Docs</a>
</p>

</div>

---

The lexer, parser, type checker, constant evaluator, IR, and LLVM IR generator are all implemented in this repository. LLVM generates machine code for the host. The linker produces PE32+ executables on Windows and ELF executables on Linux.

> [!WARNING]
> gocaml is under active development. It does not yet implement the full Go specification and is not ready for production use. See [Language support](#-language-support) and [Known issues](docs/design/KNOWN_ISSUES.md) for the current scope.

## ✨ Highlights

- 🧩 **Self-built front end**: hand-written lexer and parser, full scope and type checking, and arbitrary-precision constant evaluation with Zarith.
- 🔍 **Verified IR**: a typed, structured IR is checked by `Verify` for storage, calls, and control flow before any LLVM IR is emitted.
- ⚡ **LLVM back end**: -O0 and -O2, with output as LLVM IR, assembly, object files, or executables.
- 📦 **Standard library SDK**: a prebuilt SDK can import every public standard library package on this platform, reached through a typed native bridge.
- 🧪 **Differential testing**: Go 1.22.12 is the reference implementation for stdout, stderr, and exit status, backed by fuzzing and mutation testing.
- 📥 **Relocatable install**: per-user or system-wide installs that need neither Go, OCaml, nor the source tree afterwards.
- 🚫 **No fake support**: unsupported syntax or semantics produce a positioned diagnostic and a non-zero exit, never a partial artifact.

## 🚀 Quick start

### Windows x64

With Git for Windows and 64-bit Python 3.10 or later on PATH, run these commands in PowerShell from the repository root. The first command prepares a private build toolchain. The second builds the compiler and SDK, then installs them for your account.

```powershell
.\build.cmd setup
.\build.cmd install
```

Open a new terminal in the project directory to compile the example. The installed command works from any directory.

```powershell
gocaml --version
gocaml -O2 -o words.exe .\examples\stdlib.go
.\words.exe
```

For a local build without installation, use `.\build.cmd` and run `.\_windows\bin\gocaml.exe`. The native Windows compiler and its output run without WSL.

### Linux x86-64

Run the following commands on Ubuntu 24.04, including WSL Ubuntu for Linux targets.

```sh
# 1. Install build dependencies
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make curl ca-certificates

# 2. Build the compiler and standard library SDK, then install to /usr/local
make -j2 install-system

# 3. Check the install and compile an example
gocaml --version
gocaml -O2 -o /tmp/words examples/stdlib.go
/tmp/words
```

> [!NOTE]
> Building the standard library SDK requires Linux [Go 1.22.12](docs/verification/TESTING.md). The Makefile prefers `~/sdk/go1.22.12/bin`. Once installed, compiling Go programs only needs LLVM 18 `opt`, `llc`, `clang`, and the system linker.

[`examples/stdlib.go`](examples/stdlib.go) counts mixed Chinese and English words, sorts them, encodes the result as JSON, and hashes it with SHA-256:

<table>
<tr>
<th>Source</th>
<th>Output</th>
</tr>
<tr>
<td>

```go
counts := make(map[string]int)
keys := []string{}
for _, word := range strings.Fields("Go OCaml 台灣 Go 台灣 Go") {
    n, found := counts[word]
    if !found {
        keys = append(keys, word)
    }
    counts[word] = n + 1
}
slices.Sort(keys)
data, err := json.Marshal(counts)
if err != nil {
    panic(err.Error())
}
digest := sha256.Sum256(data)
fmt.Printf("%s\n%s\nsha256=%s\n", strings.Join(keys, ", "),
    string(data), hex.EncodeToString(digest[:]))
```

</td>
<td>

```text
Go, OCaml, 台灣
{"Go":3,"OCaml":1,"台灣":2}
sha256=0f9037d198da83aae7fdec7c15d72cbe
       69f068f495bdf249b4c8ad919b2c7898
```

</td>
</tr>
</table>

> [!NOTE]
> The hash is printed on a single line; it is wrapped here for layout.

## 🧭 Goals and non-goals

| 🎯 Goals | 🙅 Non-goals |
| --- | --- |
| Implement the complete language per the [Go 1.22 specification](https://github.com/golang/go/blob/go1.22.0/doc/go_spec.html), with Go 1.22.12 as the reference | Linking with Go objects produced by gc. The C boundary uses Microsoft x64 on Windows and System V AMD64 on Linux |
| Cover the standard library as listed by `go list std` for Go 1.22.12 on linux/amd64 and windows/amd64 with `CGO_ENABLED=0` | Self-hosting. The compiler is written in OCaml |
| Match the reference stdout, stderr, and exit status at both -O0 and -O2 | |

> [!IMPORTANT]
> The official Go 1.22.12 toolchain is used for exactly two things: compiling the pinned standard library and bridge into `_stdlib/` while building the SDK, and serving as the reference implementation in differential tests. User source files and compiler options are never passed to the official Go compiler.

## 📊 Language support

✅ Supported　🚧 Partial　❌ Not yet

| Area | Feature | Status |
| --- | --- | :---: |
| **Types** | Integers, booleans, strings, defined types | ✅ |
| | Floating point | 🚧 |
| | Arrays, slices, maps, structs | 🚧 |
| | Complex numbers | 🚧 |
| | Generics, user-defined interfaces, type assertions, general pointers | ❌ |
| **Functions** | Multiple results, recursion, method expressions | ✅ |
| | Methods (value receivers only) | 🚧 |
| | Function literals (no captured outer variables) | 🚧 |
| | Capturing closures, variadic declarations, defer, recover | ❌ |
| **Control flow** | if, for, range, switch, labeled break/continue | ✅ |
| | goto, select | ❌ |
| **Concurrency** | goroutines, channels | ❌ |
| **Packages** | Multi-file main package, source dependencies via `--package` | ✅ |
| | Importing every public standard library package from the prebuilt SDK | 🚧 |
| | go.mod loading, automatic file selection, build tag filtering | ❌ |
| **Platform** | Windows x64 and Linux x86-64 | ✅ |
| | Other operating systems and architectures, debug info, incremental builds | ❌ |

The [standard library SDK](docs/stdlib/README.md) supports importing all 162 public packages on both targets. The language subset limits which APIs can be called. See the [Windows results](docs/stdlib/PACKAGES.windows.md), [Linux results](docs/stdlib/PACKAGES.md), and [known issues](docs/design/KNOWN_ISSUES.md).

## 🔀 Compiler pipeline

```mermaid
flowchart LR
    src["Go source"] --> parse["Lexer / Parser"]
    parse -->|AST| sema["Sema<br/>scopes · types · constants"]
    sema -->|typed IR| erase["Erase / Verify"]
    erase -->|machine repr| llvm["Llvm"]
    llvm -->|LLVM IR| opt["opt / llc"]
    opt -->|object| link["clang link"]
    rt["runtime.c"] --> link
    sdk["_stdlib/"] --> link
    link --> bin["PE32+ or ELF executable"]
```

| Stage | Modules | Responsibility |
| --- | --- | --- |
| Parsing | `Lexer`, `Parser` | Turn UTF-8 source into an AST, recovering at statement and declaration boundaries and reporting up to 10 errors |
| Semantic analysis | `Sema`, `Scope`, `Expression`, `Statement`, `Term` | Build scopes, check types, evaluate constants, and lower to a typed structured IR |
| Type erasure | `Erase`, `Verify` | Lower to a machine representation while preserving evaluation order and side effects, then verify IR invariants |
| Code generation | `Llvm` | Emit textual LLVM IR |
| Optimization and linking | `opt`, `llc`, `clang` | Verify the IR, run the O2 pipeline, emit an object file, and link the runtime and SDK |

Native values use single-threaded reference counting; standard library objects are managed by the Go runtime. See [Architecture and memory management](docs/design/ARCHITECTURE.md) and [Design decisions](docs/design/DECISIONS.md).

## 📥 Installation

| Scope | Install or update | Uninstall | Command path |
| --- | --- | --- | --- |
| Windows, current user | `.\build.cmd install` | `.\build.cmd uninstall` | `%LOCALAPPDATA%\Programs\gocaml\bin\gocaml.exe` |
| Windows, all users | `.\build.cmd install-system` | `.\build.cmd uninstall-system` | `%ProgramFiles%\gocaml\bin\gocaml.exe` |
| Linux, all users | `make install-system` | `make uninstall-system` | `/usr/local/bin/gocaml` |
| Linux, current user | `make install` | `make uninstall` | `~/.local/bin/gocaml` |

Windows installs update PATH. For all users, provide WinLibs on the system PATH or run `.\build.cmd setup-system` in an elevated terminal. See the [installation guide](docs/INSTALL.md) for separate build and administrator steps.

On Linux, a system install builds as the current user and only uses `sudo` to write or remove system files. If a per-user install is not found, add `export PATH="$HOME/.local/bin:$PATH"` to `~/.profile`.

<details>
<summary><b>Optional Linux output through WSL</b></summary>

Run `make install-system` inside WSL first, then use this separate PowerShell function. Replace `Ubuntu` if your distribution has a different name.

```powershell
function gocaml-linux { wsl.exe -d Ubuntu --exec /usr/local/bin/gocaml @args }
gocaml-linux -O2 -o hello main.go
wsl.exe -d Ubuntu --exec ./hello
```

Use relative paths with forward slashes. The output is a Linux x86-64 executable and must run under Linux or WSL.

</details>

<details>
<summary><b>Custom prefix and packaging</b></summary>

```sh
make install PREFIX="$HOME/tools"
make uninstall PREFIX="$HOME/tools"

make install PREFIX=/usr DESTDIR="$PWD/pkg"
```

`PREFIX` and a non-empty `DESTDIR` must be absolute paths. The installed `bin/gocaml` is a relative link to `lib/gocaml/gocaml`, and the SDK lives in `lib/gocaml/_stdlib/`. Move `bin` and `lib` together and the compiler finds the SDK from its real location.

</details>

See [Installation and removal](docs/INSTALL.md) for details.

## 🔧 Building from source

| Dependency | Purpose |
| --- | --- |
| Windows x64, Git for Windows, Python 3.10+ | Run `.\build.cmd setup` for OCaml 5.3, Dune, Zarith, Uucp, LLVM 19, MinGW-w64 and Windows Go 1.22.12 |
| Ubuntu 24.04 (including WSL) | Linux build and run environment |
| OCaml 4.14, dune, findlib, Zarith, Uucp | Building the Linux compiler |
| LLVM 18 (opt, llc), clang, gcc, libc6-dev | Linux code generation and linking |
| Go 1.22.12 (native amd64) | Building the standard library SDK and running reference tests only |
| Python 3, make, time | Linux tests and benchmarks |

See [Testing](docs/verification/TESTING.md) for how to install Go. The Makefile prefers `~/sdk/go1.22.12/bin`.

| Target | Description |
| --- | --- |
| `.\build.cmd` | Build the Windows compiler and its SDK under `_windows\bin`. Supports `core`, `stdlib`, `install`, `install-system` and `clean` |
| `make` | Build the compiler `./gocaml` and the standard library SDK `_stdlib/` |
| `make core` | Build only the compiler, without Go; the standard library cannot be imported |
| `make stdlib` | Build only the standard library SDK |
| `make install` / `make install-system` | Build and install; see [Installation](#-installation) |
| `make clean` | Remove build artifacts from the source tree; installed files are untouched |

> [!TIP]
> When moving an uninstalled `./gocaml`, take the sibling `_stdlib/` with it or point `GOCAML_STDLIB` at the SDK directory. `GOCAML_STDLIB` takes precedence over the install location. Keep the SDK for the same operating system as the compiler.

## 💻 Usage

```text
gocaml [-O0|-O2] [--check|--emit-llvm|-S|-c] [--package IMPORTPATH=FILE.go]... [-o PATH] FILE.go...
```

<details>
<summary><b>All options</b></summary>

| Option | Description |
| --- | --- |
| `-O0` | Disable LLVM optimizations (default) |
| `-O2` | Enable the standard LLVM O2 pipeline |
| `--check` | Parse and type-check only; also accepts non-main packages |
| `--emit-llvm` | Emit verified textual LLVM IR |
| `-S` | Emit assembly |
| `-c` | Emit a relocatable object file |
| `--package IMPORTPATH=FILE.go` | Provide a dependency package from source, one file per flag, repeatable |
| `-o PATH` | The executable defaults to `a.exe` on Windows and `a.out` on Linux. Use `-o -` only with `--emit-llvm` and `-S` |
| `--version` | Print the version |

Files of the same package are processed in command-line order. Every mode except `--check` requires a main package with a main function.

</details>

```sh
# List the primes below 100 with a sieve
$ gocaml -O2 -o /tmp/sieve examples/sieve.go
$ /tmp/sieve
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
primes: 25

# Stop at each stage
$ gocaml --check examples/sieve.go
$ gocaml --emit-llvm -o - examples/sieve.go
$ gocaml -S -o /tmp/sieve.s examples/sieve.go
$ gocaml -c -o /tmp/sieve.o examples/sieve.go
$ clang /tmp/sieve.o runtime/runtime.c -o /tmp/from-object
```

For compiling a dependency from source, see [compiling the original unicode/utf16](docs/stdlib/README.md).

## 🧪 Testing

| Command | Covers |
| --- | --- |
| `.\build.cmd test` / `.\build.cmd test-full` | Windows unit, install, SDK and differential tests. The full run also covers the back end, ABI, official examples and per-package reports |
| `make test` | Unit tests, CLI, front-end differential, execution differential, fuzzing, and back-end checks |
| `make test-install` | Install, uninstall, relocation, repeated updates, and name-clash protection, plus -O0 and -O2 runs from a PATH without Go |
| `make test-stdlib` | Standard library SDK, bridge, API, and official examples |
| `make bench` | Compile-time and run-time benchmarks |

Tests use Go 1.22.12 as the reference and compare stdout, stderr, and exit status at both optimization levels. See [ci.yml](.github/workflows/ci.yml) for CI, and [Testing](docs/verification/TESTING.md) and [Standard library differential tests](docs/stdlib/TESTING.md) for every suite and upstream project.

## 📁 Repository layout

<details>
<summary><b>Show directory overview</b></summary>

```text
gocaml/
├── bin/              Command-line interface and runtime embedding
├── lib/              Compiler: lexer, parser, sema, IR, erase, verify, LLVM emission, packages, stdlib bridge
├── runtime/          C runtime
├── scripts/          Build and installation scripts
├── stdlib/           Standard library SDK generator and bridge
├── examples/         Example programs
├── tests_frontend/   Front-end unit and differential tests
├── tests_backend/    Back-end and runtime tests
├── tests/            End-to-end differential, mutation, stdlib, and upstream project tests
├── integration/      CLI, install, and stdlib integration tests
├── bench/            Benchmarks
└── docs/             Developer documentation
```

</details>

## 📚 Documentation

The documents under `docs/` are written in Traditional Chinese.

| Topic | Documents |
| --- | --- |
| Installation | [Installation and removal](docs/INSTALL.md) |
| Language and design | [Compiler specification](docs/design/SPEC.md) · [Architecture and memory management](docs/design/ARCHITECTURE.md) · [Design decisions](docs/design/DECISIONS.md) · [Known issues](docs/design/KNOWN_ISSUES.md) |
| Standard library | [SDK and source compilation](docs/stdlib/README.md) · [Windows results](docs/stdlib/PACKAGES.windows.md) · [Linux results](docs/stdlib/PACKAGES.md) · [Standard library differential tests](docs/stdlib/TESTING.md) |
| Testing and performance | [Testing](docs/verification/TESTING.md) · [Benchmarks](docs/verification/BENCHMARKS.md) |
| Progress | [Task list](docs/project/TASKS.md) · [Roadmap](docs/project/ROADMAP.md) · [Development log](docs/project/PROGRESS.md) |

## 🤝 Contributing

Read the [project guidelines](AGENTS.md) before submitting changes. Every claimed behavior needs a reproducible test. Run `.\build.cmd test-full` on Windows and `make test`, `make test-install`, and `make test-stdlib` on Linux.

When reporting a bug, include:

- A minimal Go source file
- The full command and optimization level
- gocaml's output and exit status
- The expected result from Go 1.22.12

## 📄 License

gocaml is released under the [MIT License](LICENSE).

`_stdlib/` is built from the Go 1.22.12 standard library; Go source code is covered by its [BSD license](https://github.com/golang/go/blob/go1.22.12/LICENSE).

---

<div align="center">
<sub>Go 1.22 · OCaml · LLVM · MIT</sub>
</div>
