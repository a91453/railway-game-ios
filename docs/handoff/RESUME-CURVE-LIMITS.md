# RESUME-CURVE-LIMITS（派工簡報 #386，決策 2439）

## 進度

- 做到哪：程式、Android 同步、測試、10 格預算、決策都完成，在 Draft PR #4542。這個 session 壓縮了 2 次，依規定停手，不再開發。
- 已驗證：黃金情境 24、存檔 38、重播、9 個整天的類別、Android 5,901 項都 0 失敗；計時檢查 74 個世界，11 格以外只有屏東線超過（決策 2439 §4）。
- 下一步：先看屏東線的裁決，再看 #4542 的 CI。

## 還留下什麼

1. **臺鐵屏東線寫實規則的預算要裁決。** 沒派出 3，預算 1；其他三項在預算內。沒有動預算，夜間完整 CI 的這一格會紅。若裁決放寬，只改 `Tests/GamePresentationTests/CheckupBudgets/Taiwan.swift` 那一格的「沒派出」1 → 3，並在決策 2439 §4 補一句。
2. **26 組運轉健康報告沒有跑完，算 UNVERIFIED。** 編好 debug 測試之後跑（全部約 200 份，可中斷再接著跑）：
   `bash docs/research/health-186-pre-2026-12-29/run.sh "$PWD" <輸出資料夾> 3`
   再照同一個資料夾的 `README.md` 用 `summarize.sh` 與 `compare.py` 對照那裡的結果。
3. **#4525（決策 2427）也改 `WorldDispatch.swift`。** 後合的那張要併 main，並重算 Android 測試裡這個檔的雜湊鎖。
4. 決策 2439 §3 的兩個疑點沒有修：出發時拿計畫的秒數判斷，偶爾讓晚了的車不守限速（環狀線一天 8,612 次出發裡 1 次）；沒有寫實營運時，改道用的是整段時刻而不是剩下的時間。

存檔 131、golden 79 沒有動；`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 沒有動。
