## Problem

第 2 輪驗證指出，`cli` 規格對 stderr 寫不出去的保證寫得比程式強，也只寫了 `transcribe`，而錯誤訊息的寫法是所有指令共用的；MCP 的 `recommend` 回傳同一份內容，`mcp-surface` 沒有寫。

## Root Cause

保證寫成「standard error 寫不出去時」，涵蓋了這個 change 沒有改到的訊息（#157）；共用的程式只在一個指令的規格裡說明。

## Proposed Solution

- `transcribe` 的保證只針對它自己寫的診斷。
- 失敗時的結束碼移到涵蓋所有指令的那一條。
- `mcp-surface` 寫明 `recommend` 回傳的內容與 CLI 相同。

## Success Criteria

- 每一個新增或改到的 Example 都有帶標記的測試，而且通過。

## Impact

- Affected specs: `cli`, `mcp-surface`
- Affected code:
  - Modified: Sources/BestASRCLICore/TranscribeCommand.swift, Sources/BestASRKit/Output/ConsoleLine.swift, Sources/BestASRKit/CommandCore.swift, scripts/install.sh, Tests/BestASRKitTests/CLITests.swift, Tests/BestASRKitTests/MCPServerTests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
