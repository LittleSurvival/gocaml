# 編譯流程與所有權

1. Lexer / Parser 將 UTF-8 轉為 Ast.file。Parser.parse 接受檔名及內容。Diagnostic.Error 使用從 1 起算的行與 byte 欄。型別名稱保留到名稱解析，常量整數以 Zarith 表示。
2. Sema 建立套件、檔案、區塊作用域，解析函式與常量後將語句降為 Ir.program。每個變數有唯一 id。平行指派必須先算完 RHS，再依序寫入。Loop 的 continue 跳到 post。具名回傳值需顯式初始化。主程式入口呼叫全域初始化，再呼叫 Go main。
3. Verify 驗證變數、呼叫、控制流與型別契約。Llvm.emit 把 IR 降為 LLVM CFG。字串由指標及位元組長度構成。内部呼叫使用 LLVM 型別，C 邊界拆成純量。正負號、溢位與移位規則須顯式維護，短路運算保留副作用順序。
4. CLI 驅動 Clang 與連結器。Go 工具鏈只出現在驗證路徑。-O0 與 -O2 使用相同已檢查 IR。以 LLVM verifier 與執行差分檢查生成結果，LLVM 負責 SSA 提升、分析、最佳化與目標碼。
 
## 平行任務鎖

主代理獨佔根目錄文件、建置、CLI、Ast、Diagnostic、Ir、Sema、Verify 與整合測試。Frontend 獨佔 lib/lexer.ml、lib/parser.ml、tests_frontend/。Backend 獨佔 lib/llvm.ml、runtime/、tests_backend/。Verification 獨佔 tests/、bench/。共用契約由主代理修改。子代理在獨立目錄測試，不提交。獨立審查以唯讀為原則。
