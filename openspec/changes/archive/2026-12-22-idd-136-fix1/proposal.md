## Problem

第 1 輪驗證指出，`cli` 規格對 `transcribe` 的診斷輸出寫得不完整：順序與診斷的送出沒有說明不受緩衝影響，沒有寫失敗的執行，也沒有寫 #50 的說明同時在 `recommend` 的兩個陣列。

## Root Cause

上一個 change 只寫了完成的執行，並把「每個警告一行」寫成絕對的保證；含換行的警告（#147）不符合它。

## Proposed Solution

- 寫明 stdout 不是終端機時，診斷先寫、成功訊息最後寫；終端機上相反。
- 寫明 stderr 寫不出去時，完成與失敗的執行都保留各自的結束碼。
- 寫明未驗證模型的說明同時在 `reason` 與 `warnings`。
- 警告只保證有前綴與結尾的換行。

## Success Criteria

- 每一個新增或改到的 Example 都有帶標記的測試，而且通過。

## Impact

- Affected specs: `cli`
- Affected code:
  - Modified: Sources/BestASRKit/Output/TranscribeDiagnostics.swift, Sources/BestASRKit/Output/ConsoleLine.swift, Sources/BestASRKit/CommandCore.swift, scripts/install.sh, Tests/BestASRKitTests/CLITests.swift, CHANGELOG.md
  - New: (none)
  - Removed: (none)
