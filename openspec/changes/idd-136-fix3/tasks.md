## 1. 測試

- [x] 1.1 `Non-zero exit on failure` 與 `transcribe reports router warnings without being asked` 的 Example 涵蓋三種寫不出去的 stderr，以及有緩衝與不緩衝的 stdout；驗證：`swift test --filter TranscribeCommandWiringTests`，不緩衝的那幾個在修正前失敗。
- [x] 1.2 `the diagnostics probe is not distributed` 的 Example 有測試；驗證：`swift test --filter DiagnosticsProbeDistributionTests`。

## 2. 實作

- [x] 2.1 只在寫診斷的那一段忽略 SIGPIPE，沒有診斷時不進入；驗證：1.1 的測試通過。
