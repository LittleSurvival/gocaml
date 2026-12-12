# 基準測試

執行 `make && python3 bench/run.py --repeats 3 --jobs 2 --json /tmp/gocaml-bench.json`，先驗證原版及單一輸入變更版輸出。以同機暖快取比較 Go、-O0、-O2。尚未提供增量編譯，修改後測量的是整個程式重建。
