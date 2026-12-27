<div align="center">

<img src="../assets/logo.svg" alt="gocaml logo" width="120" height="120">

<p><a href="../../README.md">English</a> | <b>繁體中文</b></p>

<h1>gocaml</h1>

<p><b>以 OCaml 撰寫的 Go 1.22 AOT 編譯器，產生 Windows 和 Linux 的 x86-64 原生執行檔</b></p>

<p>
    <a href="https://github.com/LittleSurvival/gocaml/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LittleSurvival/gocaml/ci.yml?branch=minigo&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
    <img src="https://img.shields.io/badge/Go-1.22-00ADD8?style=flat-square&logo=go&logoColor=white" alt="Go 1.22">
    <img src="https://img.shields.io/badge/OCaml-4.14%20%7C%205.3-EC6813?style=flat-square&logo=ocaml&logoColor=white" alt="OCaml 4.14 and 5.3">
    <img src="https://img.shields.io/badge/LLVM-18%20%7C%2019-262D3A?style=flat-square&logo=llvm&logoColor=white" alt="LLVM 18 and 19">
    <img src="https://img.shields.io/badge/platform-linux%2Famd64-FCC624?style=flat-square&logo=linux&logoColor=black" alt="linux/amd64">
    <img src="https://img.shields.io/badge/platform-windows%2Famd64-0078D4?style=flat-square" alt="windows/amd64">
    <img src="https://img.shields.io/badge/status-experimental-orange?style=flat-square" alt="status: experimental">
    <a href="../../LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue?style=flat-square" alt="MIT License"></a>
</p>

<p>
    <a href="#-快速開始">快速開始</a> •
    <a href="#-安裝">安裝</a> •
    <a href="#-使用方式">使用方式</a> •
    <a href="#-支援狀態">支援狀態</a> •
    <a href="#-標準庫">標準庫</a> •
    <a href="#-編譯流程">編譯流程</a> •
    <a href="#-測試">測試</a> •
    <a href="../README.md">文件</a>
</p>

</div>

---

gocaml 以 OCaml 實作編譯器前端，負責解析 Go 原始碼、檢查型別、計算常量與驗證中間表示，再由 LLVM 產生原生機器碼。編譯過程不會把使用者的原始碼或編譯選項交給官方 Go 編譯器。

