# GAMECORE-EDGES-2183 交接（2026-12-25，雲端 session）

派工簡報 #271，決策 [2183](../decisions/2183.md)：修好四批 Android 移植時查到的 GameCore 邊界缺陷。分支 `claude/project-thread-nwwp5i`，從 `301c55cd` 開出。存檔 131、golden schema 79、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。

這個 session 的上下文已壓縮 2 次，依規定停手交接；程式、測試、決策與更新小卡都寫完了，沒有做到一半的修改。

## 進度

- 做到哪：簡報的四項修正、Kotlin 對照、兩邊的回歸測試、決策檔、更新小卡都完成。
- 已驗證：golden、存檔、重播沒有任何答案改變；Swift 相關類別與 Android 8 個類別 207 項全過，清單在決策 2183 第 7 節。
- 下一步：看這張 PR 的 CI（`gh api repos/{owner}/{repo}/commits/<head>/check-runs`）；全綠後由總控審合。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| 完整測試、release 建置、JDK 17 | 本機沒跑（本機是 JDK 21） | 交 CI；紅了只修紅的那幾項 |
| 單一軌道高低差上限 8,192 | 只評估，沒有改 | 建議做法在決策 2183 第 4 節；要做就另開一單、另領決策號 |
| 更新小卡的日文 | 小卡只有中、英兩行，`WhatsNewTests` 不收第三行 | 照平常的流程，發版時補 |
| 黃金對拍的產生程式 | 沒有留在倉庫（和前四批一樣） | 要改對拍案例時，照 Kotlin 測試裡的案例重寫，先在未改的 GameCore 上重現既有雜湊 |

## 接手要知道的

- `PassengerLegFlows.swift`、`PassengerRouteSearch.swift`、`MapExpansion.swift`、`SeamlessTunnelTransitionState.swift`、`EmptyRunWaits.swift`、`TrackGeometry.swift` 的程式只要再動一個字，Android 測試裡的原檔鎖就會紅；`TrackGeometry.swift` 另外被 `TrackClearanceFoulingTest` 用短雜湊鎖著。
- `TrackGeometry.stretch(from:to:)` 故意沒有改：交出長度是零的線段會讓淨空檢查除以零而中止（決策 2183 第 2 節）。
