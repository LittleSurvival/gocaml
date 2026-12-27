# 驗證

## Windows x64

按[安裝說明](../INSTALL.md)準備好 Git 與 Python 3.10 以上的 x64 版本。從專案根目錄執行。

```powershell
.\build.cmd setup
.\build.cmd test
.\build.cmd test-full
```

快速測試會建置原生編譯器和 SDK，執行 Dune 單元測試、SDK 綁定檢查、安裝、CLI、Windows 平台與 panic 案例、核心測試、部分標準庫案例及聯合匯入。安裝測試在暫存目錄建立檔案，檢查 NTFS 權限繼承，模擬 HKCU、HKLM 和桌面通知，不修改正式 PATH。

完整測試涵蓋後端 ABI、PE32+、COFF、主控台、管線位元組、官方 compile 和 run 案例、隨機程式、[逐套件報告](../stdlib/PACKAGES.windows.md)、原版 Example 及空 SDK 原始碼編譯。固定使用 Windows 版 Go 1.22.12。官方工具以絕對路徑執行，候選編譯器和產物的測試 PATH 排除 Go。標準庫的聯合連結例外及報告位置見[標準庫驗證](../stdlib/TESTING.md)。

共用差分執行器在 Windows 使用 Job Object，限制建置和執行程序的記憶體、時間與輸出。它只能處理受信任案例，沒有隔離檔案權限或網路。下列命令可在建置後單獨執行。

```powershell
python -X utf8 tests\windows.py
python -X utf8 tests\verify.py --suite compile
python -X utf8 tests\upstream.py --project euler
python -X utf8 tests\upstream.py --project collatz
python -X utf8 bench\run.py --repeats 3 --jobs 2 --json _windows\bench.json
```

## Linux x86-64

在 Linux amd64、Python 3.10+、Go 1.22.12、LLVM 18 與已建置的 gocaml 上從專案根目錄執行。使用支援 pidfd 的 Linux 核心。測試工具在獨立暫存目錄限制 CPU、記憶體、檔案與輸出大小，並以 process group 限時終止。它沒有隔離網路或檔案權限，僅供受信任案例使用。

執行 `make test-stdlib` 驗證 [標準庫與原版套件來源](../stdlib/README.md)。[逐套件結果](../stdlib/PACKAGES.md) 由相同編譯器與 SDK 的報告產生，[差分說明](../stdlib/TESTING.md) 列出篩選、執行和重現方式。

