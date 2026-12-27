# 開發紀錄

## 原生指標與獨立組合語言，2026-12-28

本機 main。原生指標支援 `new`、取址、解參照、巢狀欄位、間接遞迴結構與 nil 檢查。指標可以跨函式保留欄位位址，配置的空間在程式結束時回收。[設計取捨](../design/DECISIONS.md)與[限制](../design/KNOWN_ISSUES.md)另列。

- Ubuntu 24.04 的 `make test` 和 Windows x64 的 `.\build.cmd test-full` 均通過 83 個編譯檢查及 353 個 Go 對 `-O0`、`-O2` 差分案例。兩平台各通過 252 個標準庫案例、25 個官方範例及兩個 go-euler 程式。[指標案例](../../tests_backend/pointer_cells.go)也通過 Linux 產物的 AddressSanitizer 檢查。Linux 另通過安裝、標準庫、型別矩陣、509 個官方負例及兩輪各 512 次變異測試。標準庫測試曾在 WSL2 核心等待 `gc.go` 的程序退出，重跑整套通過，原因尚未確認。
- 兩平台以不含 SDK 的編譯器檢查外部課程測資，109 個型別案例均符合預期。34 個正常程式在兩個最佳化等級的執行檔及 GCC 連結產物均與 Go 1.22.12 的標準輸出一致，另有兩個預期的執行期錯誤。Linux 另以 `Parser.parse_all ~signed_literals:true` 檢查 154 個語法案例。這些結果未涵蓋課程指定的命令列介面。可在專案內重跑的[獨立連結測試](../verification/TESTING.md#原生指標與組合語言)包含 nil 寫入的求值次序。

## Windows 原生建置與安裝，2026-12-12

本機 main。新增[原生 Windows x64 建置及全域安裝](../INSTALL.md)。以 Windows 11 x64、Python 3.14、OCaml 5.3.0、WinLibs LLVM 19.1.7、Go 1.22.12 驗證。編譯器與產物都採用 PE32+，`-c` 產生 AMD64 COFF。Linux 維持 ELF。Windows 版不需要 WSL。

- 只提供 Git、Python 和 Windows 系統工具，執行 `.\build.cmd setup`、`.\build.cmd test`、`.\build.cmd test-full`。在含中文與空格的新目錄重跑，編譯器、兩個 catalog 與 SDK 靜態庫 SHA-256 一致。用不同的工具快取另測 opam 根目錄含空格時的重新導向。
- 以 `.\build.cmd install --prefix <暫存目錄>` 安裝，清除專案建置目錄後以已安裝的編譯器建置 `examples/stdlib.go`。PATH 只保留安裝目錄及 System32，LLVM 由工具快取提供。執行 `.\build.cmd uninstall --prefix <暫存目錄>` 後，獨立執行檔仍輸出相同的詞頻、JSON 與 SHA-256。驗證了 NTFS 讀取與執行權限繼承，使用者及系統 PATH 以模擬登錄驗證。尚未做兩個實體帳號的系統安裝。
- 前端核對 24,088 個詞元及 28,914 個型別案例，保留 1 項大陣列限制與 14 項 go/types 差異。官方負例 490 + 19 均拒絕，compile 83/83，Go 對 -O0、-O2 差分 343/343。後端 59 個程式各兩種最佳化，另含 9 個不合法 ABI 描述符、主控台及管線輸出。修正 literal nil 和只在回傳值出現的介面導致的連結失敗。
- [Windows 標準庫清單](../stdlib/PACKAGES.windows.md)中 162/162 公開套件可匯入。API 案例 183 份涵蓋 159 包，常量 20 份、反例 49 份，合計 252/252。官方 Example 25/25。官方 Go 關閉 cgo 的聯合連結失敗已縮至 runtime/race，保留原錯誤，另以外部連結比對。其餘 161 包的聯合程式以 CGO_ENABLED=0 通過。
- 直接檢查 Windows 標準庫 1,334 份 GoFiles 時，24/287 包通過，另 3 包無 GoFiles。僅 unicode/utf8 和 unicode/utf16 以空 SDK 編譯原始檔並驗證共 21 個公開函式。兩個 go-euler 程式的輸出均與參考組相同。GoAWK 仍於 goawk.go:274:21 的型別斷言失敗，另有[上游測試環境限制](../design/KNOWN_ISSUES.md)。
- WSL Ubuntu 乾淨目錄執行 `make all`、`make test`、`make test-install`、`make test-stdlib`、型別矩陣、官方負例與兩個 go-euler 均通過。Windows CI 工作通過 actionlint 1.7.9 靜態檢查，24 份變更的 Python 檔案通過 pyflakes 3.4.0，尚未執行遠端工作流程。後續見[工作清單](TASKS.md)和[效能數據](../verification/BENCHMARKS.md)。

## 全域安裝，2026-12-12

本機 main 新增[個人與系統安裝](../INSTALL.md)。在乾淨的 Ubuntu 24.04 容器執行 `make test`、`make test-install` 和 `make test-stdlib` 均通過，核心差分 343/343。一般帳號從乾淨原始碼執行 `make -j2 install` 和 `make clean`，仍能在專案外、無 Go 的 PATH 編譯並執行文件範例。另由 root 執行 `make install-system`、一般帳號編譯 `examples/stdlib.go`，再移除。PowerShell 經 WSL 的暫存安裝也通過中文與空格路徑驗證。已把安裝測試加入 CI，尚未執行遠端工作流程。

## 最新驗收，2026-12-12

本機 main，程式碼 `b7b7e15`。已匯出乾淨來源，在兩個獨立 Ubuntu 24.04 容器目錄建置。空 Go PATH 的 `make core` 可產生並執行篩法，完整 `make test` 與 `make test-stdlib` 均通過。WSL 另跑了 SDK 差分、[核對表](../stdlib/PACKAGES.md)、原版 Example 與上游專案。沒有 Git 遠端，未執行代管 CI。

| 驗收 | 結果 |
| --- | --- |
| 標準庫 SDK | Go 1.22.12 基準 162/162 公開套件逐一檢查，並於 Go、-O0 及 -O2 聯合匯入與執行。184 份呼叫涵蓋 160 包，21 份常量、47 份反例，合計 252/252。另驗證 runtime/cgo |
| 官方範例與 ABI | 19 包 25/25 份官方範例。9 個真實 SDK 案例 × 2 層最佳化 × 原生或消毒器共 36/36。含切片存活、強制 GC、帶型別的 nil、值複製及非 ASCII panic |
| 標準庫來源 | 全部 1,394 份 GoFiles 依套件檢查，20/285 包接受。另 3 包沒有 GoFiles。公開包中 unicode/utf8 與 unicode/utf16 的原始檔通過直接編譯，空 SDK 下以種子 1729、846201 核對 21 個公開函式 |
| 匯入圖 | 共同依賴、檔案次序、別名、初始化次序、未公開符號拒絕及循環拒絕均通過。曾重現的外部函式初始化 Not_found 已修復 |
| 原有回歸 | 詞元 24,088，官方 compile 83/83，差分 343/343，後端 48 × 6 共 288/288。型別矩陣 28,914 筆，保留 1 筆實作限制與 14 筆參考差異 |
| 官方單檔探測 | `python3 tests/survey.py` 中 run 接受 190/899，compile 接受 109/452，均僅 --check。負例 490 + 19 均拒絕 |
| 變異 | 按 CI 命令執行一般及 deep 各 512 次，88 份產物通過生成檢查，936 份定位拒絕。未執行變異產物 |
| 其他上游專案 | `python3 tests/upstream.py --offline` 的兩份 go-euler 雙層通過。GoAWK 參考組通過，gocaml 兩層在 goawk.go:274:21 的型別斷言失敗，整體命令退出 1 |

SDK 可用性、原始碼通過率與未驗證項目詳見 [標準庫支援](../stdlib/README.md)。下一步先補通用指標與介面，並用官方原始套件擴充回歸測試。尚未達完整 Go 相容性與發行驗收。

## 前次驗收，2026-12-12

本機 main，編譯器版本 `091643f`。專案仍在開發。以 Git 匯出至空目錄，在 WSL2 和 Ubuntu 24.04 容器各自建置，執行 `make test`、`python3 tests_frontend/type_matrix.py` 與篩法範例。Go 基準為 Linux amd64 1.22.12。容器另跑了工作流中的上游下載、負例調查與變異檢查。未設定 Git 遠端，尚無代管 CI 結果。

| 檢查 | 結果 |
|---|---|
| 詞法、語法、CLI、IR | 24,068 個詞元符合 Go。錯誤回復、重複輸入、輸入保護、產物可重現性與 IR 不變量通過 |
| `make test` 差分 | 216 個正例實際建置執行，127 個負例確認拒絕，兩個等級均符合預期。含官方 run 114 份與 build 6 份 |
| 官方 compile | 83 份通過 --check，未計入原生執行數 |
| 後端與執行期 | 46 份 × 6 種設定，276 次均符合 Go。含正式 -O2 的 IR、ASan、C 端 UBSan 與執行期函式宣告核對 |
| 型別矩陣 | 28,899 項一致，另 1 項超大陣列、14 項非整數位移衝突。見 [已知限制](../design/KNOWN_ISSUES.md) |
| 額外隨機差分 | 120 份整數文法與 72 份切片模型均通過。使用 --filter fuzz/ --slice-fuzz 72 --fuzz 120 --seed 314159 --jobs 8 |
| 變異測試 | 更新 tests/mutate.py 後依 [變異命令](../verification/TESTING.md) 各跑 512 次。共 100 份產物通過兩層 LLVM 驗證與 Go 建置，924 份定位拒絕。未執行變異產物 |
| 上游實作 | go-euler 第 48 與 14 題皆通過獨立驗算。GoAWK v1.28.0 只有參考組通過，gocaml 兩個等級均在 goawk.go:233:16 起報錯 |

上述是挑選後的案例，不能推算成 Go 規格覆蓋率。官方無建置條件的 1,351 份正例單檔另以 --check 探測，接受 193 份，其餘 1,158 份有診斷。509 份負例都拒絕，未核對所有 ERROR 規則。下一輪從 [指標與套件支援](TASKS.md) 繼續。量測命令與原始資料見 [效能紀錄](../verification/BENCHMARKS.md)。

## 先前迭代

分支 main，WSL Ubuntu 24.04，Go 1.22.2、OCaml 4.14.1、Dune 3.14、LLVM 18.1.3。先完成規則、契約與測試工具，再接合手寫前端、常量與語意層、具型別 IR、LLVM 後端和 C 執行期。

首輪整合執行 make test。掃描器比對 24,068 個 token，71 份差分樣本通過，另有 15 份後端程式在兩層最佳化比對結果並以 GCC ASan/UBSan 檢查 C 執行期。後續新增 IR 驗證器及正反例，需在下一輪重跑整合。已開始評估 GOROOT/test、Go Euler 與 GoAWK。

第二輪加入一維純量陣列、別名、語法錯誤同步、CLI 驗證及回歸。整合測試 115 份輸入通過，包含 25 份官方執行案例、24 份生成程式。另以兩種最佳化驗證 22 份後端測試。發現並修正 min/max 讓 len 誤判常量的問題。測試也驗證無 Go 的 PATH 可產生原生執行檔、文字 IR、組合語言及物件。

第三輪具名型別、型別擦除、純量 panic。Go 1.22.12 作為修補後的 oracle。測試 24,914 個型別案例，7,196 接受、17,703 拒絕的結果一致，另列 1 個超大陣列與 14 個 go/types 非整數位移衝突。後端測試 29 份均通過。1,351 項官方單檔探測中 --check 可接受 82 個 run 與 53 個 compile，未接受的案例保留分類。已建立 GitHub Actions 工作流，尚未執行遠端 CI。

第四輪加入整數與布林切片、別名回寫、append、copy、clear、二與三索引切片、byte/rune ↔ string，並修正忽略 embed、cgo_ldflag、nowritebarrier 指令的錯誤。官方負例探索 509 項均拒絕，未比較所有 ERROR 正規式。切片及文字差分一輪 101/101 通過，官方固定清單中另有 99 份可建置執行、59 份靜態檢查通過。下一輪加入結構型別，重跑乾淨建置、壓力測試、效能測量及上游驗收。未達完整 Go 驗收。

第五輪加入結構型別、欄位存取與指派、含字串的值複製及比較。26 個 struct 測試通過。獨立審查發現巢狀 shift 的位移量若強制定為 int 會在第 63 位誤報 panic，已重現並修復。另有 38 個後端案例通過執行期消毒器及生成 IR 的 ASan 測試。下一步驗證陣列切片的別名與逃逸、乾淨建置及整合效能。

第六輪加入可跨函式及迴圈存活的陣列切片、左值限制與儲存重繫。整合語意案例 38/38 通過。獨立審查發現 LLVM 將暫存檔名寫進產物，已修正，兩層最佳化與四種輸出的重複編譯均逐位元組相同。兩份 go-euler 在 Go 1.22.12 及 gocaml 兩層最佳化下均符合獨立預期。GoAWK 參考組測試通過，gocaml 首個診斷在 goawk.go 第 102 行的標籤。下一輪擴充控制流，重跑乾淨建置與完整驗證。

第七輪將 break、continue 的目標顯式記入 IR，並依實際跳出目標檢查函式終止。11 項新語意案例及 4 項新增上游測試通過。Go 1.22.12 無建置條件單檔探索可靜態接受 run 107/899、compile 81/452，509 份負例均拒絕。下一步處理具名型別的值接收者與函式呼叫。

第八輪支援值接收者與方法運算式，並拒絕會使套件初始化重複執行的重複檔案。29 個方法正負例通過，包括跨檔案宣告與初始化循環。GoAWK 兩種最佳化的首個錯誤已移至 goawk.go:233:16 的指標操作。已新增方法矩陣與消毒器測試，接著在乾淨的 Ubuntu 環境重建。

## 整合驗收快照 9018098

分支 main。以同一份 git archive 內容在 WSL2 Ubuntu 24.04 與新建的 Ubuntu 24.04 Docker 容器各跑 make test 及 python3 tests_frontend/type_matrix.py。均以 Linux Go 1.22.12、OCaml 4.14.1、Dune 3.14.0 與 LLVM 18 驗證，篩法範例列出 25 個質數。

- 掃描器 24,068 個 token 與 Go 一致。IR 不變量、前端、CLI、產物重現性及阻止重複輸入測試通過。
- 343 項差分與診斷案例通過，含 114 份上游 run、6 份上游 build 加做執行、18 份生成測試。另有 83 份上游 compile 通過靜態檢查，未計入原生執行。solitaire.go 依上游要求只連結。
- 45 份後端程式 × 兩個等級 × 原始及 ASan IR，180 次比對相符。另檢查 C 執行期的 ASan、UBSan、ABI 宣告與動態 alloca。
- 型別矩陣共 28,914 項，7,987 項一致接受、20,912 項一致拒絕、1 項超逾陣列長度上限、14 項非整數位移的 go/types 衝突。已列出的差異未計為一致。
- WSL 額外執行 python3 tests/verify.py --filter fuzz/ --slice-fuzz 48 --fuzz 120 --seed 314159 --jobs 8，168/168 通過。依[驗證說明](../verification/TESTING.md)建置 AFL instrumentation 後以 --deep --trials 2048 --seed 20261212 變異 203 份種子，306 份經 LLVM 及 Go 建置核對，1,742 份定位拒絕。變異產物未執行。
- python3 tests/survey.py 以 --check 探測 1,351 份無建置條件的 Go 官方單檔。run 接受 110/899，compile 接受 83/452，餘 1,158 份有定位診斷。--negative 探測 490 份一般與 19 份實作特定錯誤均拒絕，未逐條比對診斷。
- python3 tests/upstream.py --offline 驗證兩份未修改的 go-euler，48.go 得 9110846700，14.go 得 837799。GoAWK 參考組九個套件有測試並通過、兩個無測試，CLI 得 102。gocaml 在兩層最佳化皆編譯失敗，整體指令退出 1。未執行遠端 CI。
- 首次百萬項篩法量測發現 gocaml -O2 每次執行有 3,122,052 次 retain，3,122,054 次 release。接著驗證局部切片直接讀寫是否可省略成對的參照計數。

第九輪針對局部切片的單次索引讀寫，僅在 -O2 省略可證明成對的暫時參照。對照組為 e8c4b2e。IR 前後條件測試、六份針對性消毒器測試及 31 次交錯量測已完成。擴充測試工具，使正式 -O2 生成器的 IR 同時接受一般與消毒器驗證。完整重跑結果見本檔最新驗收紀錄。
