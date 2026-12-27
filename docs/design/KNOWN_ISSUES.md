# 相容性與風險

## 語言與套件

- 仍缺型別斷言、使用者定義介面與泛型、捕獲外層區域變數的閉包、完整函式值、可變參數宣告、goto、defer、recover、goroutine、channel、select。使用者方法限值接收者。浮點有常值、基本運算及轉換，未驗證全部捨入與極值。複數可傳遞部分函式回傳值，缺虛數字面值和一般運算。
- 原生陣列支援整數、布林與僅含這兩類欄位的結構。可取切片的元素限整數與布林。陣列長度上限 4096，原生陣列與切片常值的最大初始化索引為 4095。append 的配置與容量成長策略可與 gc 不同。字串、浮點等切片與 map 依賴 SDK。尚無一般 map range、任意可比較鍵、所有索引複合賦值或完整的多層切片。
- 結構欄位支援整數、布林、字串、原生指標與巢狀結構。尚未支援欄位標籤與嵌入。
- 原生指標支援上述型別的變數、欄位、取址、解參照與 `new`。尚未支援對索引元素取址、指標接收者或將原生位址交給 SDK。可逃逸的儲存空間在程式結束時統一回收，大量配置的長時間程式可能持續占用記憶體。
- 來源套件以 `--package` 逐檔提供，共用單一 LLVM 模組。尚無 go.mod 載入、自動選檔、一般 internal/vendor 可見性、跨模組物件連結或完整的跨套件型別與欄位可見性驗證。自訂 String 或 Error 方法的隱式輸出仍會被拒絕。內建 print 和 println 使用 stderr，支援型別有限。
- [標準庫](../stdlib/README.md) 的 SDK 一次初始化所有連入的套件。匯入集合、cgo、網路名稱解析、註冊表與記憶體行為可能跟單獨使用某一套件不同。固定簽章的轉接尚未完整驗證反射、指標別名、所有型別轉換或回呼生命週期。Go 函式值與 Go 執行期物件不可作為一般 C 指標。不可假設所有 SDK 目錄項目均可呼叫。
- GoAWK v1.28.0 尚無法建置。執行 `python3 tests/upstream.py --project goawk`，首個診斷在 goawk.go:274:21，涉及 `err.(*parser.ParseError)`。後續還有指標與模組依賴。Windows 以 `python -X utf8 tests/upstream.py --project goawk` 重現，參考組的欄位加總範例正確。上游測試需要 `gawk` 和 `sh`，借用 opam 私有 Cygwin 中的工具後，`interp` 測試仍有命令列引號差異。

## 執行期及工具鏈

- 原生平台限 Linux x86-64 和 Windows x64，使用各自的工具鏈及 SDK。尚未支援交叉編譯、Windows ARM64、MSVC 工具鏈、原始碼層級除錯資訊或增量編譯。無法直接互鏈 gc 的 Go 物件。
- Windows 預設保留 8 MiB 執行緒堆疊，深度遞迴仍可能溢位。原生記憶體管理使用單執行緒參照計數，無循環回收，Go 物件仍由 Go GC 管理。panic 直接終止，沒有完整堆疊展開或 recover。測試以 GOTRACEBACK=none 比對。尚未處理堆疊成長及資源耗盡隔離。
- Windows 的 `log/syslog` 只提供套件名稱，Linux 的函式和常量在 Windows 應拒絕。Go 1.22.12 參考組以 `CGO_ENABLED=0` 聯合連結 162 套件會遇到 `__imp_Sleep` 錯誤。測試另記同一程式的外部連結結果，詳見[標準庫驗證](../stdlib/TESTING.md#windows-重跑)。
- 語法分析能同步回復，最多十筆診斷。部分詞法與語意錯誤在第一筆即停止。未依 //line 映射位置，明列檔案不篩 build tag。會拒絕 embed、linkname、cgo 等未支援指令，部分 gc 專用提示僅檢查位置。限制包括 512 位元整數常量、16 MiB 常量字串串接及 1024 層語法巢狀。
- Go 1.22.2 在 tests/range 有四筆分歧，採 1.22.12 作為基準。型別矩陣另有 14 筆 go/types 允許具型別非整數位移量的衝突，依 [位移規則](https://github.com/golang/go/blob/go1.22.12/doc/go_spec.html#L4422-L4424) 拒絕，單獨計數。官方負例調查只保證拒絕及位置，尚未驗證每條 ERROR 規則。
