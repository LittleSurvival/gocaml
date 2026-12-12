# 安裝 gocaml

支援 Linux x86-64，包含 Windows 上的 WSL Ubuntu。以下命令在 Ubuntu 24.04 的專案根目錄執行。安裝會建置編譯器和標準庫 SDK，無須先執行 `make`。

## 建置環境

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make curl ca-certificates
```

建置 SDK 需要 Linux 版 [Go 1.22.12](verification/TESTING.md)。Makefile 優先使用 `~/sdk/go1.22.12/bin/go`，也可以在目前 shell 的 `PATH` 準備這個版本。安裝後編譯 Go 程式需要 LLVM 18 的 `opt`、`llc`、`clang` 和系統連結器，無須保留 Go、OCaml 或專案目錄。

## 選擇安裝範圍

| 使用者 | 建置並安裝或更新 | 移除 | 命令位置 |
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

## 從 Windows PowerShell 使用

先在 WSL 執行 `make install-system`。若發行版名稱為 `Ubuntu`，可將下列函式加入 PowerShell 的 `$PROFILE`，或直接貼到目前的視窗。其他發行版請把 `Ubuntu` 換成實際名稱。

```powershell
function gocaml { wsl.exe -d Ubuntu --exec /usr/local/bin/gocaml @args }
gocaml --version
gocaml -O2 -o hello main.go
wsl.exe -d Ubuntu --exec ./hello
```

請使用相對路徑與正斜線，例如 `src/main.go`。編譯結果是 Linux x86-64 執行檔，須在 Linux 或 WSL 中執行。

## 自訂位置與封裝

```sh
make install PREFIX="$HOME/tools"
make uninstall PREFIX="$HOME/tools"

make install PREFIX=/usr DESTDIR="$PWD/pkg"
```

`PREFIX` 與非空的 `DESTDIR` 都須為絕對路徑。封裝時，`DESTDIR` 只指定暫存根目錄。以上封裝範例會在 `pkg/usr/bin/gocaml` 建立相對連結，指向 `pkg/usr/lib/gocaml/gocaml`，SDK 位於 `pkg/usr/lib/gocaml/_stdlib/`。請一起搬移 `bin` 和 `lib`，編譯器會依實際位置查找 SDK。若已設定 `GOCAML_STDLIB`，該變數優先。

`make clean` 只清理原始碼目錄中的建置產物。移除時使用原本的安裝範圍與路徑。安裝程式遇到同名的其他命令會停止，移除時會保留無關檔案。
