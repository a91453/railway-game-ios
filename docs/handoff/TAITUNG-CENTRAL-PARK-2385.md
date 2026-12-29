# TAITUNG-CENTRAL-PARK-2385：臺東站與中央公園站 1 號出口接回（決策 2385）

## 進度

- 做到哪：兩座模型都接上、測試寫好，Draft PR 已開；上下文壓縮滿 2 次，照規定停手，不再加新內容。
- 驗證：見 `docs/decisions/2385.md` 第 10 節（VERIFIED／UNVERIFIED）。
- 下一步：等 CI 全綠與總控審合；要改善中間月台，照下面「還留下什麼」第 1 項另開工單。

## 工單

- 派工簡報 #360，分支 `claude/project-thread-bim1dr`，認領在工作登記 #3733。
- 存檔版本、golden schema、`GameCore` 不動。`Android/` 只有 `Map3DStationsEngine.kt` 跟著改：拿掉中央公園站的綠棚，與落在 1 號出口裡的一座通用出入口。

## 還留下什麼

1. **臺東站買線以後中間月台被切掉一長條**（整座的 9% 左右）。原因：遊戲把四股鋪成相距 6 m 的一排，真實的軌道分在三座島式月台之間。數字在決策第 3 節。三種做法，現在是 A：
   - **A（現在）**：整座一個模型，接受切掉不到 10%。測試的上限只寫在這一站。
   - **B 拆成兩塊**：大廳與波浪屋頂做一塊，寫 `platformReach`，永遠完整；月台做一塊，自己的 `railHeight`，不合就改用遊戲的月台。沿線座標（登記點為原點、東偏南 6.818° 為橫向）小於 −5 m 的全是月台，大於 6.7 m 的全是站房，沒有三角面跨過去，所以拆得乾淨；拆完每一塊各自要「遠景不超過近景一半」（量過：站房 5,740／2,592、月台 2,112／724，都合）。先例是 `Map3DSendaiKyushuStation`、`Map3DTaichungHSRStation`。
   - **C 改鋪線**：讓四股照真實月台的間距鋪。動到買線規則（Swift 與 Kotlin），要獨立工單。
2. **只買中央公園站這一站時，通用站房伸進 1 號出口約 9 m**（買整條紅線與示範不會）。只買一站時車站在地面上，站房蓋在月台西側。做法：站房選邊時（`Map3DStations.swift` 比較 `blocked`、`shut` 的那一段）把登錄的地標也算進去，讓它改到東側；Kotlin 的 `Map3DStationsEngine.kt` 有同一段。修好後把 `Map3DDecision2385StationsTests.checkExit` 的那個例外拿掉。
3. **實機畫面**沒有看過：兩座的白天與夜裡、買線後的臺東月台。

## 踩到的

- 測試裡要自己呼叫 `builder.planUndergroundExits(…)`，不然地下車站一個出入口都沒有，看起來像是沒有衝突；加上以後才看到有一座插進 1 號出口。
- 改 `Map3DStations.swift` 就要更新 `Map3DStationsGroundTrainsEnginesTest.kt` 的兩個雜湊（全檔與去掉註解的）。
- 玻璃欄杆和玻璃立面用同一個材料時，轉檔加 `--low-panes`，不然欄杆夜裡會亮。
