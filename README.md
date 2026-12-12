# gocaml

以 OCaml 撰寫的 Go 1.22 原生編譯器，目標平台為 Linux x86-64。前端、型別檢查、常量求值、IR 與 LLVM IR 生成均在本專案實作。編譯時使用 LLVM 18 及系統連結器，測試才需要官方 Go。

目前可以編譯單一套件的多個檔案，支援整數、布林、字串、部分陣列、切片、結構、具名型別、值接收者方法、多值傳回、遞迴、range、switch 和帶標籤的迴圈控制。標準庫只提供有限的 fmt.Print 和 fmt.Println。完整範圍見 [已知限制](KNOWN_ISSUES.md) 與 [驗證結果](PROGRESS.md)。

## 建置及執行

在 Ubuntu 24.04 或 Windows 的 WSL Ubuntu 內進入專案目錄。

```sh
sudo apt-get update
sudo apt-get install -y ocaml-nox ocaml-dune ocaml-findlib libzarith-ocaml-dev \
    libuucp-ocaml-dev llvm clang gcc libc6-dev make python3 time ca-certificates
make
./gocaml -O2 -o /tmp/sieve examples/sieve.go
/tmp/sieve
```

範例以埃拉托斯特尼篩法列出 100 以內的 25 個質數。編譯器執行檔已內嵌執行期物件，可移至其他目錄。執行時仍需在 PATH 找到 opt、llc、clang 與系統連結器。產物由 Linux 載入並動態連結 libc。

```sh
./gocaml --check examples/sieve.go
./gocaml --emit-llvm -o - examples/sieve.go
./gocaml -S -o /tmp/sieve.s examples/sieve.go
./gocaml -c -o /tmp/sieve.o examples/sieve.go
clang /tmp/sieve.o runtime/runtime.c -o /tmp/from-object
```

可列出多份同套件檔案，依命令列次序處理。預設 -O0、輸出 a.out。-O2 啟用 LLVM 的標準 O2 管線。--check 也接受非 main 套件。其餘輸出模式需要 main 入口。

## 驗證

安裝 [Go 1.22.12](tests/README.md) 後執行下列命令。若已安裝在 `~/sdk/go1.22.12`，Makefile 會使用該版本。單獨執行 Python 測試前請設定同一版本的 PATH。

```sh
make test
python3 tests_frontend/type_matrix.py
python3 tests/survey.py --json /tmp/gocaml-survey.json
python3 tests/survey.py --negative --json /tmp/gocaml-negative.json
python3 tests/upstream.py --project euler
python3 tests/upstream.py --project collatz
make bench
```

[驗證說明](tests/README.md) 列出負例、上游篩選、模糊測試與重現方式。[架構](ARCHITECTURE.md)、[技術決策](DECISIONS.md)、[效能紀錄](BENCHMARKS.md) 及 [工作清單](TASKS.md) 記錄目前的工程狀態。
