<div align="center">

<img src="docs/assets/logo.svg" alt="gocaml logo" width="120" height="120">

<p><b>English</b> | <a href="docs/i18n/README.zh-TW.md">繁體中文</a></p>

<h1>gocaml</h1>

<p><b>An ahead-of-time Go 1.22 compiler written in OCaml, producing native x86-64 executables for Windows and Linux</b></p>

<p>
    <a href="https://github.com/LittleSurvival/gocaml/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LittleSurvival/gocaml/ci.yml?branch=minigo&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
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
    <a href="#-installation">Installation</a> •
    <a href="#-usage">Usage</a> •
    <a href="#-language-support">Language support</a> •
    <a href="#-standard-library">Standard library</a> •
    <a href="#-compiler-pipeline">Pipeline</a> •
    <a href="#-testing">Testing</a> •
    <a href="docs/README.md">Docs</a>
</p>

</div>

---

gocaml compiles Go source to native code through LLVM. Its OCaml front end parses your files, checks types, evaluates constants, and verifies the intermediate representation. Your code and compiler options never go to the official Go compiler.

> [!WARNING]
> gocaml is experimental and implements a [subset of Go 1.22](#-language-support). Features such as goroutines, user-defined generics, and automatic `go.mod` loading are still missing. Check the [known limitations](docs/design/KNOWN_ISSUES.md) before trying an existing project.

## Mini Go

Run `make` in the repository root to build `./minigo` for the course. Use the [Linux build packages](#linux-x86-64) listed below. You can skip Go and the SDK. On [Windows](#windows-x64), run `.\build.cmd minigo` after setup to build `.\minigo.exe`.

Pass one `.go` file and at most one option. For example, if your program is `file.go`, run these commands on Linux.

```sh
make
./minigo --parse-only file.go
./minigo --type-only file.go
./minigo file.go
gcc file.s -o file
./file
```

`--parse-only` stops after parsing. `--type-only` also checks types. Both return 0 on success and leave any existing assembly untouched. A source error returns 1 and prints the location and message on separate lines. `--debug` prints LLVM IR to standard error and still writes `file.s` next to `file.go`.

Run `make test-minigo` to check the CLI and GCC linking. For multi-file builds, SDK packages or other output formats, build `gocaml` with `make all`.

## 🚀 Quick start

Run the [Windows](#windows-x64) or [Linux](#linux-x86-64) commands from the repository root to install `gocaml` for your account. You can also [install for all users](#-installation) or [build without installing](#-building-from-source).

### Windows x64

Use PowerShell with [Git for Windows](https://gitforwindows.org/) and [64-bit Python 3.10+](https://www.python.org/downloads/windows/) on `PATH`. No WSL is required.

```powershell
.\build.cmd setup
.\build.cmd install
```

`setup` prepares a private toolchain with OCaml, WinLibs, and Go 1.22.12. Allow several GB of disk space. `install` builds the compiler and SDK and adds the command directory to your user `PATH`.

Open a **new terminal** in the repository root to run the example.

```powershell
gocaml --version
gocaml -O2 -o words.exe .\examples\stdlib.go
.\words.exe
```

The version should include `windows/amd64`. If an older WSL alias or function takes precedence, use `Get-Command gocaml -All` to find it.

### Linux x86-64

On Ubuntu 24.04 or WSL Ubuntu, install the build dependencies and **Linux Go 1.22.12**. The Makefile checks `~/sdk/go1.22.12/bin` first, then `PATH`.

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make python3 curl ca-certificates
```

<details>
<summary><b>Need Go 1.22.12? Prepare it for this shell</b></summary>

```sh
d=$(mktemp -d)
curl -fsSL https://go.dev/dl/go1.22.12.linux-amd64.tar.gz -o "$d/go.tgz"
echo "4fa4f869b0f7fc6bb1eb2660e74657fbf04cdd290b5aef905585c86051b34d43  $d/go.tgz" | sha256sum -c - &&
    tar -C "$d" -xzf "$d/go.tgz" && export PATH="$d/go/bin:$PATH"
go version
```

</details>

Build, install, and run the same example. Add the `export` line to your shell profile if `~/.local/bin` is missing from `PATH` in new terminals.

```sh
make -j2 install
export PATH="$HOME/.local/bin:$PATH"
gocaml --version
gocaml -O2 -o words examples/stdlib.go
./words
```

### Expected output

[`examples/stdlib.go`](examples/stdlib.go) counts words, sorts the keys, and prints the SHA-256 digest of the JSON bytes. Both platforms print the same three lines.

```text
Go, OCaml, 台灣
{"Go":3,"OCaml":1,"台灣":2}
sha256=0f9037d198da83aae7fdec7c15d72cbe69f068f495bdf249b4c8ad919b2c7898
```

<details>
<summary><b>View the complete Go example</b></summary>

```go
package main

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"slices"
	"strings"
)

func main() {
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
	fmt.Printf("%s\n%s\nsha256=%s\n", strings.Join(keys, ", "), string(data), hex.EncodeToString(digest[:]))
}
```

</details>

## 📥 Installation

Once `gocaml` is on `PATH`, you can compile from any directory without Go, OCaml, or the source tree. Keep the installed SDK for standard library imports and the native tools below for code generation. Compiled programs run without gocaml or its SDK.

| Host | Keep available for compilation | Object file | Executable |
| --- | --- | --- | --- |
| Windows x64 | WinLibs from `setup` or a compatible installation on `PATH` | COFF (`a.obj`) | PE32+ (`a.exe`) |
| Linux x86-64 | LLVM 18 (`opt`, `llc`, `llvm-link`, `clang`) and the system linker | ELF (`a.o`) | ELF (`a.out`) |

The build host determines the target. Native Windows builds produce Windows executables. WSL builds produce Linux executables. Cross-compilation is unavailable.

### Windows for all users

With the [Windows prerequisites](#windows-x64) installed, prepare the tools and build in a regular PowerShell window.

```powershell
.\build.cmd setup
.\build.cmd
```

Open PowerShell **as administrator** in the same directory. Skip `setup-system` if compatible WinLibs tools are already on the system `PATH`.

```powershell
.\build.cmd setup-system
.\build.cmd install-system --no-build
```

`setup-system` provisions shared WinLibs. `--no-build` verifies the hashes of the existing compiler and SDK before installing them. Open a new terminal and run `gocaml --version`.

### Linux for all users

After installing the [Linux prerequisites](#linux-x86-64), run `make -j2 install-system` as your regular user. The Makefile invokes `sudo` only when writing or removing system files.

### Update or remove

| Scope | Install or update | Uninstall | Command directory |
| --- | --- | --- | --- |
| Windows, current user | `.\build.cmd install` | `.\build.cmd uninstall` | `%LOCALAPPDATA%\Programs\gocaml\bin` |
| Windows, all users | [Build and install as above](#windows-for-all-users) | `.\build.cmd uninstall-system` (administrator) | `%ProgramFiles%\gocaml\bin` |
| Linux, current user | `make install` | `make uninstall` | `~/.local/bin` |
| Linux, all users | `make install-system` | `make uninstall-system` | `/usr/local/bin` |

For a custom location, use `.\build.cmd install --prefix D:\Tools\gocaml` on Windows or `make install PREFIX="$HOME/tools"` on Linux. Both leave `PATH` unchanged. Use the same prefix when uninstalling. See the [installation guide](docs/INSTALL.md) for toolchain locations, WSL, and staging with `DESTDIR`.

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
| `--check` | Parse and type-check a package, including non-main packages |
| `--emit-llvm` | Emit verified textual LLVM IR |
| `-S` | Emit assembly. Programs that use only the native runtime can link directly with GCC. |
| `-c` | Emit a relocatable object file |
| `--package IMPORTPATH=FILE.go` | Provide a dependency package from source, one file per flag, repeatable |
| `-o PATH` | The executable defaults to `a.exe` on Windows and `a.out` on Linux. Use `-o -` only with `--emit-llvm` and `-S` |
| `--version` | Print the version and target platform |

Files of the same package are processed in command-line order. Every mode except `--check` requires a main package with a main function.

</details>

[`examples/sieve.go`](examples/sieve.go) finds the 25 primes below 100. Run these commands in PowerShell or a Linux shell to inspect each stage.

```sh
gocaml --check examples/sieve.go
gocaml --emit-llvm examples/sieve.go
gocaml -S examples/sieve.go
gocaml -c examples/sieve.go
gocaml -O2 examples/sieve.go
```

`--check` writes no files. The other commands produce `a.ll`, `a.s`, a native object, and an executable. Run `.\a.exe` on Windows or `./a.out` on Linux. Use `-o` to choose a different file name.

For dependencies, pass `--package` once per source file. See [compiling `unicode/utf16` from source](docs/stdlib/README.md#直接編譯套件來源). Unsupported syntax produces a diagnostic with a source location and a nonzero exit status.

## 📊 Language support

✅ Supported　🚧 Partial　❌ Not yet

| Area | Feature | Status |
| --- | --- | :---: |
| **Types** | Integers, booleans, strings, defined types | ✅ |
| | Floating point | 🚧 |
| | Arrays, slices, maps, structs | 🚧 |
| | Complex numbers | 🚧 |
| | Native pointers to integers, booleans, strings, structs and other pointers | 🚧 |
| | Generic type and function declarations, user-defined interfaces, type assertions | ❌ |
| **Functions** | Multiple results, recursion, value-receiver method expressions | ✅ |
| | Methods (value receivers only) | 🚧 |
| | Function literals (no captured outer variables) | 🚧 |
| | Capturing closures, variadic declarations, defer, recover | ❌ |
| **Control flow** | if, for, switch, labeled break/continue | ✅ |
| | `range` over integers, strings, and supported arrays and slices | 🚧 |
| | goto, select | ❌ |
| **Concurrency** | goroutines, channels | ❌ |
| **Packages** | Multi-file main package, source dependencies via `--package` | ✅ |
| | Importing every public standard library package via the SDK | ✅ |
| | Calling standard library APIs and compiling standard library source | 🚧 |
| | `go.mod` loading, automatic file selection, build tag filtering | ❌ |
| **Platform** | Windows x64 and Linux x86-64 | ✅ |
| | Other operating systems and architectures, debug info, incremental builds | ❌ |

## 📦 Standard library

The [SDK](docs/stdlib/README.md) provides a typed bridge to the Go 1.22.12 standard library. Both platforms can import all 162 public packages. API coverage depends on which Go types and language features each call requires.

| What the tests verify | [Windows x64](docs/stdlib/PACKAGES.windows.md) | [Linux x86-64](docs/stdlib/PACKAGES.md) |
| --- | ---: | ---: |
| Public packages imported via the SDK | 162 / 162 | 162 / 162 |
| API call tests compared with Go | 183 across 159 packages | 184 across 160 packages |
| Selected official Go examples passed | 25 / 25 | 25 / 25 |
| Packages whose Go source passes `--check` | 24 / 287 | 20 / 285 |

The source survey checks syntax and types for packages with Go files, including internal and vendored packages. Separate tests [compile `unicode/utf8` and `unicode/utf16` from source and run their APIs](docs/stdlib/README.md#直接編譯套件來源) with an empty SDK. See the [test methodology](docs/stdlib/TESTING.md) for the Windows reference linker workaround and coverage limits.

## 🧭 Goals and non-goals

| 🎯 Goals | 🙅 Non-goals |
| --- | --- |
| Implement the complete language per the [Go 1.22 specification](https://github.com/golang/go/blob/go1.22.0/doc/go_spec.html), with Go 1.22.12 as the reference | Linking with Go objects produced by gc. The C boundary uses Microsoft x64 on Windows and System V AMD64 on Linux |
| Cover the standard library as listed by `go list std` for Go 1.22.12 on linux/amd64 and windows/amd64 with `CGO_ENABLED=0` | Self-hosting. The compiler is written in OCaml |
| Match the reference stdout, stderr, and exit status at both `-O0` and `-O2` | |

The official Go 1.22.12 toolchain builds the pinned standard library and bridge when you build the SDK. It also provides the reference results for differential tests.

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
| Parsing | `Lexer`, `Parser` | Handwritten lexer and parser turn UTF-8 into an AST and recover at statement and declaration boundaries to report up to 10 errors |
| Semantic analysis | `Sema`, `Scope`, `Expression`, `Statement`, `Term` | Build scopes, check types, evaluate integer constants with Zarith, and lower to a typed structured IR |
| Type erasure | `Erase`, `Verify` | Lower to a machine representation while preserving evaluation order and side effects, then verify IR invariants |
| Code generation | `Llvm` | Emit textual LLVM IR |
| Optimization and linking | `opt`, `llvm-link`, `llc`, `clang` | Verify and optionally optimize IR. Link the native runtime into standalone assembly or link the executable with the runtime and any required SDK. |

Native strings and slice storage use single-threaded reference counting. Local variables whose addresses escape and values allocated with `new` keep stable addresses until the program exits. The Go runtime manages standard library objects. See [Architecture and memory management](docs/design/ARCHITECTURE.md) and [Design decisions](docs/design/DECISIONS.md).

## 🔧 Building from source

For a local build, complete the toolchain setup in [Quick start](#-quick-start), then choose a target. These commands leave installed copies untouched.

| Task | Windows x64 | Linux x86-64 |
| --- | --- | --- |
| Build Mini Go | `.\build.cmd minigo` | `make` |
| Build the compiler and SDK | `.\build.cmd` | `make -j2 all` |
| Build the compiler alone, without Go | `.\build.cmd core` | `make core` |
| Build the SDK alone | `.\build.cmd stdlib` | `make stdlib` |
| Check the local compiler | `.\_windows\bin\gocaml.exe --version` | `./gocaml --version` |
| Remove local build artifacts | `.\build.cmd clean` | `make clean` |

The tested toolchains use OCaml 5.3 and LLVM 19 on Windows, OCaml 4.14 and LLVM 18 on Linux, and Dune, Zarith, and Uucp on both platforms. Building the SDK requires native Go 1.22.12.

> [!TIP]
> Keep `_stdlib` next to the compiler when moving a local build. Set `GOCAML_STDLIB` to override that location. The SDK must match the compiler's operating system.

## 🧪 Testing

| Task | Windows x64 | Linux x86-64 |
| --- | --- | --- |
| Mini Go CLI | `.\build.cmd test-minigo` | `make test-minigo` |
| Quick check | `.\build.cmd test` | `make test` |
| Installation | Included in `.\build.cmd test` | `make test-install` |
| Standard library | Selected packages in `test`, every package in `test-full` | `make test-stdlib` |
| Full validation | `.\build.cmd test-full` | `make test`, `make test-install`, and `make test-stdlib` |
| Benchmarks | `python -X utf8 bench\run.py --repeats 3 --jobs 2` | `make bench` |

On Windows, `test` covers unit, installation, platform, core differential, and quick SDK tests. `test-full` adds the back end and ABI, official Go test files, fuzzing, source-package compilation, official examples, and per-package reports. On Linux, `make test` covers unit, CLI, front-end and execution differential, fuzzing, and back-end checks. Linux tests require Python 3.10+, and benchmarks also require `time`.

Every suite uses Go 1.22.12 as the reference and compares stdout, stderr, and exit status at both optimization levels. [CI](.github/workflows/ci.yml) runs both platforms on Ubuntu 24.04 and Windows Server 2022. See [Testing](docs/verification/TESTING.md) and [Standard library differential tests](docs/stdlib/TESTING.md) for every suite and upstream project.

## 📁 Repository layout

<details>
<summary><b>Show directory overview</b></summary>

```text
gocaml/
├── build.cmd         Windows entry point for setup, build, test, and install
├── Makefile          Linux build, test, and install targets
├── bin/              Command-line interface and runtime embedding
├── lib/              Compiler front end, IR, LLVM emission, packages, and standard library bridge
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

A bug report should include the following details.

- A minimal Go source file
- The full command and optimization level
- gocaml's output and exit status
- The expected result from Go 1.22.12

## 📄 License

gocaml is released under the [MIT License](LICENSE).

`_stdlib/` is built from the Go 1.22.12 standard library. Its source is covered by the [Go BSD license](https://github.com/golang/go/blob/go1.22.12/LICENSE).

---

<div align="center">
<sub>Go 1.22 · OCaml · LLVM · MIT</sub>
</div>
