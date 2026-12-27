# 技術依據

## Windows x64

- 依 [Microsoft x64 呼叫慣例](https://learn.microsoft.com/en-us/cpp/build/x64-calling-convention) 設定 LLVM triple。以同個 C 執行期的 Clang IR 與生成宣告核對 ABI。COFF 下由入口明確傳入釘選函式，核心程式可完全離開 SDK。
- Windows 連結參考 [Go 1.22.12 的 c-archive 測試](https://github.com/golang/go/blob/go1.22.12/src/cmd/cgo/internal/testcarchive/carchive_test.go)，加入 `ntdll`、`ws2_32`、`winmm`。實測完整 SDK 另需 `synchronization`。選用 [LLD](https://lld.llvm.org/windows_support.html)，因 GNU ld.bfd 在非系統字碼頁檔名會遺失字元。固定 PE 輸出 basename、關閉連結時間戳、以 llvm-ar 封裝，驗證不同路徑及重複建置結果。
- 在 Windows 上，OCaml 5.3 的 `Sys.file_exists` 透過 C 執行期查詢檔案，`Unix.stat` 則從檔案控制代碼取得磁碟區和檔案識別碼。為避免不同查詢對長路徑的判斷不一致，輸出保護直接使用一次 `Unix.stat` 的結果。[路徑測試](../../integration/windows_paths.py)涵蓋大小寫、尾端空格與句點、硬連結，以及重複輸入。
- 依 [Windows 路徑限制](https://learn.microsoft.com/en-us/windows/win32/fileio/maximum-file-path-limitation)，接近限制的輸出目錄在建立暫存檔前轉成延伸絕對路徑。依 [Windows 堆疊保留機制](https://learn.microsoft.com/en-us/windows/win32/procthread/thread-stack-size)，調高執行檔的保留量到 8 MiB，實測 71 層各含 4096 個 int 的陣列呼叫在預設 1 MiB 下會溢位。
- [WriteConsoleW](https://learn.microsoft.com/en-us/windows/console/writeconsole) 處理互動主控台，重導時用 binary mode，保留 UTF-8、非法位元組、NUL 和 LF。以獨立原生主控台及管線核對。
- 使用 [Windows 原生 opam](https://ocaml.org/docs/ocaml-on-windows) 建置 OCaml 和相依套件，MinGW 靜態 GMP 讓編譯器不依賴開發環境 DLL。選用 [WinLibs](https://github.com/brechtsanders/winlibs_mingw/releases/tag/14.2.0posix-12.0.0-ucrt-r3) 同時提供 LLVM 工具、LLD 與 cgo 所需的 GNU 相容環境。下載位置、版本與 SHA-256 見 [setup_windows.py](../../scripts/setup_windows.py)。
- 實測 Python 3.14 的 `TemporaryDirectory` 權限只允許少數帳號存取。在同一 NTFS 磁碟區搬移後，程式和 SDK 仍保留原權限。因此安裝暫存目錄由目的地繼承 ACL，使用 `icacls /save` 核對一般使用者的讀取與執行權限。

## 共用編譯流程

- 以 Go 1.22.12 驗證，對照 [Go 規格](https://go.dev/ref/spec)、[1.22 迴圈變更](https://go.dev/blog/loopvar-preview)、同版 GOROOT/src/go 與 GOROOT/test。使用者程式的語法、型別、IR 與程式碼生成均由本專案和 LLVM 處理。
- 固定 SDK 的目的在於先提供可使用的標準庫，同時讓前端獨立演進。用 [go/types](https://pkg.go.dev/go/types) 分別取得兩種 CGO 設定的簽章，交集為基準，runtime/cgo 單列。以 [c-archive](https://pkg.go.dev/cmd/go#hdr-Build_modes) 建置與使用者輸入無關的 Go 函式庫，透過 [reflect](https://pkg.go.dev/reflect) 呼叫並核對型別。代價是完整庫體積、初始化副作用及每次呼叫的轉換成本。
- 依 [cgo 指標規則](https://pkg.go.dev/cmd/cgo#hdr-Passing_pointers) 與 [runtime.Pinner](https://pkg.go.dev/runtime@go1.22.12#Pinner)，含 Go 指標的值留在 Go 管理的代號表，純量切片允許釘選並在 C 端追蹤所有者。初版複製 `bytes.Buffer.Bytes()` 使後續寫入脫離原始緩衝區，故採共享儲存並加入別名與強制 GC 驗證。
- 來源套件依 [套件初始化規格](https://github.com/golang/go/blob/go1.22.12/doc/go_spec.html#Package_initialization) 在所有相依已完成的套件中按路徑選擇。顯式來源優先，編譯失敗不回退到 SDK。以兩個 GOROOT Unicode 套件、跨套件同名函式、共享全域值和循環測試驗證。
- 對照 [gc 的處理階段](https://go.dev/src/cmd/compile/README)、[Go SSA](https://go.dev/src/cmd/compile/internal/ssa/README) 與 [GCC GIMPLE](https://gcc.gnu.org/onlinedocs/gccint/Tree-SSA.html)，分離語法、名稱解析與有型別的結構化 IR。保留控制結構至 LLVM lowering，避免過早遺失短路及多值語意。Zarith/GMP 負責整數精確計算，Uucp 提供 Unicode 識別字分類。
- [Cranelift](https://cranelift.dev/) 適合重視編譯延遲的用途。此處選 [LLVM](https://releases.llvm.org/18.1.8/docs/LangRef.html) 以使用可檢查的文字 IR、獨立 verifier、[既有分析及轉換](https://llvm.org/docs/Passes.html) 與原生物件輸出。可提升的 stack slot 由 LLVM 建構 SSA，支配邊界原理見 [Cytron 等人](https://www.cs.utexas.edu/~pingali/CS380C/2010/papers/ssaCytron.pdf)。讓 LLVM 負責指令選擇、排程、暫存器分配、spill、frame、重定位及機器碼，Clang 驅動系統連結器。
- [AMD64 psABI](https://gitlab.com/x86-psABIs/x86-64-ABI) 及 [Intel SDM](https://www.intel.com/content/www/us/en/developer/articles/technical/intel-sdm.html) 為目標依據。Go 有號運算可溢位，不能添加 nsw，除零、最小負數除 -1、超寬移位需在 LLVM 的未定義或 poison 行為之前處理。執行期以 C 與 libc 提供位元組操作及輸出。
- Go 1.22.12 的 [型別具體化](https://github.com/golang/go/blob/go1.22.12/src/cmd/compile/internal/noder/helpers.go#L78-L109) 是無型別位移量的相容性參考。若內層位移結果在外層作為位移量，非負整數通常具體化為 uint，負值為 int，rune 為 int32。保留延遲的位移量型別，避免一般賦值的 int 預設引發錯誤 panic。回歸見 integration/semantic/valid/nested_shift.go 和 tests_backend/nested_shift.go。
- 依 [Csmith 論文](https://www.flux.utah.edu/paper/yang-pldi11/) 的差分策略限制生成器至結果確定的子集，配合 [Go fuzz](https://go.dev/doc/security/fuzz/) 的失敗案例保留原則。LLVM verifier 僅檢查結構。若新增自有 LLVM 轉換，評估 [Alive2](https://pldi21.sigplan.org/details/pldi-2021-papers/5/Alive2-Bounded-Translation-Validation-for-LLVM) 的有界驗證限制。現有局部簡化位於語意分析或生成 LLVM IR 之前，未新增 LLVM pass。
- [標籤](https://github.com/golang/go/blob/go1.22.12/src/go/types/labels.go) 獨立於變數名稱且限制在函式內。解析跳轉時記錄目的結構的來源位置，套用 [終止語句規則](https://github.com/golang/go/blob/go1.22.12/src/go/types/return.go) 時可直接查詢某個無條件迴圈或 switch 是否有 break 指向它。IR 標示跨越的迴圈與 switch 層數，Verify 要求 continue 終點必為迴圈。
- 依 [Go 1.22 方法宣告與運算式](https://github.com/golang/go/blob/go1.22.12/doc/go_spec.html#Method_declarations) 在語意層以定義型別的身分與方法名綁定方法，呼叫時將接收者當第一個值引數，函式初始化依賴也納入方法。Go 的 fmt 與 panic 可能隱式呼叫 Error 或 String，缺少對應介面及恢復語意時拒絕此種輸出。

## 切片索引的參照計數

用 bench/ownership.py 量到篩法中每次索引都會產生一對 retain 與 release。若來源是區域變數的直接讀取，索引以及寫入的值只含整數或布林常量、變數載入，從取得描述值到元素存取間就沒有能改寫持有者的操作。限單一目的地的寫入。僅在 -O2 由 LLVM IR 生成器借用這個描述值，省略這一對操作。元素位址、界限檢查、求值次序、值與其他持有者的生命週期不變。

多重賦值可能先釋放舊切片再寫元素，因此禁止借用。全域、函式呼叫、重切片及複合運算式仍保留參照。tests_backend/erase_test.ml 比對簡化前後的 retain、release、bounds 數，borrow.go 和其他案例以 LLVM verifier、ASan 及 Go 差分驗證。此規則依賴單執行緒模型，加入指標、閉包或並行前須重新審核。未以形式工具證明。

## 指標儲存與組合語言連結

- 指向欄位的位址可能離開原函式，也可能形成循環。原生儲存以單向串列追蹤配置，結束時逐個釋放，清理函式只釋放結構內持有的字串。這個做法保留別名關係，代價是無法提早回收。原生指標不接受切片描述值或其索引元素，因此切片借用的前提仍成立。跨函式及迴圈測試見 [pointer_cells.go](../../tests_backend/pointer_cells.go)。
- 組合語言輸出使用同一份 runtime.c 建置的 bitcode。LLVM 的 `llvm-link` 可把實際使用的函式設為模組內部符號，避免拼接組合語言造成區域標籤衝突，也允許既有程式另連執行期。驗證見 [standalone.py](../../integration/standalone.py)，Linux 同時測試預設連結與 `-no-pie`。
