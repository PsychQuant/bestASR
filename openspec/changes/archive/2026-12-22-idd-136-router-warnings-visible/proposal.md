## Problem

`bestasr transcribe` 不加 `--explain` 時，不印 router 的任何警告。使用者指定的引擎不能用、自動換了另一個，輸出仍只有一行 `Wrote …`。

## Root Cause

警告被併進 `explanation` 這段文字，而 CLI 只在 `--explain` 時印它。`warnings` 沒有另外帶到 CLI。

## Proposed Solution

- `TranscribeOutcome` 另外帶出 `warnings`，CLI 在預設路徑把每一則寫到 stderr。
- `--explain` 的內容與順序維持原樣：成功訊息經過 stdio 自己的緩衝區，不另外 flush。
- 診斷寫不出去時，已完成的轉錄仍以 0 結束。
- `cli` 規格補上 `recommend` 一直有輸出、但沒寫進去的欄位。

## Non-Goals (optional)

- 替代的引擎失敗時補印警告（#148）、警告裡的控制字元（#147）、三個 skill 範本（#149）。
- 加 `--quiet`。

## Success Criteria

- 不加 `--explain` 時，替換警告出現在 stderr，stdout 只有成功訊息。
- 兩個串流導到同一個檔案時，內容與順序和改動之前相同。
- stderr 沒有讀端時，結束碼是 0。

## Impact

- Affected specs: `cli`
- Affected code:
  - Modified: Sources/BestASRKit/CommandCore.swift, Sources/BestASRKit/Router/Router.swift, Sources/bestasr/BestASRCommand.swift, Package.swift, Tests/BestASRKitTests/CLITests.swift, Tests/BestASRKitTests/RouterTests.swift, CHANGELOG.md
  - New: Sources/BestASRCLICore/TranscribeCommand.swift, Sources/BestASRKit/Output/TranscribeDiagnostics.swift, Sources/BestASRKit/Output/ConsoleLine.swift, Sources/bestasr-diagnostics-probe/main.swift
  - Removed: (none)
