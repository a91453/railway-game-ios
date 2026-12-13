# TAIWAN-MIXED-TRACK-AND-NORTH-LINK（決策 1360）

## 做了什麼

- 分支 `feat/1360-taiwan-mixed-north-link`，決策 1360，存檔版本 129、golden schema 78 都不動，GameCore 不動。
- 混合單雙線（決策 1264 的 `RealLineTrackProfile`）接進真實路線收購，目前只能鋪一段雙線區間的線。宣告了臺東線的 8 段，但臺東線還不開賣。
- 北迴線（蘇澳新–花蓮）開賣，含花蓮機務段與 2026-10-19 的時刻表；在蘇澳新和宜蘭線共站，各自單賣。
- 本機只做了靜態與 Python 檢查（`swiftc -parse`、翻譯覆蓋、`doc_numbers`、台灣合約 51 項、北迴線工具 6 項）。所有 Swift 測試都是 UNVERIFIED，待 CI。

## 還留下什麼

1. `CheckupBudgets/Taiwan.swift` 沒有 `tra:北迴線 simple`／`realistic` 的預算。第一次夜間 `timetable-checkup` 的結果出來後，把數字補進去（決策 1360 §6）。
2. 臺東線（Wave 3）：`RealLineTrackProfile.secondTrack` 要擴成多段雙線，之後才能開賣。花蓮機務段要不要讓臺東線共用，也在那時決定。
3. CI 若顯示北迴線鋪不出來或蘇澳新疊站，先看 `NorthLinkLineSaleTests` 的訊息。可以比照 `YilanLineSaleTests.testWhere` 加一個診斷測試。
