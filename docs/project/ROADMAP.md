# 里程碑

1. 以 Go 1.22 在 Linux amd64 與 Windows amd64 建立原生編譯、安裝、IR 驗證、差分與效能基線。
2. 補齊常量與型別系統、聚合值、指標、切片、方法與介面，逐批納入 GOROOT/test。
3. 維護 [Windows](../stdlib/PACKAGES.windows.md) 和 [Linux](../stdlib/PACKAGES.md) 公開標準庫驗收表。以明列來源套件與兩個 Unicode 套件為起點，逐步改用直接編譯，加入選檔、模組、獨立套件產物、按需初始化與完整上游測試。量測 Go GC、記憶體所有權與跨套件 ABI。
4. 函式值、閉包、泛型、defer、panic/recover、協程、channel、select、原子操作與 Go 記憶體模型驗收。
5. 整合增量編譯、原始碼除錯資訊、跨目標、連結最佳化與大型應用。以 profiling 及實際部署工作負載設定並驗證效能門檻。
