## 1. 測試

- [x] 1.1 `Non-zero exit on failure` 的 Example 有測試，涵蓋兩個指令與兩種 stderr；驗證：`swift test --filter TranscribeCommandWiringTests`。
- [x] 1.2 `recommend returns the CLI's recommendation object` 的 Example 有測試；驗證：`swift test --filter MCPServerTests`。

## 2. 實作

- [x] 2.1 `transcribe reports router warnings without being asked`：指令列程式在寫最後幾行時忽略 SIGPIPE，之後還原完整的設定，函式庫不碰訊號；驗證：stderr 與 stdout 沒有讀端的測試都通過。
- [x] 2.2 安裝腳本建置三個可執行產品；驗證：以暫存的 PREFIX 實際執行一次。
