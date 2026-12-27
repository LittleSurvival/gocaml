# 安裝 gocaml

Windows x64 產生原生 PE32+ 執行檔。Linux x86-64 和 WSL Ubuntu 產生 ELF 執行檔。兩種建置可放在同一份原始碼目錄，請各自使用對應平台的 SDK。

## Windows x64

先安裝 [Git for Windows](https://gitforwindows.org/) 和 [64 位元 Python 3.10 以上版本](https://www.python.org/downloads/windows/)，確認 `git --version` 與 `python --version` 可用。以下命令在專案根目錄的 PowerShell 執行。

```powershell
.\build.cmd setup
.\build.cmd install
```

首次 `setup` 會下載並核對 [opam 2.6.1](https://github.com/ocaml/opam/releases/tag/2.6.1)、[Go 1.22.12](https://go.dev/dl/#go1.22.12) 和 [WinLibs GCC 14.2.0 與 LLVM 19.1.7](https://github.com/brechtsanders/winlibs_mingw/releases/tag/14.2.0posix-12.0.0-ucrt-r3) 的 SHA-256，再由 opam 建置 OCaml 5.3.0、Dune、Zarith 和 Uucp。請預留數 GB 磁碟空間與下載時間。

建立 opam switch 和安裝套件時，建置腳本會優先使用 opam 私有 Cygwin 的 shell，避免 Git Bash 選錯 MinGW 路徑。這項設定只影響建置子程序。若工具目錄含空格，opam 會將套件檔案重新導向磁碟機根目錄下的 `opamroot` 子目錄。若要自行選擇工具存放位置，請將 `GOCAML_TOOLCHAINS` 設為不含空格的絕對路徑。

`install` 會建置編譯器及 SDK，然後將安裝目錄的 `bin` 加入使用者 PATH。重新開啟終端機後即可從任意目錄呼叫。若之前設定過同名 WSL 函式，請先用 `Get-Command gocaml -All` 確認命令來源，必要時移除自己在 `$PROFILE` 裡的舊函式。

```powershell
gocaml --version
gocaml -O2 -o words.exe .\examples\stdlib.go
.\words.exe
```

### Windows 安裝選項

| 範圍 | 安裝或更新 | 移除 | 安裝根目錄 |
| --- | --- | --- | --- |
| 目前帳號 | `.\build.cmd install` | `.\build.cmd uninstall` | `%LOCALAPPDATA%\Programs\gocaml` |
| 所有帳號 | 依下方兩階段步驟建置與安裝 | `.\build.cmd uninstall-system`（系統管理員） | `%ProgramFiles%\gocaml` |
| 自訂目錄，保留原 PATH | `.\build.cmd install --prefix D:\Tools\gocaml` | `.\build.cmd uninstall --prefix D:\Tools\gocaml` | `D:\Tools\gocaml` |

供所有帳號使用時，先以一般帳號執行 `.\build.cmd setup` 和 `.\build.cmd`。接著在同一個專案目錄以系統管理員開啟 PowerShell，執行以下兩行。若系統 PATH 已有相容的 WinLibs，可省略第一行。

```powershell
.\build.cmd setup-system
.\build.cmd install-system --no-build
```

`setup-system` 只在 `%ProgramFiles%\gocaml\toolchains` 準備共用的 WinLibs。`--no-build` 會安裝已建置的產物，並驗證編譯器和 SDK 的 SHA-256。更新前請先關閉正在執行的編譯器。移除會保留無關檔案、原有的 PATH 項目與工具鏈快取。

### Windows 建置與驗證

| 命令 | 用途 |
| --- | --- |
| `.\build.cmd` | 產生 `_windows\bin\gocaml.exe` 和同層的 `_stdlib\` |
| `.\build.cmd core` | 只建置 OCaml 編譯器與內嵌執行期，無須 Go |
| `.\build.cmd stdlib` | 建置 Windows 版固定標準庫及轉接層 |
| `.\build.cmd test` | 原生單元、安裝、SDK 及快速差分測試 |
| `.\build.cmd test-full` | 加入後端、ABI、官方程式、標準庫逐套件檢查及兩種最佳化的[完整驗證](verification/TESTING.md) |
| `.\build.cmd clean` | 清除專案的 `_windows\`，已安裝的檔案不受影響 |

工具鏈預設存放在 `%LOCALAPPDATA%\gocaml\toolchains`。若要變更位置，請在準備工具、建置和使用時設定相同的絕對路徑 `GOCAML_TOOLCHAINS`。安裝後編譯需要保留其中的 `winlibs`，或在 PATH 上提供相容的 `opt.exe`、`llc.exe`、`llvm-link.exe`、`clang.exe`、`ld.lld.exe` 及 MinGW-w64 系統函式庫。產物本身可直接執行。只做 `--check` 無須 LLVM。

已準備原生工具鏈時可略過 `setup`。使用 MinGW 的 64 位元 OCaml switch、Dune 3、Zarith、Uucp、靜態 GMP、WinLibs（含 GCC、Clang、LLD、llvm-ar）及 Windows x64 Go 1.22.12。可用 `$env:GO122` 指定固定版本的 `bin` 目錄。詳細相容性見[已知限制](design/KNOWN_ISSUES.md)。

## Linux x86-64 與 WSL

以下命令在 Ubuntu 24.04 的專案根目錄執行。安裝會建置編譯器和標準庫 SDK，無須先執行 `make`。

### 建置環境

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make curl ca-certificates
```

建置 SDK 需要 Linux 版 [Go 1.22.12](verification/TESTING.md#linux-x86-64)。Makefile 優先使用 `~/sdk/go1.22.12/bin/go`，也可以在目前 shell 的 `PATH` 準備這個版本。安裝後編譯 Go 程式需要 LLVM 18 的 `opt`、`llc`、`llvm-link`、`clang` 和系統連結器，無須保留 Go、OCaml 或專案目錄。

### 選擇安裝範圍

| 範圍 | 建置並安裝或更新 | 移除 | 命令位置 |
| --- | --- | --- | --- |
| 同一台 Linux 或同一個 WSL 發行版的所有帳號 | `make install-system` | `make uninstall-system` | `/usr/local/bin/gocaml` |
| 目前帳號 | `make install` | `make uninstall` | `~/.local/bin/gocaml` |

系統安裝會以目前帳號建置，寫入或移除系統檔案時才使用 `sudo`。個人安裝若找不到命令，請把以下一行加入 `~/.profile` 或對應的 shell 設定檔，並在目前的終端機執行一次。

```sh
export PATH="$HOME/.local/bin:$PATH"
```

可在任何目錄驗證安裝。以下範例會在全新的暫存目錄編譯並執行程式。

```sh
command -v gocaml
gocaml --version
(
    cd "$(mktemp -d)" || exit 1
    printf '%s\n' 'package main' 'import "fmt"' 'func main() { fmt.Println("你好，gocaml") }' > main.go
    gocaml -O2 -o hello main.go && ./hello
)
```

### 選用 WSL 產生 Linux 執行檔

先在 WSL 執行 `make install-system`。若發行版名稱為 `Ubuntu`，可將下列函式加入 PowerShell 的 `$PROFILE`，或直接貼到目前的視窗。其他發行版請把 `Ubuntu` 換成實際名稱。

```powershell
function gocaml-linux { wsl.exe -d Ubuntu --exec /usr/local/bin/gocaml @args }
gocaml-linux --version
gocaml-linux -O2 -o hello main.go
wsl.exe -d Ubuntu --exec ./hello
```

請使用相對路徑與正斜線，例如 `src/main.go`。編譯結果是 Linux x86-64 執行檔，須在 Linux 或 WSL 中執行。

### 自訂位置與封裝

```sh
make install PREFIX="$HOME/tools"
make uninstall PREFIX="$HOME/tools"

make install PREFIX=/usr DESTDIR="$PWD/pkg"
```

`PREFIX` 與非空的 `DESTDIR` 都須為絕對路徑。封裝時，`DESTDIR` 只指定暫存根目錄。以上封裝範例會在 `pkg/usr/bin/gocaml` 建立相對連結，指向 `pkg/usr/lib/gocaml/gocaml`，SDK 位於 `pkg/usr/lib/gocaml/_stdlib/`。請一起搬移 `bin` 和 `lib`，編譯器會依實際位置查找 SDK。若已設定 `GOCAML_STDLIB`，該變數優先。

`make clean` 只清理原始碼目錄中的建置產物。移除時使用原本的安裝範圍與路徑。安裝程式遇到同名的其他命令會停止，移除時會保留無關檔案。