> [!WARNING]
> gocaml 仍在實驗階段，目前只實作了 [Go 1.22 的部分功能](#-支援狀態)，尚未支援 goroutine、自訂泛型或自動載入 `go.mod`。嘗試編譯現有專案前，請先查看[已知限制](../design/KNOWN_ISSUES.md)。

## Mini Go

在專案根目錄執行 `make` 即可產生課程用的 `./minigo`。安裝下方列出的 [Linux 建置套件](#linux-x86-64)即可，無須 Go 或 SDK。在 [Windows](#windows-x64) 完成工具設定後，執行 `.\build.cmd minigo` 會產生 `.\minigo.exe`。

每次輸入一個 `.go` 檔案，最多加一個選項。以 `file.go` 為例，在 Linux 執行下列命令。

```sh
make
./minigo --parse-only file.go
./minigo --type-only file.go
./minigo file.go
gcc file.s -o file
./file
```

`--parse-only` 只檢查語法，`--type-only` 會再檢查型別。兩者成功時回傳 0，並保留既有的組合語言檔案。原始碼有錯誤時回傳 1，分兩行顯示位置和原因。`--debug` 會把 LLVM IR 寫到標準錯誤，並在 `file.go` 旁產生 `file.s`。

執行 `make test-minigo` 可驗證命令列和 GCC 連結。若需編譯多個檔案、使用 SDK 套件或輸出其他格式，請用 `make all` 建置 `gocaml`。

## 🚀 快速開始

在專案根目錄依 [Windows](#windows-x64) 或 [Linux](#linux-x86-64) 步驟操作，即可將 `gocaml` 安裝至目前帳號。也可選擇[全機安裝](#-安裝)或[只在專案內建置](#-從原始碼建置)。

### Windows x64

先安裝 [Git for Windows](https://gitforwindows.org/) 和 [64 位元 Python 3.10 以上版本](https://www.python.org/downloads/windows/)，確認 `PATH` 能找到 `git` 和 `python`。在 PowerShell 執行下列命令，無須 WSL。

```powershell
.\build.cmd setup
.\build.cmd install
```

首次執行 `setup` 會準備獨立的工具鏈，包含 OCaml、WinLibs 與 Go 1.22.12。請預留數 GB 磁碟空間。`install` 會建置編譯器和 SDK，並將 `gocaml` 的命令目錄加入使用者 `PATH`。

**重新開啟終端機**後，在專案根目錄編譯並執行範例。

```powershell
gocaml --version
gocaml -O2 -o words.exe .\examples\stdlib.go
.\words.exe
```

版本資訊應包含 `windows/amd64`。若 PowerShell 仍呼叫先前設定的 WSL 別名或函式，可用 `Get-Command gocaml -All` 確認命令來源。

### Linux x86-64

在 Ubuntu 24.04 或 WSL Ubuntu 中，先安裝建置相依套件和 **Linux 版 Go 1.22.12**。Makefile 會優先使用 `~/sdk/go1.22.12/bin`，再從 `PATH` 尋找。

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make python3 curl ca-certificates
```

<details>
<summary><b>尚未安裝 Go 1.22.12 時，在目前的 shell 準備指定版本</b></summary>

```sh
d=$(mktemp -d)
curl -fsSL https://go.dev/dl/go1.22.12.linux-amd64.tar.gz -o "$d/go.tgz"
echo "4fa4f869b0f7fc6bb1eb2660e74657fbf04cdd290b5aef905585c86051b34d43  $d/go.tgz" | sha256sum -c - &&
    tar -C "$d" -xzf "$d/go.tgz" && export PATH="$d/go/bin:$PATH"
go version
```

</details>

接著建置、安裝並執行同一個範例。若新終端機的 `PATH` 未包含 `~/.local/bin`，請把 `export` 那一行加入 shell 設定檔。

```sh
make -j2 install
export PATH="$HOME/.local/bin:$PATH"
gocaml --version
gocaml -O2 -o words examples/stdlib.go
./words
```

### 預期輸出

[`examples/stdlib.go`](../../examples/stdlib.go) 統計詞頻，將詞彙排序，並計算 JSON 內容的 SHA-256。兩個平台都會輸出以下三行。

```text
Go, OCaml, 台灣
{"Go":3,"OCaml":1,"台灣":2}
sha256=0f9037d198da83aae7fdec7c15d72cbe69f068f495bdf249b4c8ad919b2c7898
```

<details>
<summary><b>展開完整 Go 範例</b></summary>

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

## 📥 安裝

安裝後可從任意目錄呼叫 `gocaml`，無須保留專案原始碼、Go 或 OCaml。匯入標準庫需要同平台的 SDK，產生執行檔需要下表列出的工具。編譯出的程式可獨立執行，無須安裝 gocaml 或 SDK。

| 平台 | 編譯時須保留的工具 | 物件檔 | 執行檔 |
| --- | --- | --- | --- |
| Windows x64 | `setup` 準備的 WinLibs，或 `PATH` 上相容的版本 | COFF（`a.obj`） | PE32+（`a.exe`） |
| Linux x86-64 | LLVM 18（`opt`、`llc`、`llvm-link`、`clang`）和系統連結器 | ELF（`a.o`） | ELF（`a.out`） |

編譯目標由建置環境決定。原生 Windows 版會產生 Windows 執行檔，WSL 版會產生 Linux 執行檔。目前尚未支援交叉編譯。

### Windows 全機安裝

先安裝 [Windows 必要工具](#windows-x64)，再於一般權限的 PowerShell 準備工具鏈並建置。

```powershell
.\build.cmd setup
.\build.cmd
```

接著在同一目錄以**系統管理員身分**開啟 PowerShell。若系統 `PATH` 已有相容的 WinLibs，可略過 `setup-system`。

```powershell
.\build.cmd setup-system
.\build.cmd install-system --no-build
```

`setup-system` 會準備共用的 WinLibs。`--no-build` 會核對現有編譯器和 SDK 的雜湊值，再安裝這些檔案。重新開啟終端機後執行 `gocaml --version` 確認安裝。

### Linux 全機安裝

準備好 [Linux 建置環境](#linux-x86-64)後，以一般帳號執行 `make -j2 install-system`。Makefile 只在寫入或移除系統檔案時使用 `sudo`。

### 更新與移除

| 範圍 | 安裝或更新 | 移除 | 命令目錄 |
| --- | --- | --- | --- |
| Windows 目前帳號 | `.\build.cmd install` | `.\build.cmd uninstall` | `%LOCALAPPDATA%\Programs\gocaml\bin` |
| Windows 所有帳號 | [依上方步驟建置與安裝](#windows-全機安裝) | `.\build.cmd uninstall-system`（系統管理員） | `%ProgramFiles%\gocaml\bin` |
| Linux 目前帳號 | `make install` | `make uninstall` | `~/.local/bin` |
| Linux 所有帳號 | `make install-system` | `make uninstall-system` | `/usr/local/bin` |

若要自訂安裝位置，Windows 用 `.\build.cmd install --prefix D:\Tools\gocaml`，Linux 用 `make install PREFIX="$HOME/tools"`。兩者都會保留原本的 `PATH`，移除時請指定相同位置。工具鏈位置、WSL 與 `DESTDIR` 封裝方式見[安裝說明](../INSTALL.md)。

## 💻 使用方式

```text
gocaml [-O0|-O2] [--check|--emit-llvm|-S|-c] [--package 匯入路徑=檔案.go]... [-o 路徑] 檔案.go...
```

<details>
<summary><b>完整選項</b></summary>

| 選項 | 說明 |
| --- | --- |
| `-O0` | 停用 LLVM 最佳化（預設） |
| `-O2` | 啟用 LLVM 標準 O2 管線 |
| `--check` | 只做語法與型別檢查，可用於非 main 套件 |
| `--emit-llvm` | 輸出驗證過的文字 LLVM IR |
| `-S` | 輸出組合語言。僅使用原生執行期的程式可直接用 GCC 連結。 |
| `-c` | 輸出可重定位物件檔 |
| `--package 匯入路徑=檔案.go` | 以原始碼提供相依套件，每個檔案一次，可重複 |
| `-o 路徑` | Windows 的執行檔預設為 `a.exe`，Linux 為 `a.out`。`-o -` 只適用於 `--emit-llvm` 與 `-S` |
| `--version` | 顯示版本與目標平台 |

同一套件的多個檔案依命令列次序處理。除 `--check` 外，其他模式都需要 main 套件與 main 函式。

</details>

[`examples/sieve.go`](../../examples/sieve.go) 用篩法找出 100 以內的 25 個質數。以下命令可直接在 PowerShell 或 Linux shell 執行，逐步查看各階段的產物。

```sh
gocaml --check examples/sieve.go
gocaml --emit-llvm examples/sieve.go
gocaml -S examples/sieve.go
gocaml -c examples/sieve.go
gocaml -O2 examples/sieve.go
```

`--check` 不會寫入檔案。其餘命令依序產生 `a.ll`、`a.s`、原生物件檔和執行檔。Windows 執行 `.\a.exe`，Linux 執行 `./a.out`。可用 `-o` 指定檔名。

若要從原始碼編譯相依套件，每個檔案各給一次 `--package`，詳見[直接編譯 `unicode/utf16`](../stdlib/README.md#直接編譯套件來源)。遇到尚未支援的語法時，編譯器會回報原始碼位置，並以非零結束狀態失敗。

## 📊 支援狀態

✅ 已支援　🚧 部分支援　❌ 尚未支援

| 類別 | 功能 | 狀態 |
| --- | --- | :---: |
| **型別** | 整數、布林、字串、具名型別 | ✅ |
| | 浮點 | 🚧 |
| | 陣列、切片、map、結構 | 🚧 |
| | 複數 | 🚧 |
| | 指向整數、布林、字串、結構與其他指標的原生指標 | 🚧 |
| | 自訂泛型、使用者定義介面、型別斷言 | ❌ |
| **函式** | 多值回傳、遞迴、值接收者的方法運算式 | ✅ |
| | 方法（僅值接收者） | 🚧 |
| | 函式常值（不可捕獲外層變數） | 🚧 |
| | 閉包捕獲、可變參數宣告、defer、recover | ❌ |
| **控制流** | if、for、switch、標籤 break/continue | ✅ |
| | `range` 可用於整數、字串及已支援的陣列與切片 | 🚧 |
| | goto、select | ❌ |
| **並行** | goroutine、channel | ❌ |
| **套件** | 多檔主套件、以 `--package` 指定的原始碼相依套件 | ✅ |
| | 透過 SDK 匯入所有公開標準庫套件 | ✅ |
| | 呼叫標準庫 API、直接編譯標準庫原始碼 | 🚧 |
| | `go.mod` 載入、自動選檔、build tag 篩選 | ❌ |
| **平台** | Windows x64 和 Linux x86-64 | ✅ |
| | 其他作業系統與架構、除錯資訊、增量編譯 | ❌ |

## 📦 標準庫

[SDK](../stdlib/README.md) 透過具型別的轉接層連接 Go 1.22.12 標準庫。兩個平台都能匯入全部 162 個公開套件。實際可呼叫的函式與方法仍取決於 gocaml 支援的 Go 語言功能。

| 驗證項目 | [Windows x64](../stdlib/PACKAGES.windows.md) | [Linux x86-64](../stdlib/PACKAGES.md) |
| --- | ---: | ---: |
| 透過 SDK 匯入的公開套件 | 162 / 162 | 162 / 162 |
| 與官方 Go 比對的 API 呼叫案例 | 183 例，涵蓋 159 個套件 | 184 例，涵蓋 160 個套件 |
| 通過的 Go 官方範例 | 25 / 25 | 25 / 25 |
| 原始碼通過 `--check` 的套件 | 24 / 287 | 20 / 285 |

原始碼調查只檢查語法與型別，統計範圍包含有 Go 檔案的 internal 和 vendor 套件。另有獨立測試在空 SDK 環境下[直接編譯 `unicode/utf8` 和 `unicode/utf16` 的原始碼並執行其 API](../stdlib/README.md#直接編譯套件來源)。Windows 參考組的連結方式與驗證限制見[標準庫差分測試](../stdlib/TESTING.md)。

## 🧭 目標與非目標

| 🎯 目標 | 🙅 非目標 |
| --- | --- |
| 依 [Go 1.22 規格](https://github.com/golang/go/blob/go1.22.0/doc/go_spec.html) 實作完整語言，以 Go 1.22.12 為參考實作 | 與 gc 產生的 Go 物件檔互鏈。C 邊界在 Windows 使用 Microsoft x64 ABI，在 Linux 使用 System V AMD64 ABI |
| 標準庫以 Go 1.22.12 的 linux/amd64 和 windows/amd64 各自設定 `CGO_ENABLED=0` 的 `go list std` 為基準 | 自舉。編譯器以 OCaml 撰寫，自我編譯不適用 |
| `-O0` 與 `-O2` 的標準輸出、標準錯誤和結束狀態都與官方實作一致 | |

官方 Go 1.22.12 工具鏈只用於建置固定版本的標準庫和轉接程式，以及提供差分測試的參考結果。

## 🔀 編譯流程

```mermaid
flowchart LR
    src["Go 原始碼"] --> parse["Lexer / Parser"]
    parse -->|AST| sema["Sema<br/>作用域 · 型別 · 常量"]
    sema -->|具型別 IR| erase["Erase / Verify"]
    erase -->|機器表示| llvm["Llvm"]
    llvm -->|LLVM IR| opt["opt / llc"]
    opt -->|物件檔| link["clang 連結"]
    rt["runtime.c"] --> link
    sdk["_stdlib/"] --> link
    link --> bin["PE32+ 或 ELF 執行檔"]
```

| 階段 | 模組 | 職責 |
| --- | --- | --- |
| 語法分析 | `Lexer`、`Parser` | 手寫詞法與語法分析器將 UTF-8 原始碼轉成 AST，在語句與宣告邊界復原，最多回報 10 筆錯誤 |
| 語意分析 | `Sema`、`Scope`、`Expression`、`Statement`、`Term` | 建立作用域、型別檢查、用 Zarith 計算整數常量，降為具型別結構化 IR |
| 型別消除 | `Erase`、`Verify` | 轉為機器表示，保留求值順序與副作用，驗證 IR 不變量 |
| 程式碼生成 | `Llvm` | 產生文字 LLVM IR |
| 最佳化與連結 | `opt`、`llvm-link`、`llc`、`clang` | 驗證 IR，指定 `-O2` 時執行最佳化。獨立組合語言輸出會包含原生執行期，執行檔則連結執行期與所需的 SDK。 |

原生字串與切片的儲存空間使用單執行緒參照計數。取址後可能離開作用域的區域變數和 `new` 配置的值會保留固定位址，直到程式結束。標準庫物件由 Go 執行期管理。詳見[架構與記憶體管理](../design/ARCHITECTURE.md)與[技術決策](../design/DECISIONS.md)。

## 🔧 從原始碼建置

若只想在專案內建置，請依[快速開始](#-快速開始)準備工具鏈，再選擇下列命令。這些操作不會變更已安裝的版本。

| 工作 | Windows x64 | Linux x86-64 |
| --- | --- | --- |
| 建置 Mini Go | `.\build.cmd minigo` | `make` |
| 建置編譯器與 SDK | `.\build.cmd` | `make -j2 all` |
| 只建置編譯器，無須 Go | `.\build.cmd core` | `make core` |
| 只建置 SDK | `.\build.cmd stdlib` | `make stdlib` |
| 確認專案內的編譯器版本 | `.\_windows\bin\gocaml.exe --version` | `./gocaml --version` |
| 清除專案內的建置產物 | `.\build.cmd clean` | `make clean` |

Windows 驗證環境使用 OCaml 5.3 和 LLVM 19，Linux 使用 OCaml 4.14 和 LLVM 18。兩者都使用 Dune、Zarith 和 Uucp。建置 SDK 另需同平台的 Go 1.22.12。

> [!TIP]
> 搬移專案內的編譯器時，請一併帶著同層的 `_stdlib`。若有設定 `GOCAML_STDLIB`，編譯器會優先從指定目錄載入 SDK。編譯器與 SDK 的作業系統須一致。

## 🧪 測試

| 工作 | Windows x64 | Linux x86-64 |
| --- | --- | --- |
| Mini Go CLI | `.\build.cmd test-minigo` | `make test-minigo` |
| 快速檢查 | `.\build.cmd test` | `make test` |
| 安裝 | 包含在 `.\build.cmd test` | `make test-install` |
| 標準庫 | `test` 檢查部分套件，`test-full` 檢查全部套件 | `make test-stdlib` |
| 完整驗證 | `.\build.cmd test-full` | `make test`、`make test-install` 與 `make test-stdlib` |
| 效能量測 | `python -X utf8 bench\run.py --repeats 3 --jobs 2` | `make bench` |

Windows 的 `test` 包含單元、安裝、平台、核心差分與快速 SDK 測試。`test-full` 另加後端與 ABI、Go 官方測試檔、模糊測試、原始碼套件編譯、官方範例及逐套件報告。Linux 的 `make test` 包含單元、CLI、前端與執行差分、模糊測試及後端檢查。Linux 測試需要 Python 3.10 以上版本，效能量測另需 `time`。

所有測試都以 Go 1.22.12 為參考實作，比對兩個最佳化等級的標準輸出、標準錯誤與結束狀態。[CI](../../.github/workflows/ci.yml) 在 Ubuntu 24.04 與 Windows Server 2022 分別驗證兩個平台。各測試套件與上游專案見[驗證說明](../verification/TESTING.md)與[標準庫差分測試](../stdlib/TESTING.md)。

## 📁 專案結構

<details>
<summary><b>展開目錄說明</b></summary>

```text
gocaml/
├── build.cmd         Windows 的工具準備、建置、測試與安裝入口
├── Makefile          Linux 的建置、測試與安裝目標
├── bin/              命令列介面與執行期嵌入
├── lib/              編譯器前端、IR、LLVM 生成、套件與標準庫轉接層
├── runtime/          C 執行期
├── scripts/          建置與安裝腳本
├── stdlib/           標準庫 SDK 產生器與轉接程式
├── examples/         範例程式
├── tests_frontend/   前端單元與差分測試
├── tests_backend/    後端與執行期測試
├── tests/            端到端差分、變異、標準庫與上游專案測試
├── integration/      CLI、安裝與標準庫整合測試
├── bench/            效能量測
└── docs/             開發文件
```

</details>

## 📚 文件

| 主題 | 文件 |
| --- | --- |
| 安裝 | [安裝與移除](../INSTALL.md) |
| 語言與設計 | [編譯器規格](../design/SPEC.md) · [架構與記憶體管理](../design/ARCHITECTURE.md) · [技術決策](../design/DECISIONS.md) · [已知限制](../design/KNOWN_ISSUES.md) |
| 標準庫 | [SDK 與原始碼編譯](../stdlib/README.md) · [Windows 驗證](../stdlib/PACKAGES.windows.md) · [Linux 驗證](../stdlib/PACKAGES.md) · [標準庫差分測試](../stdlib/TESTING.md) |
| 測試與效能 | [驗證說明](../verification/TESTING.md) · [效能紀錄](../verification/BENCHMARKS.md) |
| 開發進度 | [工作清單](../project/TASKS.md) · [里程碑](../project/ROADMAP.md) · [開發紀錄](../project/PROGRESS.md) |

## 🤝 參與開發

提交變更前請閱讀[專案規範](../../AGENTS.md)（英文）。每項宣稱支援的行為都需要可重現的測試。Windows 執行 `.\build.cmd test-full`，Linux 執行 `make test`、`make test-install` 與 `make test-stdlib`。

回報問題時，請提供下列資訊。

- 最小 Go 原始碼
- 完整命令與最佳化等級
- gocaml 的輸出與結束狀態
- Go 1.22.12 的預期結果

## 📄 授權

本專案以 [MIT 授權](../../LICENSE) 釋出。

`_stdlib/` 由 Go 1.22.12 標準庫建置而成，Go 原始碼適用其 [BSD 授權](https://github.com/golang/go/blob/go1.22.12/LICENSE)。

---

<div align="center">
<sub>Go 1.22 · OCaml · LLVM · MIT</sub>
</div>
