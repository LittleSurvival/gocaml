# 標準庫支援

目標為 Go 1.22.12、GOAMD64=v1。按平台查詢 [Windows x64](PACKAGES.windows.md) 或 [Linux x86-64](PACKAGES.md) 逐套件清單，確認實際通過的程式與官方範例。兩份 SDK 不可互換。測試方式見[標準庫驗證](TESTING.md)。

## 預建 SDK

Windows 依[安裝說明](../INSTALL.md)完成工具準備後，在 PowerShell 執行下列命令。

```powershell
.\build.cmd
.\_windows\bin\gocaml.exe -O2 -o _windows\words.exe examples\stdlib.go
.\_windows\words.exe
```

Linux 使用 Makefile。

```sh
export PATH="$HOME/sdk/go1.22.12/bin:$PATH"
make -j2 all
./gocaml -O2 -o /tmp/words examples/stdlib.go
/tmp/words
```

[詞頻範例](../../examples/stdlib.go) 會印出排序後的詞彙、JSON 及摘要。

```text
Go, OCaml, 台灣
{"Go":3,"OCaml":1,"台灣":2}
sha256=0f9037d198da83aae7fdec7c15d72cbe69f068f495bdf249b4c8ad919b2c7898
```

Linux 的 `make stdlib` 與 Windows 的 `.\build.cmd stdlib` 會從官方工具鏈取得公開簽章，把固定轉接程式和標準庫建成 C archive。這一步需要對應平台的 Go 1.22.12 與 C 編譯器。SDK 目錄包含 `catalog.tsv`、`catalog-cgo.tsv`、`libgocamlstd.a`。可將它們與 gocaml 一同複製到沒有 Go 的機器，保留預設的同層 `_stdlib/` 或設定 `GOCAML_STDLIB`。編譯器不會生成 Go 程式碼或呼叫 Go 編譯器。連結產物包含預建的 Go 執行期，執行時不需要 SDK。

Linux 手動連結與選用 `CGO_ENABLED=1` 範例：

```sh
./gocaml -O2 -c -o /tmp/words.o examples/stdlib.go
clang /tmp/words.o runtime/runtime.c _stdlib/libgocamlstd.a -pthread -lm -ldl -o /tmp/words
CGO_ENABLED=1 ./gocaml -o /tmp/handle integration/sdk/cgo.go
/tmp/handle
```

## 直接編譯套件來源

若有 `--package` 指定的來源，OCaml 前端會直接處理該套件。每個檔案各給一次選項。以下命令使用空白 SDK，只有取得原始碼目錄時會查詢 Go 安裝位置。

```sh
make core
root=$(go env GOROOT)
empty=$(mktemp -d)
GOCAML_STDLIB="$empty" ./gocaml -O2 \
    --package "unicode/utf16=$root/src/unicode/utf16/utf16.go" \
    -o /tmp/utf16 tests/stdlib/calls/unicode_utf16.go
/tmp/utf16
GOCAML_STDLIB="$empty" ./gocaml -O2 \
    --package "unicode/utf8=$root/src/unicode/utf8/utf8.go" \
    -o /tmp/utf8 tests/stdlib/calls/unicode_utf8.go
/tmp/utf8
```

[來源驗證](../../integration/source_packages.py) 核對兩份 GOROOT 原始檔雜湊、函式清單、邊界與隨機輸入、兩個最佳化層級，以及 LLVM IR 中沒有標準庫轉接呼叫。另測多檔、匯入別名、共用依賴、初始化次序、匯入循環和未公開名稱。

## Windows x64 驗證結果

