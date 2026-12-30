# RESUME-CURVE-LIMITS（派工簡報 #386，決策 2439）

## 進度

- 做到哪：程式、Android 同步、測試、11 格與屏東線的預算、決策都完成。第一個 session 壓縮 2 次後停手，現在由第二個 session 收尾。
- 已驗證：黃金情境 24、存檔 38、重播、9 個整天的類別、Android 5,901 項都 0 失敗；計時檢查 74 個世界（決策 2439 §4）。
- 下一步：26 組運轉健康報告跑完後對照 `docs/research/health-186-pre-2026-12-29`；#4525 合併後併 `main`，重算 Android 測試裡 `WorldDispatch.swift`、`WorldDeparture.swift` 的雜湊鎖，再過 CI。

## 還留下什麼

1. **26 組運轉健康報告正在跑，跑完前算 UNVERIFIED。** 編好 debug 測試之後（可中斷再接著跑）：
   `bash docs/research/health-186-pre-2026-12-29/run.sh "$PWD" <輸出資料夾> 4`
   再照同一個資料夾的 `README.md` 用 `summarize.sh` 與 `compare.py` 對照。
2. **#4525（決策 2427）也改 `WorldDispatch.swift` 與 `WorldDeparture.swift`。** 它先合，這張後併。
3. 決策 2439 §3 的兩個疑點沒有修：出發時拿計畫的秒數判斷，偶爾讓晚了的車不守限速（環狀線一天 8,612 次出發裡 1 次）；沒有寫實營運時，改道用的是整段時刻而不是剩下的時間。

存檔 131、golden 79 沒有動；`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 沒有動。
