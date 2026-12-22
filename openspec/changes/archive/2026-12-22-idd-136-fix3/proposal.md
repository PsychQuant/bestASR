## Problem

第 3 輪驗證指出：成功訊息也在忽略 SIGPIPE 的範圍裡，stdout 不緩衝又沒有讀端時，執行會以 0 結束；規格也沒有寫明忽略 SIGPIPE、診斷是盡力而為，以及整包建置會編譯測試用的執行檔。

## Root Cause

忽略 SIGPIPE 的範圍包住整個回報，而不是只有寫 stderr 的那一段。規格只列了兩種寫不出去的情況。

## Proposed Solution

- 範圍縮到只有寫診斷的那一段；沒有診斷時不進入。
- 規格寫明做法與界線：任何原因寫不出去都保留結束碼，寫不完不重試。
- 規格寫明測試用的執行檔不是產品，腳本不建置、不安裝它。

## Success Criteria

- stdout 沒有讀端時，不論有沒有緩衝，程序都由 SIGPIPE 結束，而且診斷已經寫出。
- 每一個新增或改到的 Example 都有帶標記的測試，而且通過。

## Impact

- Affected specs: `cli`
- Affected code:
  - Modified: Sources/BestASRKit/Output/TranscribeDiagnostics.swift, Sources/BestASRCLICore/TranscribeCommand.swift, Tests/BestASRKitTests/CLITests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
