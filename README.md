# gocaml

以 OCaml 撰寫的 Go 1.22 原生編譯器，目標平台為 Linux x86-64。前端、型別檢查、常量求值、IR 與 LLVM IR 生成均在本專案實作。編譯使用者程式使用 LLVM 18 及系統連結器。官方 Go 1.22.12 用於預建標準庫和參考測試。

可指定多檔與相依套件，支援整數、浮點、布林、字串、部分陣列、切片、map、結構、值接收者、多值傳回、遞迴、非捕獲函式常值、range 和 switch。預建 SDK 支援此目標下所有公開標準庫套件的匯入，API 仍受型別與語法範圍限制。見 [標準庫支援](STDLIB.md)、[逐套件驗證](tests/stdlib/PACKAGES.md) 與 [已知限制](KNOWN_ISSUES.md)。

## 建置及執行

在 Ubuntu 24.04 或 Windows 的 WSL Ubuntu 內進入專案目錄。請先準備 [Go 1.22.12](tests/README.md)，Makefile 會優先使用 `~/sdk/go1.22.12/bin`。只建置不依賴 Go 的核心可用 `make core`。

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make python3 time ca-certificates
make -j2
./gocaml -O2 -o /tmp/words examples/stdlib.go
/tmp/words
./gocaml -O2 -o /tmp/sieve examples/sieve.go
/tmp/sieve
```

第一個範例統計中英文詞頻、排序、編碼為 JSON 並計算 SHA-256。第二個以篩法列出 100 以內的 25 個質數。移動 `gocaml` 時一併帶著同層的 `_stdlib/` 或用 `GOCAML_STDLIB` 指向該目錄。編譯時 PATH 須有 opt、llc、clang 與系統連結器。產物可直接在相容 Linux 系統上執行。

```sh
./gocaml --check examples/sieve.go
./gocaml --emit-llvm -o - examples/sieve.go
./gocaml -S -o /tmp/sieve.s examples/sieve.go
./gocaml -c -o /tmp/sieve.o examples/sieve.go
clang /tmp/sieve.o runtime/runtime.c -o /tmp/from-object
```

可列出多份同套件檔案，依命令列次序處理。相依套件每個檔案使用一次 `--package 匯入路徑=檔案.go`，例如 [直接編譯原版 unicode/utf16](STDLIB.md)。預設 -O0、輸出 a.out。-O2 啟用 LLVM 的標準 O2 管線。--check 也接受非 main 套件。其餘輸出模式需要 main 入口。

## 驗證

安裝 [Go 1.22.12](tests/README.md) 後執行下列命令。若已安裝在 `~/sdk/go1.22.12`，Makefile 會使用該版本。單獨執行 Python 測試前請設定同一版本的 PATH。

```sh
make test
make test-stdlib
python3 tests_frontend/type_matrix.py
python3 tests/survey.py --json /tmp/gocaml-survey.json
python3 tests/survey.py --negative --json /tmp/gocaml-negative.json
python3 tests/upstream.py --project euler
python3 tests/upstream.py --project collatz
make bench
```

[驗證說明](tests/README.md) 列出負例、上游篩選、模糊測試與重現方式。[架構](ARCHITECTURE.md)、[技術決策](DECISIONS.md)、[效能紀錄](BENCHMARKS.md) 及 [工作清單](TASKS.md) 記錄目前的工程狀態。
