## Problem

最後一輪驗證指出，規格有幾處與實際行為不同：測試用的執行檔有 SwiftPM 自動產生的產品，`swift test` 也會編譯它；呼叫端先忽略 SIGPIPE 時不會由訊號結束；stderr 的管線滿了會等待；`Router.recommend` 也有新的警告；MCP 沒有 `--backend` 與 `--model`。另外，忽略 SIGPIPE 之後才組出診斷的文字。

## Root Cause

保證寫成沒有條件的句子，沒有逐一對照 SwiftPM、訊號與管線的實際行為。

## Proposed Solution

- 規格寫明每一項的條件。
- 資料備好之後才忽略 SIGPIPE，只包住寫出的那一步。
- 檢查腳本的測試先去掉註解再判斷。

## Success Criteria

- 每一個新增或改到的 Example 都有帶標記的測試，而且通過。

## Impact

- Affected specs: `cli`, `mcp-surface`
- Affected code:
  - Modified: Sources/BestASRKit/Output/ConsoleLine.swift, Sources/BestASRKit/Output/TranscribeDiagnostics.swift, Sources/BestASRCLICore/TranscribeCommand.swift, Tests/BestASRKitTests/CLITests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
