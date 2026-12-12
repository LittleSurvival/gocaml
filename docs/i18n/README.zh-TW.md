<div align="center">

<img src="../assets/logo.svg" alt="gocaml logo" width="120" height="120">

<p><a href="../../README.md">English</a> | <b>繁體中文</b></p>

<h1>gocaml</h1>

<p><b>以 OCaml 撰寫的 Go 1.22 AOT 編譯器，產生 Windows 和 Linux 的 x86-64 原生執行檔</b></p>

<p>
    <a href="https://github.com/LittleSurvival/gocaml/actions/workflows/ci.yml"><img src="https://img.shields.io/github/actions/workflow/status/LittleSurvival/gocaml/ci.yml?branch=main&style=flat-square&logo=githubactions&logoColor=white&label=CI" alt="CI"></a>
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
    <a href="../INSTALL.md">安裝</a> •
    <a href="#-支援狀態">支援狀態</a> •
    <a href="#-編譯流程">編譯流程</a> •
    <a href="#-使用方式">使用方式</a> •
    <a href="#-測試">測試</a> •
    <a href="../README.md">文件</a>
</p>

</div>

---

詞法、語法、型別檢查、常量求值、IR 與 LLVM IR 生成都在本專案內實作，再交由 LLVM 產生機器碼。Windows 產生 PE32+ 執行檔，Linux 產生 ELF 執行檔。