若系統版本較舊，可依[下載頁](https://go.dev/dl/#go1.22.12)在獨立目錄準備參考工具鏈。以下設定限目前的 shell。

```sh
d=$(mktemp -d)
curl -fsSL https://go.dev/dl/go1.22.12.linux-amd64.tar.gz -o "$d/go.tgz"
echo "4fa4f869b0f7fc6bb1eb2660e74657fbf04cdd290b5aef905585c86051b34d43  $d/go.tgz" | sha256sum -c - &&
    tar -C "$d" -xzf "$d/go.tgz" && export PATH="$d/go/bin:$PATH"
go version
```

## Mini Go

Linux 執行 `make test-minigo`。Windows 執行 `.\build.cmd test-minigo`。[命令列測試](../../integration/minigo_cli.py) 會隔離 Go 和 SDK，驗證參數、分階段檢查、有號整數邊界、兩行診斷、退出碼、中文路徑及出錯時保留既有的組合語言檔案。預設與 `--debug` 的輸出都會交給 GCC 連結並執行，Linux 另測 `-no-pie`。

## 原生指標與組合語言

`make test` 與 `.\build.cmd test-full` 會比對 [pointer_cells.go](../../tests_backend/pointer_cells.go) 的輸出，涵蓋跨函式取址、巢狀欄位、循環、平行指派和迴圈中變數的位址。Linux 也會在 AddressSanitizer 下執行產物。

[獨立連結測試](../../integration/standalone.py) 會在沒有 Go 的 PATH 下測試兩種最佳化等級，以 GCC 連結 `-S` 產物，核對輸出、錯誤訊息和退出碼。Linux 加測 `-no-pie`。僅使用原生執行期的程式也可在 Linux 以以下方式單獨驗證。

```sh
make core
./gocaml -O2 -S tests/structs/valid/linked.go -o _build/linked.s
gcc _build/linked.s -o _build/linked
_build/linked
```

## 差分與上游案例

`make test-install` 會在暫存目錄測試[安裝與移除](../INSTALL.md)、搬移、重複更新、缺檔後重試及同名命令保護。它也會在不含 Go 的 PATH 從專案外編譯使用標準庫的程式，並檢查 `-O0` 與 `-O2` 的執行結果。

單獨執行 Python 測試前，請先確認 PATH 中的 Go 版本為 1.22.12。以下命令涵蓋核心回歸、標準庫、型別矩陣、上游專案和[效能量測](BENCHMARKS.md)。

```sh
make test
make test-install
make test-stdlib
python3 tests_frontend/type_matrix.py
python3 tests/upstream.py --project euler
python3 tests/upstream.py --project collatz
make bench
```

若要分別執行各組差分測試或取得官方案例的診斷報告，可使用下列命令。

```sh
python3 tests/verify.py --suite core --suite challenge --suite semantic --suite official --suite range --fuzz 12
python3 tests/verify.py --suite compile
python3 tests/verify.py --suite named
python3 tests/verify.py --suite slices
python3 tests/verify.py --suite structs
python3 tests/verify.py --suite methods
python3 tests/verify.py --filter fuzz/ --slice-fuzz 96 --fuzz 72 --seed 314159 --jobs 6
python3 tests/survey.py --json /tmp/gocaml-survey.json
python3 tests/survey.py --negative --json /tmp/gocaml-negative.json
```

- `--reference-only` 單獨驗證 Go oracle。`--filter NAME` 篩選案例，`--seed N` 控制整數文法生成。生成式只使用純運算、非零除數，另檢查加零的恆等關係。以 Go 1.22 linux/amd64 的 print 格式與 stderr 作相容性比較，[Go 規格](https://go.dev/ref/spec#Bootstrapping) 容許實作差異。
- 正例須通過 `--check`、-O0、-O2，並逐位元組比較兩路輸出及退出狀態。反例須同時被 Go build 及 gocaml 拒絕，具有檔名、正行欄號且未產生檔案。訊息文字與位置可因診斷策略不同而有差異。
- `official` 固定取自 Go 原始碼的 [testdir](https://go.dev/src/cmd/internal/testdir/testdir_test.go)，可用 `GOCAML_GO_TESTDIR` 指到對應版 test/。`official-run.txt` 中的 `// run` 會另執行並比較合併輸出與原版 .out，缺少 .out 時期望空輸出。其中 issue12411 與 abi/ 三份案例有 !386、!wasm 條件，僅驗證 linux/amd64 的可觀察行為。noinline、registerparams 等 gc 提示或 dwarf/linedirectives.go 的除錯資訊未驗證。
- `official/build/` 的 6 項（bug110、bug155、issue5002、issue5841、issue60582、issue64826）上游僅要求 `// build`。本專案對這些可獨立執行的程式額外比較輸出及退出狀態，未將它們計入上游 `// run`。
- `slices` 對照整數、位元組與布林切片的別名、長度與容量、複製與覆寫。append 需要配置新儲存空間時只檢查結果、長度及與原切片的獨立性，不比較擴充後容量或位址。
- `structs` 檢查欄位順序、具名及匿名型別、整體複製、函式傳值、字串欄位生命週期、空白欄位運算式副作用與非法指派。
- `methods` 比對值接收者、方法運算式、初始化順序、別名與跨檔案呼叫。執行 `python3 tests_frontend/type_matrix.py` 可另檢查接收者與名稱衝突等組合。
- `--slice-fuzz N` 生成 N 個含 20 步操作的程式。由 Python 另以串列、偏移、長度與容量模擬共享儲存，逐步核對所有切片的內容與 copy 的回傳值。需要重配時會立即以三索引切片把容量限制到新長度，避免後續操作依賴實作選擇。模型與 Go 的輸出必須先相符，才進入兩種最佳化的差分測試。
- `compile` 依 `official-compile.txt` 固定檔案執行上游 `// compile` 的 `go tool compile -e -p=p` 並提供 fmt 匯入設定。gocaml 僅執行 `--check`，不列入原生執行數。`named` 另驗證型別定義及別名與對應錯誤。
- `survey.py` 僅探索 Go 1.22 測試目錄中首行為單純 `// run` 或 `// compile` 且無建置條件的檔案，執行 `--check`，統計第一筆拒絕原因。正常拒絕保留在統計中，逾時、崩潰、未定位失敗會使工具報錯。接受件數不能代表規格覆蓋率。
- `--negative` 改掃無建置條件、首行為 `// errorcheck` 且有 ERROR 註記的檔案。接受具有一般 ERROR 註記的檔案會報錯，僅有 GC_ERROR 或 GCCGO_ERROR 的檔案單獨統計。尚未逐一比對上游診斷規則，拒絕也可能來自未支援的語法。
- 失敗存於 `tests/failures/`。單檔自有正例另以[差分縮減](https://www.st.cs.uni-saarland.de/dd/)嘗試最多 30 次刪行，每次要求 Go 仍接受、執行正常、失敗階段一致。修復時先確認原因並將重現檔放回對應版本控制的案例目錄。

上游 [solitaire.go](https://github.com/golang/go/blob/go1.22.12/test/solitaire.go) 明示輸出量過大，僅要求建置。此檔獨立驗證連結，未列入執行案例。

```sh
src="$(go env GOROOT)/test/solitaire.go"
out=$(mktemp -d)
go build -o "$out/go" "$src"
./gocaml -O0 -o "$out/O0" "$src"
./gocaml -O2 -o "$out/O2" "$src"
file "$out/go" "$out/O0" "$out/O2"
```

## 整數 range 的參考版本

執行 `go version` 及 `python3 tests/verify.py --suite range --no-reduce`。[Go 1.22 的位移規則](https://github.com/golang/go/blob/go1.22.2/doc/go_spec.html#L4422-L4424) 要求依左運算元所在的上下文決定非定值位移的型別。若 `i` 已宣告為 uint8、`n := 8`，則 `for i = range 1 << n` 的上限應以 uint8 計算，結果是零。

[1.22.4 的型別檢查](https://github.com/golang/go/blob/go1.22.4/src/go/types/stmt.go) 仍僅針對常量處理整數 range，[1.22.5](https://github.com/golang/go/blob/go1.22.5/src/go/types/stmt.go) 已改用所有整數 range 運算式。Linux amd64 實測 1.22.2 有 4 項分歧，signed_shift、unsigned_shift 的迭代次數不同，addition_overflow、negative_unsigned_shift 漏報錯誤。1.22.12 全部 7 份與 gocaml 兩層最佳化一致。舊版差異保留為失敗，不覆寫預期值。

## 覆蓋導引變異

```sh
d=$(mktemp -d)
OCAMLPARAM='_,afl-instrument=1' dune build --build-dir "$d" bin/main.exe
python3 tests/mutate.py --compiler "$d/default/bin/main.exe" --trials 512 --seed 1729
python3 tests/mutate.py --compiler "$d/default/bin/main.exe" --deep --trials 512 --seed 20261212
```

採用 [OCaml 4.14 的 AFL instrumentation](https://ocaml.org/manual/4.14/afl-fuzz.html) 與 [64 KiB 共用記憶體](https://github.com/ocaml/ocaml/blob/4.14/runtime/afl.c)。保留探索到新 bitmap 位置的樣本，進行詞元替換、插入、刪除與位元翻轉。接受時要求 -O0 和 -O2 兩種 IR 都通過 LLVM verifier，且 Go build 通過，拒絕時要求定位診斷。變異程式不執行。bitmap 可能碰撞，位置數不等於分支覆蓋率。

`--deep` 擴充具名型別、range、切片、結構與方法的種子。每五輪選一次已成功產生 IR 的樣本，嘗試以同類詞元取代數值、型別、運算子或內建函式，增加語意與後端路徑的探索機會。

## 固定版本實驗

```sh
python3 tests/upstream.py --fetch-only
python3 tests/upstream.py --offline --project euler
python3 tests/upstream.py --offline --project collatz
python3 tests/upstream.py --offline --project goawk
```

Windows 請將 `python3` 改為 `python -X utf8`。工具逐次檢查 SHA-256，原始碼只留於未追蹤快取。GoAWK 的完整上游測試還需要 `gawk` 和 `sh`，標準 Windows 測試 PATH 未包含這兩個工具。額外加入 opam 的 Cygwin 工具後，`interp` 的引號處理仍與上游預期不符。

- go-euler 的兩份獨立程式分開驗證。[48.go](https://github.com/hermanschaaf/go-euler/blob/b817538360935373b9a23fa409690840368e1c1d/48.go) 以 Python 模冪另算預期。[14.go](https://github.com/hermanschaaf/go-euler/blob/b817538360935373b9a23fa409690840368e1c1d/14.go) 以百萬項切片及遞迴尋找最長 Collatz 序列，另以 Python 迭代驗算。驗收範圍僅此兩個單檔。
- [GoAWK v1.28.0](https://github.com/benhoyt/goawk/tree/7f4905588acb85c33b31dcd09e49b6224a91293b) 需要 gawk。參考組以 Go 建置完整模組的 CLI、執行原始碼記載的欄位加總範例及 `go test -count=1 ./...`。gocaml 對主套件 goawk.go 嘗試兩種最佳化，若能連結則執行同一範例並將執行檔交給上游 CLI 測試的 `-goawk` 參數。上游測試驅動仍由 Go 建置。任一建置或測試失敗皆回報非零。
