# 編譯流程與所有權

1. Lexer / Parser 將 UTF-8 轉為 Ast.file。Parser.parse_all 接受檔名及內容，在語句和宣告邊界復原，最多回報十個錯誤，不暴露殘缺的 AST。Diagnostic.Error 使用從 1 起算的行與 byte 欄。型別名稱保留到名稱解析，常量整數以 Zarith 表示。
2. Sema 建立套件、檔案、區塊作用域，解析函式與常量後將語句降為 Ir.program。每個變數有唯一 id。平行指派必須先算完 RHS，再依序寫入。Loop 的 continue 跳到 post。具名回傳值需顯式初始化。主程式入口呼叫全域初始化，再呼叫 Go main。
3. Scope、Expression、Statement 和 Term 在來源型別仍有身分時檢查指派與運算。Erase.program 轉為機器表示，保留變數 id、求值順序、短路與函式副作用。Verify 檢查儲存位置、呼叫、控制流及運算元。Llvm.emit 產生 LLVM CFG。Go 內部呼叫採 LLVM 型別，C 邊界使用固定寬度整數和指標。
4. CLI 以 argv 啟動 opt、llc 和 clang，先驗證 IR。-O2 使用 default<O2> 並於結束後再驗證。LLVM 負責 SSA 提升、分析、最佳化、暫存器及機器碼。編譯器內含目標平台的執行期物件及 LLVM bitcode。僅使用原生執行期的程式在 `-S` 階段以 `llvm-link --internalize --only-needed` 合併所需定義，再由 llc 產生組合語言。SDK 程式仍沿用原有外部連結流程。最終檔案在同一檔案系統以 rename 發布。

## 原生平台

`Target` 依建置宿主選擇 LLVM triple、連結參數與 SDK。Linux 產生 ELF，Windows 選擇 `x86_64-w64-windows-gnu` 並以 Clang 驅動 LLD 產生 PE32+。SDK 目錄依 `gocaml` 實際位置尋找，讀取時比對 `runtime.GOOS` 與 `runtime.GOARCH`，避免混用不同平台的常量、函式和型別布局。

`Ir.needs_std` 同時控制連結與 Windows 入口初始化。原生進入點在任何全域初始化前呼叫 `gocaml_runtime_init`，傳入固定 SDK 的兩個配置、解除釘選函式指標，或在核心程式傳入兩個 null。Linux 繼續使用 ELF weak symbol。C 端以固定寬度型別傳遞 Go 值，避免 Windows LLP64 的 long 寬度差異。

Windows 的內建輸出對實際主控台使用 UTF-16 的 WriteConsoleW，對管線與檔案保留原始位元組。程式不更改共用主控台的 code page。連結時在輸出旁建立獨立暫存目錄，固定檔名避免 PE 匯出表包含隨機路徑，成功後才發布產物。

## 匯入與標準庫

- Packages 將每個 `--package` 檔案依匯入路徑分組，逐次選擇相依已就緒且路徑排序最前的套件。Sema 分開建立作用域，讓使用端查到公開名稱。每個相依套件只產生一次初始化函式，使用共同符號序號，最後合併進同一 LLVM 模組。指定來源一旦有錯就回報診斷。
- 其餘匯入由 Catalog 讀取固定 SDK。Foreign 在型別消除前核對簽章與介面，產生具型別的 Bridge 函式。每個 ABI 儲存格有五個 64 位元欄位，表示種類、資料、長度、容量與所有者。Go 端用反射派發，物件以參照計數代號表示。合併連結時，純量切片使用釘選的 Go 儲存空間，C 端先檢查邊界與對齊，最後一個持有者釋放後解除釘選。
- Callback 將可支援的函式與方法降成至多三個 64 位元引數及單一 64 位元回傳值的轉接函式。多值結果可用暫存代號移交。函式常值在定義處解析，禁止捕獲外層區域變數。回呼不得並行操作原生儲存。編譯器從不把使用者來源交給 Go。

## 記憶體與值

- 字串為指標及 byte 長度。切片由 backing 指標、元素位移、長度及容量組成。nil 指向 null，非 nil 空切片保有獨立配置。重切片保留 backing。copy 使用 memmove，append 超容時重配且先讀完別名來源。成長容量為需求長度和舊容量兩倍中較大者，受配置上限約束。
- 載入時取得參照，呼叫時轉移引數，指派時先算齊所有索引與右值再逐項釋放舊值並寫回，正常返回時清理區域儲存。-O2 可在有穩定持有者的局部切片索引操作中省略暫時參照，確切前提見 [技術決策](DECISIONS.md)。字串切片和字串與 byte/rune 切片互轉各自複製。此模型限單執行緒及無循環參照的值。
- 陣列以值傳遞。lowering 先掃描會被取切片的陣列變數，這些變數的儲存空間由參照計數管理。一般賦值覆寫同一塊空間。Fresh 在宣告及 for 的 post 之前重建儲存身分，讓舊切片可跨迴圈與返回存活。未取切片的變數使用 LLVM aggregate。動態索引暫存空間限於函式進入點分配。陣列與切片先檢查界限再存取。
- 指向具名型別的指標以宣告 ID 查詢布局，因此互相參照的結構具有有限的型別表示。直接包含自己的結構仍會被拒絕。對區域變數或其欄位取址時，將整個變數放入穩定位址的儲存空間。跨函式返回與迴圈換代後，先前的指標仍可讀寫原值。複合指派只會計算一次目的位址，平行指派則先保留各個指標的值，輪到該目的地寫入時才檢查 nil。
- 結構以值複製。字串欄位各自管理參照，空白欄位須求值但不參與比較。程式結束會清理全域值。

## 方法與控制流

- 方法表以具名型別的唯一 id 和方法名為鍵，所有檔案的接收者與簽名先註冊，然後處理初始化運算式。直接呼叫將接收者放在引數首位。方法運算式的呼叫直接檢查完整引數表。初始化排序追蹤函式及方法讀取的全域變數，拒絕循環依賴。
- 標籤有獨立的函式作用域。Break 與 Continue 攜帶要跨過的迴圈和 switch 層數，前端與驗證器都檢查目的地。LLVM 生成時維持同順序的區塊堆疊，continue 會經過該迴圈的 post。

## 平行任務鎖

主代理獨佔根目錄文件、docs/、建置、CLI、Diagnostic、Scope、Sema、Expression、Statement、Term、Verify 與整合測試。Frontend 獨佔 Ast、Lexer、Parser、tests_frontend/。Backend 獨佔 Ir、Erase、Llvm、runtime/、tests_backend/。Verification 獨佔 tests/、bench/。共用契約經主代理確認後才修改。子代理在獨立目錄測試，不提交。獨立審查以唯讀為原則。
