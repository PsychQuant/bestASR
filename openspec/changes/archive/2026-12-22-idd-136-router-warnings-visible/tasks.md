## 1. 測試（先看到失敗）

- [x] 1.1 `transcribe reports router warnings without being asked` 的四個 Example 各有一個執行真正指令的測試；驗證：`swift test --filter TranscribeCommandWiringTests`，順序那一個在修正前失敗。
- [x] 1.2 `recommend command emits JSON only` 的 Example 有一個測試，確認條件欄位是缺席而不是 null；驗證：`swift test --filter CLITests`。
- [x] 1.3 `emit` 寫完之後，串流的 SIGPIPE 設定和寫之前相同；驗證：對應的測試在修正前失敗。

## 2. 實作

- [x] 2.1 預設路徑把 router 的每個警告寫到 stderr，成功訊息維持 `print` 的緩衝方式；驗證：1.1 的測試通過。
- [x] 2.2 SIGPIPE 設定只在有診斷要寫時改，寫完還原；驗證：1.3 與「stderr 沒有讀端」的測試通過。

## 3. 整合

- [x] 3.1 `swift test` 全部通過，CHANGELOG 的 `[Unreleased]` 有這一條；驗證：`swift test` 結束碼 0 與內容檢查。
