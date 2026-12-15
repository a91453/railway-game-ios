# TAIWAN-TAITUNG-LINE-AND-MULTI-DOUBLE-RUNS（決策 1363）

## 做了什麼

- 分支 `feat/1363-taiwan-taitung-line`（基於決策 1360 的分支），決策 1363。存檔版本 129、golden schema 78 都不動，GameCore 也不動。
- 第二正線可以有好幾段互不相連的雙線，由 `RealLineTrackProfile.secondTracks` 處理，每段在收購時各是一個 piece。一段雙線、全線雙線、全線單線的線照舊。
- 臺東線（臺東–花蓮，27 站）開賣，附臺東機務分段（12 股）、玉里留置線（4 股）與 2026-10-19 的時刻表。它在花蓮和北迴線共站，各自單賣，不共用花蓮機務段。
- 本機只做了靜態與 Python 檢查：`swiftc -parse`、翻譯覆蓋、`doc_numbers`、台灣合約 51 項、real-timetables 13 項。所有 Swift 測試都是 UNVERIFIED，待 CI。

## 還留下什麼

1. `CheckupBudgets/Taiwan.swift` 沒有 `tra:臺東線 simple`／`realistic` 的預算。第一次夜間 `timetable-checkup` 的結果出來後，把數字補進去（決策 1363 §7）。
2. CI 若顯示臺東線鋪不出來，先看 `TaitungLineSaleTests.testTheTaitungLineBuysCleanlyOnTheRealMap` 的 `offer.problem`。
   - 多半是某個機廠或折返渡線落在切點附近，`withinSecond` 不收。
   - 可以比照 `YilanLineSaleTests.testWhere` 加一個診斷測試。
3. 南迴線（Wave 4）：決定臺東機務分段要不要共用，以及枋野–大武的股道（決策 1357 §3.1）。
