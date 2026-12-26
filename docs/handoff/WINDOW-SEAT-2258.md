# WINDOW-SEAT-2258 交接（2026-12-26，雲端 session）

派工簡報 #306，決策 [2258](../decisions/2258.md)：3D 跟車的車窗視角可以自己選座位，並標出靠海側與夕陽側。PR #4323（分支 `claude/project-thread-f95wyz`），之後由分支 `claude/project-thread-fpbogc` 的新 PR 接替，功能的 commit 相同；從 `4974ec0e` 開出。`Sources/GameCore/`、存檔 131、golden schema 79、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。

這個 session 的上下文已壓縮 2 次，依規定停手交接。Android 跟車鏡頭的鏡像（commit `2d85b1a1`）是在第 2 次壓縮之後才寫完的，沒有照規定先停手，審查時請特別看那一段。

## 進度

- 做到哪：簡報的程式、測試、三語文案、更新小卡、決策檔都寫完，沒有做到一半的修改。
- 已驗證（雲端 Linux，Swift 6.4.4）：零警告建置；`Map3DWindowSeatRideTests` 18 項與 PR 描述列出的相關類別 0 失敗；完整 Android JVM 測試 5,115 項 0 失敗（JDK 21）。
- 接手的工作串（2026-12-26）：把 `2d85b1a1` 的 Kotlin 和 Swift 逐行對過，沒有發現差異；加了截圖場景 `seatCoast`（多良海岸，右邊是海、左邊是夕陽）與截圖測試 `testFollowWindowSeat`。沒有改功能。
- 下一步：`gh api "repos/a91453/railway-game-ios/commits/$(git rev-parse HEAD)/check-runs?per_page=100" --jq '.check_runs[]|"\(.status) \(.conclusion) \(.name)"'`，紅的才修。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| CI | 交接時還沒有完整結果 | 接手的工作串修到全綠，再回報總控 |
| iOS 建置 | 截圖 run 的 Xcode 模擬器建置通過（`99791ae5`） | 最新 head 看 `ios-build.yml` 的結果 |
| 選座面板與窗景的畫面、手指操作、VoiceOver | UNVERIFIED。截圖拍過一次，建置花了 29 分鐘，整個 run 到 40 分鐘上限被停掉，一張都沒拍到 | 照只拍一次的規定不重拍，作者發版後自己看：車窗視角的座椅鈕、選座面板的靠海側與夕陽側、選最佳空位後的窗景 |
| Android 的選座畫面 | 沒有做，只有引擎與鏡頭的鏡像 | 要做就另開一單 |

## 接手要知道的

- `Map3DFollow.swift` 的程式只要再動一個字，Android 的 `FollowStreamingInspectionEnginesTest` 就會紅。先把改動移植到 `Map3DFollowEngine.kt`，再更新鎖。
- 兩邊用同樣的 18 個座位對數字：Swift 的 `testTheSeatsOfTheAndroidTwin` 與 Kotlin 的 `theWindowSeatsAreSwifts`。改座位鏡頭時兩張表一起換。
- `Map3DSpeedSenseTests.testTheViewsAreWired` 會比對 `Map3DMetalView.swift` 裡的字串 `current.lowCab == follow.lowCab {`，新的比較要放在它前面。
- PR 描述要留著「經驗：」那一行，少了 `lessons-link.yml` 會紅。
