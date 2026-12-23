## 1. 測試

- [x] 1.1 `transcribe reports router warnings without being asked`：呼叫端忽略 SIGPIPE、stdout 不緩衝的同檔輸出都有測試；驗證：`swift test --filter TranscribeCommandWiringTests`。
- [x] 1.2 `the diagnostics probe is not distributed`：註解裡的 `--product` 不算；驗證：`swift test --filter DiagnosticsProbeDistributionTests`。
- [x] 1.3 `recommend command emits JSON only` 與 `recommend returns the CLI's recommendation object` 的既有測試仍通過；驗證：`swift test`。

## 2. 實作

- [x] 2.1 `ConsoleLine.write` 備好資料之後才進入 SIGPIPE 的保護；驗證：空字串不進入保護，stderr 沒有讀端的測試通過。
