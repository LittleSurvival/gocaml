# gocaml 規格

目標是完整的 [Go 1.22](https://go.dev/doc/go1.22) 語言。用對應版本的 [規格](https://github.com/golang/go/blob/go1.22.0/doc/go_spec.html) 判定歧義。遵循 [Go 1 相容性](https://go.dev/doc/go1compat) 的原始碼邊界，包含 1.13 數字語法、1.18 泛型、1.22 迴圈語意，不混用後續版本的語法。

- Linux 與 Windows 均為原生 x86-64 小端目標，使用 64 位元 int、uint、uintptr。驗證環境分別採 OCaml 4.14 和 5.3。輸入為明列的主套件與可選的相依套件原始碼。Go 沒有 C 巨集前處理，該步 N/A。尚未自動依 build tag 選檔。
- AOT 編譯經具型別結構化 IR、LLVM IR。Linux 使用 SysV ABI 及 ELF，Windows 使用 Microsoft x64 ABI、COFF 物件及 PE32+ 執行檔。Go 內部呼叫由同一模組統一決定，無法直接與 gc 的 Go 物件檔互鏈。OCaml 原始碼無法使用 Go 編譯器自舉，自我編譯 N/A。
- 目前驗收涵蓋整數、布林、字串、常量、作用域、分支、迴圈、遞迴、函式、多重賦值、具名型別、值接收者、巢狀結構、原生指標、部分其他聚合值與輸出。執行期處理字串、切片與陣列的生命週期及運算錯誤。完整 GC、goroutine 調度與標準庫仍屬目標。
- 標準庫以 Go 1.22.12、GOAMD64=v1、CGO_ENABLED=0 建立 linux/amd64 及 windows/amd64 的個別清單。另驗證 CGO_ENABLED=1 的 runtime/cgo。公開套件須逐一檢查，聯合匯入、執行及逐項 API 測試分開驗收。直接編譯 GOROOT 原始碼另記結果。
- CLI `gocaml [-O0|-O2] [--check|--emit-llvm|-S|-c] [--package path=file.go]... [-o path] file.go ...`。預設 -O0。失敗以非零退出，不發布部分產物。合法但尚未支援的程式須明確拒絕。
- 依 Mini Go 課程規格第 4 節，`make` 預設建立單檔入口 `minigo [--debug|--parse-only|--type-only] file.go`。兩個入口共用讀檔、輸出保護與 LLVM 後端，各自處理參數和診斷。Mini Go 要求小寫 `.go`，在解析階段檢查有號整數範圍，型別檢查要求可執行的主套件。錯誤位置 `file.go:行:欄:` 和訊息分行顯示，退出碼為 1。兩個檢查模式成功後直接回傳 0。預設和 `--debug` 產生同目錄、同名的 `.s`，後者另把 LLVM IR 送到標準錯誤。
- `Parser.parse_all ~signed_literals:true` 可在語法分析時限制整數字面值到有號 64 位元範圍，含最小負值。預設仍依 Go 規則保留大整數常量。
- 以可重現的原始碼測試判定。每項宣稱支援的行為都要有驗證。兩個最佳化等級均須與規格及參考結果一致，包含診斷類別、標準輸出、錯誤流與退出值。未指定行為不以單一輸出判定。必要 CI、乾淨建置、原始上游專案的測試、ABI、時間與空間基準均通過，且無已知重大誤編譯或記憶體安全缺陷，才能進入發行驗收。實作範圍另見[開發紀錄](../project/PROGRESS.md)及[已知限制](KNOWN_ISSUES.md)。