| 層級 | 本地結果 |
| --- | --- |
| 基準清單 | CGO_ENABLED=0 下 `go list std` 共 290 個套件，162 個公開、110 個 internal、18 個 vendor |
| 匯入 | 162 個公開套件逐一通過 `--check`。gocaml -O0、-O2 及 Go 外部連結版本均可同時匯入並執行。Go 內部連結的失敗另記於[驗證說明](TESTING.md) |
| 實際行為 | 183 份呼叫涵蓋 159 個套件，20 份常量、49 份定位反例，252 份全過。runtime/race、time/tzdata 與只有 doc.go 的 log/syslog 僅驗證匯入及初始化 |
| 目標平台 | 另驗證 UTF-16 轉換與內嵌 NUL、中文和表情符號檔名、讀寫與刪除檔案、磁碟機路徑及 runtime/cgo |
| 官方範例 | 19 個套件的 25 個原版 Example 函式均通過兩層最佳化 |
| 套件原始碼 | 1,334 份 GoFiles 分屬 287 包，其中 24 包通過靜態檢查，另 3 包無 GoFiles。通過者含 20 個 internal、1 個 vendor、log/syslog 的 doc.go，以及在空 SDK 下直接編譯並驗證的 unicode/utf8、unicode/utf16 |

## Linux x86-64 驗證結果

| 層級 | 本地結果 |
| --- | --- |
| 基準清單 | CGO_ENABLED=0 下 `go list std` 共 288 個套件，162 個公開、108 個 internal、18 個 vendor |
| 匯入 | 162 個公開套件逐一通過 `--check`，全部一起匯入的空白程式在 Go、gocaml -O0、-O2 均成功連結與執行 |
| 實際行為 | 184 份呼叫涵蓋 160 個套件，另有 21 份常量、47 份定位反例，252 份全過。runtime/race 與 time/tzdata 沒有可直接呼叫的公開 API，僅驗證匯入及初始化 |
| 選用套件 | `CGO_ENABLED=1` 另測 runtime/cgo 的 NewHandle、Value、Delete，未支援使用者的 import "C" |
| 官方範例 | [25 個原版 Example 函式](../../tests/stdlib_examples.py) 跨 19 個套件，保留本體與 Output 註解，兩層最佳化逐一比對 Go |
| 套件原始碼 | 285 個有 GoFiles 的套件中 20 個通過靜態檢查，含 2 個公開、17 個 internal、1 個 vendor。另 3 個無 GoFiles。兩個公開套件 unicode/utf8、unicode/utf16 已直接編譯並執行，共測 21 個公開函式 |

## 能力邊界

- Linux 基準目錄包含 1,766 個一般函式、3,995 筆接收者與方法、4,654 個常量、456 個變數、1,101 個型別。Windows 各有 1,767、4,008、3,409、460 及 1,113 筆。兩平台都有 42 個泛型函式的 519 個固定實例。目錄筆數只描述可查得的簽章。未實作任意泛型具體化，未逐一執行所有 API。
- 可使用部分具名型別、物件方法、欄位、錯誤、介面、整數或字串鍵 map、字串和浮點切片、非捕獲回呼、部分解碼函式的同步回寫。見 [整合案例](../../integration/sdk/interop.go)。指標、閉包、並行、任意介面實作與反射型別仍受限，詳見 [已知限制](../design/KNOWN_ISSUES.md)。
- 目前一併連結並初始化整份 SDK，可能額外註冊 HTTP 處理器、圖像格式與時區資料，並增加產物大小和啟動時間。個別 API 的動態派發及跨語言轉換也有成本，見 [效能紀錄](../verification/BENCHMARKS.md)。
- Linux 以 `make test-stdlib` 重建並驗證 SDK、獨立來源、ABI、官方範例及逐套件案例，報告在 `_build/stdlib-{api,examples,survey}.json`；確認變動後可用 `python3 tests/stdlib_report.py --output docs/stdlib/PACKAGES.md` 重建清單。Windows 對應命令為 `.\build.cmd test-full`，報告在 `_windows\stdlib-{api,examples,survey}.json`，清單以 `python -X utf8 tests\stdlib_report.py --output docs\stdlib\PACKAGES.windows.md` 重建。完整標準庫原始碼建置與所有上游測試仍未通過。
