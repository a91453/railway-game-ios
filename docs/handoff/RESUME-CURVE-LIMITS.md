# RESUME-CURVE-LIMITS（派工簡報 #386，決策 2439）

## 進度

- 做到哪：程式、Android 同步、測試、11 格與屏東線的預算、決策都完成。第一個 session 壓縮 2 次後停手，現在由第二個 session 收尾。
- 已驗證：黃金情境 24、存檔 38、重播、9 個整天的類別、Android 5,901 項都 0 失敗；計時檢查 74 個世界（決策 2439 §4）；26 組運轉健康報告 200 個行程 0 失敗，漏班、誤點、死結和預跑相同（決策 2439 §5）。
- 下一步：#4525 合併後併 `main`，重算 Android 測試裡 `WorldDispatch.swift`、`WorldDeparture.swift` 的雜湊鎖，再過 CI。

## 還留下什麼

1. **#4525（決策 2427）也改 `WorldDispatch.swift` 與 `WorldDeparture.swift`。** 它先合，這張後併。
2. 決策 2439 §3 的兩個疑點沒有修：出發時拿計畫的秒數判斷，偶爾讓晚了的車不守限速（環狀線一天 8,612 次出發裡 1 次）；沒有寫實營運時，改道用的是整段時刻而不是剩下的時間。

存檔 131、golden 79 沒有動；`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 沒有動。