> [!WARNING]
> gocaml 仍在開發中，尚未完整實作 Go 語言規格，不適合用於正式環境。目前支援範圍見[支援狀態](#-支援狀態)與[已知限制](../design/KNOWN_ISSUES.md)。

## ✨ 特色

- 🧩 **自主前端**：手寫 lexer 與 parser、完整作用域與型別檢查、以 Zarith 做任意精度常量求值。
- 🔍 **可驗證的 IR**：具型別結構化 IR 經 Verify 檢查儲存、呼叫與控制流後才生成 LLVM IR。
- ⚡ **LLVM 後端**：-O0 與 -O2 兩種最佳化等級，可輸出 LLVM IR、組合語言、物件檔或執行檔。
- 📦 **標準庫 SDK**：預建 SDK 涵蓋此平台所有公開標準庫套件的匯入，透過具型別的原生轉接層呼叫。
- 🧪 **差分驗證**：以 Go 1.22.12 為參考實作，比對標準輸出、錯誤流與退出狀態，並搭配模糊與變異測試。
- 📥 **可搬移安裝**：支援個人或系統範圍安裝，安裝後不需保留 Go、OCaml 或原始碼目錄。
- 🚫 **不偽裝支援**：未支援的語法或語意回報含位置的診斷並以非零狀態退出，不產生部分產物。

## 🚀 快速開始

### Windows x64

先安裝 Git for Windows 和 64 位元 Python 3.10 以上版本，在專案根目錄開啟 PowerShell。第一行準備獨立工具鏈，第二行建置編譯器和 SDK 並安裝至目前帳號。

```powershell
.\build.cmd setup
.\build.cmd install
```

重新開啟終端機後，即可從任意目錄呼叫 `gocaml`。以下範例在專案根目錄執行。

```powershell
gocaml --version
gocaml -O2 -o words.exe .\examples\stdlib.go
.\words.exe
```

只在專案內建置可執行 `.\build.cmd`，再呼叫 `.\_windows\bin\gocaml.exe`。編譯器與產物均可直接在 Windows 執行，無須 WSL。

### Linux x86-64

在 Ubuntu 24.04 或 WSL Ubuntu 中進入專案根目錄，執行下列命令。

```sh
# 1. 安裝建置相依套件
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make curl ca-certificates

# 2. 建置編譯器與標準庫 SDK，並安裝到 /usr/local
make -j2 install-system

# 3. 確認安裝並編譯範例
gocaml --version
gocaml -O2 -o /tmp/words examples/stdlib.go
/tmp/words
```

> [!NOTE]
> 建置標準庫 SDK 需要 Linux 版 [Go 1.22.12](../verification/TESTING.md)，Makefile 會優先使用 `~/sdk/go1.22.12/bin`。安裝完成後，編譯 Go 程式只需要 LLVM 18 的 `opt`、`llc`、`clang` 與系統連結器。

[`examples/stdlib.go`](../../examples/stdlib.go) 統計中英文詞頻、排序、編碼為 JSON 並計算 SHA-256：

<table>
<tr>
<th>原始碼</th>
<th>輸出</th>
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
> 雜湊值實際輸出為同一行，此處為排版折行。

## 🧭 目標與非目標

| 🎯 目標 | 🙅 非目標 |
| --- | --- |
| 依 [Go 1.22 規格](https://github.com/golang/go/blob/go1.22.0/doc/go_spec.html) 實作完整語言，以 Go 1.22.12 為參考實作 | 與 gc 產生的 Go 物件檔互鏈。C 邊界在 Windows 使用 Microsoft x64 ABI，在 Linux 使用 System V AMD64 ABI |
| 標準庫以 Go 1.22.12 的 linux/amd64 和 windows/amd64 各自設定 `CGO_ENABLED=0` 的 `go list std` 為基準 | 自舉。編譯器以 OCaml 撰寫，自我編譯不適用 |
| -O0 與 -O2 的輸出、錯誤流和退出狀態都與官方實作一致 | |

> [!IMPORTANT]
> 官方 Go 1.22.12 只用於兩件事：在 SDK 建置階段把固定的標準庫與轉接程式編成 `_stdlib/`，以及作為差分測試的參考實作。使用者原始碼與編譯選項從不交給官方 Go 編譯器。

## 📊 支援狀態

✅ 已支援　🚧 部分支援　❌ 尚未支援

| 類別 | 功能 | 狀態 |
| --- | --- | :---: |
| **型別** | 整數、布林、字串、具名型別 | ✅ |
| | 浮點 | 🚧 |
| | 陣列、切片、map、結構 | 🚧 |
| | 複數 | 🚧 |
| | 泛型、使用者定義介面、型別斷言、通用指標 | ❌ |
| **函式** | 多值傳回、遞迴、方法運算式 | ✅ |
| | 方法（僅值接收者） | 🚧 |
| | 函式常值（不可捕獲外層變數） | 🚧 |
| | 閉包捕獲、可變參數宣告、defer、recover | ❌ |
| **控制流** | if、for、range、switch、標籤 break/continue | ✅ |
| | goto、select | ❌ |
| **並行** | goroutine、channel | ❌ |
| **套件** | 多檔主套件、以 `--package` 指定的原始碼相依套件 | ✅ |
| | 匯入預建 SDK 的所有公開標準庫套件 | 🚧 |
| | go.mod 載入、自動選檔、build tag 篩選 | ❌ |
| **平台** | Windows x64 和 Linux x86-64 | ✅ |
| | 其他作業系統與架構、除錯資訊、增量編譯 | ❌ |

兩個平台都能透過[標準庫 SDK](../stdlib/README.md) 匯入 162 個公開套件。可用的 API 仍受上述語法與型別範圍限制。詳見 [Windows 驗證](../stdlib/PACKAGES.windows.md)、[Linux 驗證](../stdlib/PACKAGES.md)及[已知限制](../design/KNOWN_ISSUES.md)。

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
| 語法分析 | `Lexer`、`Parser` | UTF-8 原始碼轉 AST，在語句與宣告邊界復原，最多回報 10 筆錯誤 |
| 語意分析 | `Sema`、`Scope`、`Expression`、`Statement`、`Term` | 建立作用域、型別檢查、常量求值，降為具型別結構化 IR |
| 型別消除 | `Erase`、`Verify` | 轉為機器表示，保留求值順序與副作用，驗證 IR 不變量 |
| 程式碼生成 | `Llvm` | 產生文字 LLVM IR |
| 最佳化與連結 | `opt`、`llc`、`clang` | 驗證 IR、執行 O2 管線、產生物件檔並連結執行期與 SDK |

原生值使用單執行緒參照計數，標準庫物件由 Go 執行期管理。詳見[架構與記憶體管理](../design/ARCHITECTURE.md)與[技術決策](../design/DECISIONS.md)。

## 📥 安裝

| 範圍 | 安裝或更新 | 移除 | 命令位置 |
| --- | --- | --- | --- |
| Windows 目前帳號 | `.\build.cmd install` | `.\build.cmd uninstall` | `%LOCALAPPDATA%\Programs\gocaml\bin\gocaml.exe` |
| Windows 所有帳號 | `.\build.cmd install-system` | `.\build.cmd uninstall-system` | `%ProgramFiles%\gocaml\bin\gocaml.exe` |
| Linux 所有帳號 | `make install-system` | `make uninstall-system` | `/usr/local/bin/gocaml` |
| Linux 目前帳號 | `make install` | `make uninstall` | `~/.local/bin/gocaml` |

Windows 安裝會更新 PATH。供所有帳號使用時，請先在系統 PATH 準備 WinLibs，或在系統管理員終端機執行 `.\build.cmd setup-system`。詳見[安裝說明](../INSTALL.md)。

Linux 系統安裝以目前帳號建置，只有寫入或移除系統檔案時才使用 `sudo`。個人安裝若找不到命令，請將 `export PATH="$HOME/.local/bin:$PATH"` 加入 `~/.profile`。

<details>
<summary><b>選用 WSL 產生 Linux 執行檔</b></summary>

先在 WSL 執行 `make install-system`，再於 PowerShell 使用下列函式。發行版不是 `Ubuntu` 時請換成實際名稱。

```powershell
function gocaml-linux { wsl.exe -d Ubuntu --exec /usr/local/bin/gocaml @args }
gocaml-linux -O2 -o hello main.go
wsl.exe -d Ubuntu --exec ./hello
```

請使用相對路徑與正斜線。產物是 Linux x86-64 執行檔，須在 Linux 或 WSL 中執行。

</details>

<details>
<summary><b>自訂位置與封裝</b></summary>

```sh
make install PREFIX="$HOME/tools"
make uninstall PREFIX="$HOME/tools"

make install PREFIX=/usr DESTDIR="$PWD/pkg"
```

`PREFIX` 與非空的 `DESTDIR` 都須為絕對路徑。安裝後的 `bin/gocaml` 是指向 `lib/gocaml/gocaml` 的相對連結，SDK 位於 `lib/gocaml/_stdlib/`。一起搬移 `bin` 與 `lib` 即可，編譯器會依實際位置查找 SDK。

</details>

完整說明見[安裝與移除](../INSTALL.md)。

## 🔧 從原始碼建置

| 相依項目 | 用途 |
| --- | --- |
| Windows x64、Git for Windows、Python 3.10+ | 用 `.\build.cmd setup` 準備 OCaml 5.3、Dune、Zarith、Uucp、LLVM 19、MinGW-w64 和 Windows 版 Go 1.22.12 |
| Ubuntu 24.04（含 WSL） | Linux 建置與執行環境 |
| OCaml 4.14、dune、findlib、Zarith、Uucp | 建置 Linux 編譯器 |
| LLVM 18（opt、llc）、clang、gcc、libc6-dev | 產生 Linux 機器碼與連結 |
| Go 1.22.12（原生 amd64） | 只用於建置標準庫 SDK 及執行參考測試 |
| Python 3、make、time | Linux 測試與效能量測 |

Go 的安裝方式見[驗證說明](../verification/TESTING.md)。Makefile 會優先使用 `~/sdk/go1.22.12/bin`。

| 目標 | 說明 |
| --- | --- |
| `.\build.cmd` | 建置 Windows 的 `_windows\bin\gocaml.exe` 與 SDK，另支援 `core`、`stdlib`、`install`、`install-system`、`clean` |
| `make` | 建置編譯器 `./gocaml` 與標準庫 SDK `_stdlib/` |
| `make core` | 只建置編譯器，不需要 Go；此時無法匯入標準庫 |
| `make stdlib` | 只建置標準庫 SDK |
| `make install` / `make install-system` | 建置並安裝，見[安裝](#-安裝) |
| `make clean` | 清除原始碼目錄中的建置產物，不影響已安裝的檔案 |

> [!TIP]
> 不安裝而搬移 `./gocaml` 時，需一併帶著同層的 `_stdlib/`，或以環境變數 `GOCAML_STDLIB` 指向 SDK 目錄。設定 `GOCAML_STDLIB` 時，它優先於安裝位置。編譯器與 SDK 的作業系統須一致。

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
| `-S` | 輸出組合語言 |
| `-c` | 輸出可重定位物件檔 |
| `--package 匯入路徑=檔案.go` | 以原始碼提供相依套件，每個檔案一次，可重複 |
| `-o 路徑` | Windows 的執行檔預設為 `a.exe`，Linux 為 `a.out`。`-o -` 只適用於 `--emit-llvm` 與 `-S` |
| `--version` | 顯示版本 |

同一套件的多個檔案依命令列次序處理。除 `--check` 外，其他模式都需要 main 套件與 main 函式。

</details>

```sh
# 以篩法列出 100 以內的質數
$ gocaml -O2 -o /tmp/sieve examples/sieve.go
$ /tmp/sieve
2 3 5 7 11 13 17 19 23 29 31 37 41 43 47 53 59 61 67 71 73 79 83 89 97
primes: 25

# 各階段輸出
$ gocaml --check examples/sieve.go
$ gocaml --emit-llvm -o - examples/sieve.go
$ gocaml -S -o /tmp/sieve.s examples/sieve.go
$ gocaml -c -o /tmp/sieve.o examples/sieve.go
$ clang /tmp/sieve.o runtime/runtime.c -o /tmp/from-object
```

以原始碼編譯相依套件的例子見[直接編譯原版 unicode/utf16](../stdlib/README.md)。

## 🧪 測試

| 命令 | 內容 |
| --- | --- |
| `.\build.cmd test` / `.\build.cmd test-full` | Windows 單元、安裝、SDK 與差分測試。完整驗證包含後端、ABI、官方範例及逐套件報告 |
| `make test` | 單元測試、CLI、前端差分、執行差分、模糊測試與後端檢查 |
| `make test-install` | 安裝、移除、搬移、重複更新與同名命令保護，並在不含 Go 的 PATH 驗證 -O0 與 -O2 |
| `make test-stdlib` | 標準庫 SDK、轉接層、API 與官方範例 |
| `make bench` | 編譯與執行效能量測 |

測試以 Go 1.22.12 為參考實作，比對兩個最佳化等級的標準輸出、錯誤流與退出狀態。CI 設定見 [ci.yml](../../.github/workflows/ci.yml)，各測試套件與上游專案驗證見[驗證說明](../verification/TESTING.md)與[標準庫差分測試](../stdlib/TESTING.md)。

## 📁 專案結構

<details>
<summary><b>展開目錄說明</b></summary>

```text
gocaml/
├── bin/              命令列介面與執行期嵌入
├── lib/              編譯器本體：lexer、parser、sema、IR、erase、verify、LLVM 生成、套件與標準庫橋接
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

回報問題時請附上：

- 最小 Go 原始碼
- 完整命令與最佳化等級
- gocaml 的輸出與退出狀態
- Go 1.22.12 的預期結果

## 📄 授權

本專案以 [MIT 授權](../../LICENSE) 釋出。

`_stdlib/` 由 Go 1.22.12 標準庫建置而成，Go 原始碼適用其 [BSD 授權](https://github.com/golang/go/blob/go1.22.12/LICENSE)。

---

<div align="center">
<sub>Go 1.22 · OCaml · LLVM · MIT</sub>
</div>
