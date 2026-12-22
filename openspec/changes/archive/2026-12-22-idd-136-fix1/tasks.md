## 1. 測試

- [x] 1.1 `transcribe reports router warnings without being asked` 新增的三個 Example 各有測試：終端機上的順序、stdout 沒有讀端、失敗時的結束碼；驗證：`swift test --filter TranscribeReportTests` 與 `TranscribeCommandWiringTests`。
- [x] 1.2 `recommend command emits JSON only` 新增的 Example 有測試；驗證：`swift test --filter RouterWarningVisibilityTests`。

## 2. 實作

- [x] 2.1 順序依 stdout 是不是終端機決定，不靠緩衝；驗證：不緩衝的串流也通過順序測試。
- [x] 2.2 SIGPIPE 只在這個程序裡、寫診斷的期間忽略；驗證：stderr 沒有讀端與 stdout 沒有讀端的測試都通過。
- [x] 2.3 測試替換點是 package 層級，安裝腳本只建置兩個產品；驗證：建置通過與內容檢查。
