# 驗證

在 Linux amd64、Python 3.10+、Go 1.22.12、LLVM 18 與已建置的 gocaml 上從專案根目錄執行。使用支援 pidfd 的 Linux 核心。測試工具在獨立暫存目錄限制 CPU、記憶體、檔案與輸出大小，並以 process group 限時終止。它沒有隔離網路或檔案權限，僅供受信任案例使用。

## 差分與上游案例

```sh
python3 tests/verify.py --suite core --suite challenge --suite semantic --suite official --fuzz 12
python3 tests/survey.py --json /tmp/gocaml-survey.json
```

- `--reference-only` 單獨驗證 Go oracle。`--filter NAME` 篩選案例，`--seed N` 控制整數文法生成。生成式只使用純運算、非零除數，另檢查加零的恆等關係。以 Go 1.22 linux/amd64 的 print 格式與 stderr 作相容性比較，[Go 規格](https://go.dev/ref/spec#Bootstrapping) 容許實作差異。
- 正例須通過 `--check`、-O0、-O2，並逐位元組比較兩路輸出及退出狀態。反例須同時被 Go build 及 gocaml 拒絕，具有檔名、正行欄號且未產生檔案。訊息文字與位置可因診斷策略不同而有差異。
- `official` 固定取自 Go 原始碼的 [testdir](https://go.dev/src/cmd/internal/testdir/testdir_test.go)，可用 `GOCAML_GO_TESTDIR` 指到對應版 test/。另執行並比較合併輸出與原版 .out，缺少 .out 時期望空輸出。編譯器提示如 noinline 不作程式碼形狀驗收。
- `survey.py` 僅探索 Go 1.22 測試目錄中首行為單純 `// run` 或 `// compile` 且無建置條件的檔案，執行 `--check`，統計第一筆拒絕原因。正常拒絕保留在統計中，逾時、崩潰、未定位失敗會使工具報錯。接受件數不能代表規格覆蓋率。
- 失敗存於 `tests/failures/`。單檔自有正例另以[差分縮減](https://www.st.cs.uni-saarland.de/dd/)嘗試最多 30 次刪行，每次要求 Go 仍接受、執行正常、失敗階段一致。修復時先確認原因並將重現檔放回對應版本控制的案例目錄。

## 整數 range 的參考版本

執行 `go version` 及 `python3 tests/verify.py --suite range --no-reduce`。[Go 1.22 的位移規則](https://github.com/golang/go/blob/go1.22.2/doc/go_spec.html#L4422-L4424) 要求依左運算元所在的上下文決定非定值位移的型別。若 `i` 已宣告為 uint8、`n := 8`，則 `for i = range 1 << n` 的上限應以 uint8 計算，結果是零。

[1.22.4 的型別檢查](https://github.com/golang/go/blob/go1.22.4/src/go/types/stmt.go) 仍僅針對常量處理整數 range，[1.22.5](https://github.com/golang/go/blob/go1.22.5/src/go/types/stmt.go) 已改用所有整數 range 運算式。Linux amd64 實測 1.22.2 有 4 項分歧，signed_shift、unsigned_shift 的迭代次數不同，addition_overflow、negative_unsigned_shift 漏報錯誤。1.22.12 全部 7 份與 gocaml 兩層最佳化一致。舊版差異保留為失敗，不覆寫預期值。

## 覆蓋導引變異

```sh
d=$(mktemp -d)
OCAMLPARAM='_,afl-instrument=1' dune build --build-dir "$d" bin/main.exe
python3 tests/mutate.py --compiler "$d/default/bin/main.exe" --trials 512 --seed 1729
```

採用 [OCaml 4.14 的 AFL instrumentation](https://ocaml.org/manual/4.14/afl-fuzz.html) 與 [64 KiB 共用記憶體](https://github.com/ocaml/ocaml/blob/4.14/runtime/afl.c)。保留探索到新 bitmap 位置的樣本，進行詞元替換、插入、刪除與位元翻轉。接受時要求 LLVM verifier 及 Go build 通過，拒絕時要求定位診斷。變異程式不執行。bitmap 可能碰撞，位置數不等於分支覆蓋率。

## 固定版本實驗

```sh
python3 tests/upstream.py --fetch-only
python3 tests/upstream.py --offline --project euler
python3 tests/upstream.py --offline --project goawk
```

下載可在 Windows 用 `python` 完成，其餘在 Linux 執行。工具逐次檢查 SHA-256，原始碼只留於未追蹤快取。

- [go-euler 的獨立程式 48.go](https://github.com/hermanschaaf/go-euler/blob/b817538360935373b9a23fa409690840368e1c1d/48.go) 使用 Python 模冪另算數學預期。驗收範圍僅此單檔。
- [GoAWK v1.28.0](https://github.com/benhoyt/goawk/tree/7f4905588acb85c33b31dcd09e49b6224a91293b) 需要 gawk。參考組以 Go 建置完整模組的 CLI、執行原始碼記載的欄位加總範例及 `go test -count=1 ./...`。gocaml 對主套件 goawk.go 嘗試兩種最佳化，若能連結則執行同一範例並將執行檔交給上游 CLI 測試的 `-goawk` 參數。上游測試驅動仍由 Go 建置。任一建置或測試失敗皆回報非零。
