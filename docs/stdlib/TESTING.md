# 標準庫驗證

[逐套件清單](PACKAGES.md)列出實測結果，[測試原始碼](../../tests/stdlib/)依呼叫、常量與反例分組。建置及支援範圍見[標準庫支援](../STDLIB.md)。

目標為 Linux amd64、GOAMD64=v1、CGO_ENABLED=0 的 Go 1.22.12 參考實作。這個設定選定使用者能匯入的套件與檔案。連結 gocaml 的標準庫封裝另需 cgo，兩者的型別或行為差異要實際驗證。

## 重跑

從專案根目錄執行。需要 Python 3.10 以上、Linux pidfd、Go 1.22.12 和已建置的 gocaml。測試僅限受信任程式，執行器的資源限制無法隔離檔案或網路權限。

```sh
export PATH="$HOME/sdk/go1.22.12/bin:$PATH"
make
out=$(mktemp -d)
python3 -B tests/stdlib.py --list
python3 -B tests/stdlib.py --reference-only --link-imports
python3 -B tests/stdlib.py --link-imports --json "$out/api.json"
python3 -B tests/stdlib_survey.py --api-report "$out/api.json" --json "$out/survey.json"
```

可單獨執行 `python3 -B tests/stdlib_survey.py`。未提供差分報告時，API 欄位記為未測。合併報告會檢查 Go 版本、目標、編譯器、catalog.tsv、libgocamlstd.a 及各份受測原始碼的 SHA256。若使用不同建置，請傳入 `--compiler PATH`，並按需設定 `GOCAML_STDLIB` 指向對應目錄。

## 三種結果

| 檢查 | 輸入與判定 |
| --- | --- |
| 使用者匯入 | `go list -json std` 取得 288 個套件。優先分類 vendor 18 個，再分類路徑含 internal 的 108 個。公開套件必須恰有 162 個。survey 由 Go 聯合建置 162 個空白匯入，gocaml 對每個套件分別執行 `--check`。stdlib.py 的 `--link-imports` 另以 Go、gocaml -O0 和 -O2 建置並執行同一份聯合匯入的空白 main。 |
| API 呼叫及常量 | 每個正例分別以 Go 建置執行，再用 gocaml 做 `--check`、`-O0` 和 `-O2`。三個執行結果須正常退出，且 stdout、stderr 逐位元組一致。輔助匯入以 `// helper` 標出，不累計受測套件。每套件至少一項通過與所選項目全部通過分列。 |
| 標準庫原始碼 | survey 將一個套件選中的全部 `GoFiles` 一起交給 gocaml `--check`。285 個套件有 Go 來源，3 個僅有測試檔。組合語言、嵌入資料和 syso 等額外檔案另列，沒有編譯、連結或執行整包標準庫及其上游測試。 |

聯合執行會觸發套件初始化。Go 1.22.12 的 net/http/pprof 和 expvar 僅註冊處理函式，空白 main 沒有啟動伺服器。三份產物都須退出 0，stdout 和 stderr 皆為空。JSON 的 `link_imports.executed` 記錄執行過的版本。匯入驗證不能推論個別 API 可用。

任一公開套件的空白匯入被拒絕、合併的聯合執行驗證不完整、崩潰、超過限制或未定位失敗，都會使 survey 失敗。原始碼整包檢查的一般拒絕則留下首筆診斷供後續修復。差分的通過與否由 stdlib.py 退出狀態判定。每個負例的 `// ERROR` 指定首個錯誤行，Go 與 gocaml 須各自拒絕且不產生輸出檔，未要求相同的錯誤字句。

## 252 份候選案例

`--list` 逐行輸出測試檔與目標套件。可用 `--filter bytes` 選檔名或套件路徑，或以 `--kind calls`、`--kind constants`、`--kind invalid` 選組。每個正例檔名將匯入路徑的斜線換成底線。

- `calls/` 有 184 份，目標為 160 個公開套件。除每個套件一份外，另有 bytes_buffer、bytes_view、hex_writeback、io_fs_patherror、sort_mutation、strconv_error、strings_reader 及下表 17 份組合案例。涵蓋函式、物件方法、泛型、介面及編譯期特殊函式。image/color/palette 讀取公開調色盤並呼叫其中色彩物件的 RGBA，unsafe 測 Sizeof、Alignof、Offsetof。部分套件只測物件建立或錯誤路徑，通過僅代表所列案例。
- `constants/` 有 21 份，涵蓋 crypto/dsa、crypto/ed25519、crypto/rsa、debug/pe、debug/plan9obj、encoding/base64、go/printer、go/scanner、image/draw、image/gif、image/jpeg、image/png、log/syslog、math、net/http、os、path/filepath、runtime、strconv、time、unicode/utf8。
- `invalid/` 有 47 份，涵蓋匯入衝突、別名和遮蔽、未匯出與不存在的符號、函式和方法引數、具名型別、常量溢位、介面、切片、nil、回傳值、map 鍵值、泛型型別引數數量、約束與回呼簽名。

網路與檔案格式案例用記憶體資料。命令案例只建立 Cmd，沒有啟動子程序。時間與隨機輸入使用明確時刻、固定種子或記憶體 reader，避免比對實際時間、隨機值與記憶體位址。

| 組合案例 | 比對內容 |
| --- | --- |
| maps_int、maps_make | map[string]int 常值與 make、零值與缺鍵、雙回傳查詢、複製和共用、delete、clear、len、maps.Clone、maps.Equal |
| strings_join、sort_strings、slices_strings | []string 常值、索引、range、append、Join、Split、排序及共享切片的可見變更 |
| strings_word_count | 逐字詞累計頻率，將出現過的鍵另存到切片排序輸出，不依賴 map 的迭代順序 |
| strings_map、sort_search | 具名 Go 函式經標準庫回呼，驗證 rune 過濾、二分搜尋邊界及實際回呼副作用 |
| crypto_hmac_new | 傳入 sha256.New 函式，檢查 Write、Sum、Reset 和 Equal |
| slices_sort_func、slices_delete_func | 具名比較函式的降冪排序、刪除奇數後的共享切片和原始尾端清零 |
| maps_delete_func、maps_equal_func | map[int]int 的鍵值篩選、相同鍵下的自訂比較、長度不相等 |
| slices_sort_float64 | []float64 的排序，驗證 NaN 排最前、負數與非整數值順序 |
| reflect_type_for | 以 int、string 和 bool 明列型別引數，檢查型別名稱與位元數 |
| sync_once_value、sync_once_values | 建立函式後連續呼叫兩次，檢查全域執行次數、單一整數、兩個整數和含 error 的多值結果 |

這些案例只測所列鍵值型別及具名函式。未驗證任意 map 組合、閉包捕捉或非同步回呼。

container/heap 以具名切片 H 實作 heap.Interface。固定長度的 Init 和 Fix 透過 Len、Less、Swap 讀寫原切片，驗證向上、向下調整後的內容。Push 和 Pop 若被呼叫會 panic，未測增減元素。

testing/slogtest 使用 JSONHandler 和 io.Discard。傳入的 results 函式遞增全域計數，再回傳 nil。測試比較回呼次數、錯誤是否非空及完整錯誤訊息，涵蓋 TestHandler 的結果數不符路徑。沒有驗證紀錄內容或自訂 Handler。

以下兩個套件只納入匯入驗證。

| 套件 | 未提供直接呼叫正例的原因 |
| --- | --- |
| runtime/race | 這個目標下只有套件說明和 amd64v1 的空白匯入，沒有公開可呼叫的 API。 |
| time/tzdata | 依套件初始化註冊時區資料，沒有公開可呼叫的 API。 |
