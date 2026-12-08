# DEBUG-165（2026-12-08）

## 摘要

- 派工：Antigravity 遊戲規劃（第 13 班），0.6.0 (165)（`main @ 631521f17`）發版後例行第 2、3 件（DEBUG-165、CIOPT-29；Mac 本機代理，工作樹 `/tmp/wt-post165-audit`，嚴守本機 Swift 鎖，全程未在本機執行 `swift`／`xcodebuild`／`xctest`）。PR 審查見 [REVIEW-L48](../research/REVIEW_L48_2026-12-08.md)。
- 範圍：164.1 → 165（`6de183987..631521f17`，first-parent 13 次合併 #3245～#3257，共 35 個 commit）。
- **規則程式不動，僅於 CIOPT-29 平衡 `.github/scripts/swift-shards.sh`**：`GameCore`、`GamePresentation`、`RailwayGameApp`、存檔版本（128）、golden schema（77）全不動。
- **結論：CONCERNS（不擋發版）。**
  - 本輪 13 張 PR 無新當機路徑，Linux Swift 6.4 與 Xcode 皆 **0 個編譯器警告**；13 次 `main` push `ci.yml` **0 次失敗**（11 綠、2 取代）；`Release Archive (unsigned)` 綠燈；12-08 每晚 `Placement audit` 四組全綠（驗證 `#3251` 清零 L47 P2-1）；Build 164.1 full lane（`47960445205`）與 12-08 每晚 full lane（`47999326170`）均 **7/7 全綠**。
  - **三個待追項**：
    1. **Build 165 full lane `48042304674`**：`Xcode UI tests, second`（job `147394982113`）於 104m49s `cancelled`（步驟 12 撞 75 分鐘逾時，**0 份當機報告**）。已自日誌與 `ui-second-trace` 精確診斷：**非 `#3248` 預設 3D 開局所致**，而是 `LineDraftSummaryUITests/testTheDraftsLineShowsOnTheRealWorldDemo`（`:189` 迴圈內重複查 `map.frame`）在 hosted `xcode-27` 模擬器觸發長達 **37 分 57 秒（2,276.9 s）** 的無障礙快照鎖死、燒掉 44m51s，重啟 runner 後又疊加既有的 iOS 27.2 Simulator 啟動附著 flake（`testABlankGameHasNoMapStyle`、`testAppleMapLinesUpAfterChangingToSatellite`）；截稿時 `iPad tutorial tests`（`147454621898`）仍於步驟 10 執行中。
    2. **12-08 每晚 `ci.yml` `47996920966`（`c95fddddc`，`failure`）**：除 4/4 `Placement audit` 全綠外，`campaigns-4` 全測 162/162 通過卻在 31m15s 撞 30 分鐘上限（**已由本 PR CIOPT-29 移出 7 個 `GamePresentation` 類別根治**），另 `Timetable checkup` 的 `testFukuokaLines`、`testKumamotoTram`、`testSanyoShinkansen` 超出預算（溯源至 164 尾批日本 GSI `RailCL` 校準 `#3231`/`#3241`/`#3242`，列 REVIEW-L48 P2-2）。
    3. **實機 0.6.0 (164.1) iPadOS 27.3（iPad M4）兩起實測效能／記憶體問題**已納入 §4 並排入 Build 166 P1 追蹤。

## 1. 程式碼靜態審查（`6de183987..631521f17`）

1. **`Sources/GameCore/`（1 張 PR，REVIEW-L48 逐行讀過）**：`#3256`（決策 1235 `TICK-PERF-2`）改寫 `scheduledBerthPath` 共享當步 `DirectionMemo`＋`forbids` 閉包，以及 `TrafficPointIndex` 依車站索引待避計畫。新增行 **0 處**危險寫法，雙刀皆掛進 `AnswerAudit` 驗證位元等價，存檔維持版本 128。
2. **`Sources/GamePresentation/`、`Sources/Map3DMeshData/` 與 `RailwayGameApp/`**：全量掃描新增 Swift 與 Metal 行，**0 處** `try!`、`as!`、`fatalError`、`preconditionFailure`、`unsafeBitCast`、`Task.detached`、`.lazy`、集合強制解包、`DispatchQueue.main.sync` 或 `nonisolated(unsafe)`；共命中 2 處皆人工確認安全（`CabAnnouncerSpeaker.swift:500` `@unchecked Sendable` 僅持不可變 `@Sendable` 閉包、`Map3DMetalView.swift:2546` `values.withUnsafeBytes` 送入 `setVertexBytes`）。
3. **審查新發現**：`#3246` `OSMMapBackground.swift` 刪舊雜湊底圖樣式檔未清 `BaseMapFiles.written`（REVIEW-L48 P2-1）；`#3247` `CabAnnouncerSpeaker.swift` 主執行緒同步解碼／未監聽音訊中斷（P3-1）；`LineDraftSummaryUITests.swift:189` 迴圈內重複查 `map.frame`（P3-2）。L47 遺留之 P2-1（`#3251`）、P3-1（`#3246`）、P3-2／P3-3（`#3255`）皆已全數清零。

## 2. 編譯警告

- **Linux Swift 6.4 建置（`-warnings-as-errors`）**：
  - `631521f17`（`#3257`，165）push run `48042260317`（job `147394783243`，`success`）：**0 個 Swift／Clang 編譯器警告**（log 僅 3 筆既有 `actions/cache` Node 20／`DEP0040`/`DEP0169` 棄用提示）。
  - `b0ba673ff`（`#3256`）push run `48033521039`（job `147364677762`，`success`）與 12-08 夜跑 `47996920966`（job `147242736032`，`success`）：皆 **0 個 Swift／Clang 編譯器警告**。
- **Xcode build（iOS Simulator）**：
  - Build 165 full lane `48042304674`（`631521f17`，job `147395032860`，`success`，92m37s）、`#3257` PR run `48035000110`（job `147369934208`，`success`）與 `#3256` PR run `48026607733`（job `147341292717`，`success`）：皆 **0 個 Swift／Clang 編譯器警告**。log 內警告全為既有環境雜訊（Node 棄用提示、3 筆 `appintentsmetadataprocessor`「no AppIntents.framework」、UI 測試執行期既有 `Accessing Environment<Bool>'s value outside of being installed on a View`）。

## 3. `main` 推送、每晚排程、`Release Archive` 與 full lane

### 3.1 期間的 `main` push `ci.yml`（`6de183987` 之後到 `631521f17`）

13 次合併的 push run：**11 次 `success`、2 次 `cancelled`**（`47979662476` `#3248`、`47982274529` `#3250`，皆被更新合併取代，決策 187 正常）、**0 次 `failure`**。最新 `631521f17`（`#3257`）push run `48042260317` 已 `success`。

### 3.2 `Release Archive (unsigned)`

- `48000773735`（2026-12-08T06:15Z 排程，`dae4b6e72`，job `147255043509`）：**`success`**（45m00s）。
- `47970730430`（`#3246` PR `feae78f24`）：**`success`**。

### 3.3 每晚排程 `ci.yml`

- **`47996920966`（2026-12-08T05:46:50Z，`c95fddddc`，`failure`）**：
  - **4 組 `Placement audit` 全數綠燈**：`taiwan-1`（63m25s）、`taiwan-2`（60m16s）、`japan`（65m51s）、`hong-kong-and-finland`（5m27s）皆 `success`，正式驗證 `#3251` 清零 REVIEW-L47 P2-1。
  - **14/15 Linux 測試分片綠燈**；唯一失敗分片為 **`Swift 6.4 (Linux) / campaigns-4`**（job `147247598173`，31m49s）：162/162 支測試其實**全數通過**（`failed 0, swift test exit code 0, 1785s`），但在印完摘要瞬間遭 30 分鐘步驟上限取消（`Map3DStationLandmarksTests` 單類 1,068.8 s、`KyushuShinkansenOldMapTests` 118.9 s、`Map3DKyushuLandmarksTests` 103.7 s、`KaohsiungLightRailDayTests` 85.4 s）。已於本 PR §5 CIOPT-29 移出 7 類卸載約 511 s 根治。
  - **4/6 時刻體檢綠燈**；2 組失敗於 `TimetableCheckupAllBoughtTests.swift:254`（皆在 164 尾批 `#3231`/`#3241`/`#3242` 日本 GSI `RailCL` 中心線校準後首次跑全量夜檢，列 REVIEW-L48 P2-2）：
    - `Timetable checkup / branch-lines-and-rovaniemi`（job `147247597955`）：`testFukuokaLines`（`fukuoka fksubway:N simple day 1`：`peak gap +3 min > +2`，七隈線實測 +2.1 分、0 沒發 0 誤點）。
    - `Timetable checkup / kyushu`（job `147247597975`）：`testKumamotoTram`（`kumamotocity:A+B simple day 1`：`peak gap +4 min > +2`，熊本市電 B 系統 +4.0 分）與 `testSanyoShinkansen`（`kyushushinkansen:KS+sanyoshinkansen:SY realistic day 1`：`runs late 10 > 7 + 2`、`runs late out of a depot 7 > 5`、`peak gap +16 min > +4`，九州新幹線誤點 8 班最差 30.7 分、瑞穗／櫻花 1 班沒發＋2 班誤點）。

### 3.4 `full-lane-watch.yml` 與近期 full lane

- **Build 164.1 full lane `47960445205`**（2026-12-08T01:11Z，`6de183987`）：**`success`**（7/7 實跑工作全綠，含 `Xcode UI tests, second` 77m36s 與 `iPad tutorial tests` 26m35s，正式結案 DEBUG-164 追蹤項）。
- **12-08 每晚 full lane `47999326170`**（2026-12-08T06:05Z，`c95fddddc`，由 `ios-full-lane.yml` `47999304676` 觸發，**已含 `#3248` 預設進 3D**）：**`success`**（7/7 實跑工作全綠，含 `Xcode UI tests, second` 89m24s 與 `iPad tutorial tests` 24m45s）。
- **`full-lane-watch.yml` `48009296895`**（2026-12-08T07:17Z 排程）：**`success`**。

### 3.5 Build 165（`631521f17`）的 full lane `48042304674` 精確診斷

由 `ios-full-lane.yml` `48042279348` 於 `2026-12-08T10:41:25Z` 觸發 **`ios-build.yml` run [`48042304674`](https://github.com/a91453/railway-game-ios/actions/runs/48042304674)**（`main @ 631521f17`）：

- **已 `success`**：`Changes`（`147394489510`）、`Pick the Mac or a hosted runner`（`147394982191`）、`Xcode build (iOS Simulator)`（`147395032860`，92m37s）、`Xcode UI tests, lessons (iOS Simulator)`（`147394982306`，74m13s）、`Keep only the newest compilation cache`（`147447461545`）。
- **仍在執行**：`iPad tutorial tests (iOS Simulator)`（job `147454621898`，`12:27:27Z` 開始）：步驟 1–9（含 Build 與 Boot iPad Simulator）皆已 `success`，截稿時步驟 10 `iPad tutorial tests (bilingual and large text)` 執行中（**未見最終 `conclusion == success` 絕不標綠**）。
- **失敗／取消深入追查：`Xcode UI tests, second (iOS Simulator)`（job `147394982113`，hosted `xcode-27-arm64` MacCloud，`10:42:32Z -> 12:27:21Z`，總計 104m49s，`cancelled`）**：
  - 完整下載 job 日誌（14,422 行）與 `ui-second-trace` artifact（`ui-second-trace.log`，1,006 行）；`ui-second-crash-reports` **0 份檔案（無當機報告）**。
  - **首先排除 `#3248`（預設進 3D）影響**：`ContentView.open3DOnStartIfEnabled()` 對所有含 `-ui-test` 參數的行程維持 2D 開局，且日誌確認各測試均直接進 2D 地圖；另同一套測試在已包含 `#3248` 的 `47999326170`（`c95fddddc`）也完整通過。
  - **精確時間線與根因**：
    1. `11:08:59Z–11:20:26Z`：熱身測試、`HUDAlignmentUITests`（11/11）與 `LineDraftSummaryUITests/testTheDraftsLineShowsOnTheDemoMap`（125.6 s）**全數通過**。
    2. **主因 — `LineDraftSummaryUITests/testTheDraftsLineShowsOnTheRealWorldDemo` 單測耗掉 44 分 51 秒（`11:20:26Z -> 12:05:17Z`）**：開實景示範並暫停時鐘後，於 `11:21:17Z` 進入 `stationPoints()`（`LineDraftSummaryUITests.swift:167-190`）。因第 189 行在 `compactMap` 迴圈內對每一站重複讀 `map.frame.minX` 與 `map.frame.minY`（REVIEW-L48 P3-2），連續發送 22+ 次 `Find the "map" Any` 無障礙樹查詢（日誌 L12620–L12642）；對照 `ui-second-trace.log`，PID `53007` 自 `11:22:00` 起出現 24.3 s → 36.7 s → 21.9 s 停頓，隨後於 `11:23:24 -> 12:01:20` 在 `Requesting snapshot of accessibility hierarchy` 處**徹底凍結 2,276.9 秒（37 分 57 秒）**（`action frames 4 in 2276938 ms, longest gap 2276890 ms`）。直到 `12:01:23Z`（開測 41 分鐘後）CoreSimulator／AX IPC 解鎖，`xcodebuild` 才得以回報 `exceeded execution time allowance of 8 minutes` 與 `LineDraftSummaryUITests.swift:189: Failed to get matching snapshot: Timed out while evaluating UI query`，於 `12:05:17Z` 重啟 runner（單測就吃掉 75 分鐘步驟上限的 60%）。
    3. **次因 — 重啟後疊加既有的 iOS 27.2 Simulator 啟動附著 flake（`12:05:18Z -> 12:11:21Z`，燒掉 6m03s）**：
       - `RealWorldMapUITests/testABlankGameHasNoMapStyle`（`:364` `app.launch()`）2/2 報 `Application 'io.github.a91453.RailwayGame' does not have a process ID`（140.1 s + 103.9 s）；
       - `RealWorldMapUITests/testAppleMapLinesUpAfterChangingToSatellite`（`:328` `app.launch()`）第 1 次報 `Failed to get background assertion for target app with pid 62806`（17.2 s）、第 2 次報 `does not have a process ID`（102.1 s）。
       - 核對 `ui-second-trace.log`，這三次啟動的 PID `59556`、`62806`、`66787` 皆以 ~60 fps 穩定繪圖（`max_gap` 314–407 ms）且 0 份當機報告，屬與 DEBUG-164 相同的 iOS 27.2 Simulator XCTest 附著 flake。
    4. `12:11:21Z -> 12:24:38Z`：後續 5 支 `RealWorldMapUITests` 全數通過（`testTheLoadingScreenGoesBackToTheStartScreen` 第 1 次載完太快、第 2 次通過；`testThePlatformConfirmStaysAboveTheDockUnderATallBanner` 耗時 254.3 s），執行至 `testTheRealWorldDemoShowsMovementAuthorityAndItsCreditOpensTheDataSources`（PID `89387`）時於 `12:24:38Z` 觸發 **`The action 'UI tests, second' has timed out after 75 minutes`**，`SettingsUITests` 與 `StartSaveFlowSmokeTests` 未及執行。
  - **後續處置**：本案屬 hosted iOS 27.2 Simulator 無障礙快照鎖死＋既有啟動附著 flake（無 App 當機），待 `iPad tutorial tests` 結束後重跑 `48042304674`，並於 Build 166 順手修 `LineDraftSummaryUITests.swift:189` 把 `map.frame.origin` 提到迴圈外（REVIEW-L48 P3-2）。

## 4. 實機 0.6.0 (164.1) iPadOS 27.3（iPad M4）診斷摘要（Build 166 P1）

今日以 0.6.0 (164.1) 於 iPadOS 27.3（iPad M4）長時實測檢出兩起高影響效能／記憶體問題，屬既有路徑（非本輪 PR 引入），已排入 Build 166 P1 專項處理：

1. **路線面板轉移估算重複建構乘客路徑圖（`MODESHIFT-ROUTE-GRAPH-REUSE`，Build 166 P1）**：
   - 呼叫鏈：`LinesPanel.workOutModeShift`（`LinesPanel.swift:2647`）→ `GameWorld.lineModeShift`（`ModeShiftText.swift:117`）→ `modeShiftLosses(from:)`（`ModeShift.swift:169`）→ `dailyDemandDetails(from:)`（`PassengerDemand.swift:463`）→ `currentTouristFlows()`（`Tourism.swift:1428`）→ `PassengerRouteGraph.init(world:)`。
   - 根因：對每個起點站呼叫 `dailyDemandDetails(from:)` 時，第 471 行 `currentTouristFlows()` 與第 475 行 `PassengerRouteSearches(graph: PassengerRouteGraph(world: self))` 各重建一次整張路網圖；在 184 站地圖上開啟路線面板單次估算即重建 **368 次 `PassengerRouteGraph`**，實測耗費 **`CPU 90 s / 166 s`**。修法為於整批起點估算外層共構並重用同一份 `TouristFlows` 與 `PassengerRouteGraph`。
2. **2D 6000× 長停頓＋3D 跟車超預算送面與 `RenderBox` `SIGABRT`（Build 166 P1 調查）**：
   - 2D 6000× 高倍速運行期間出現最長 **15.1 秒**主執行緒長停頓；切換至 3D 跟車後，即便負載階梯已降至 `Map3DDeviceTier.lower`（動態預算 `250,000` 三角形、靜態場景基準 `1,000,000` 三角形），單幀仍送出 **`2.54M` 三角形／`140` 個場景塊**，App 記憶體攀升至 **`2.88 GB`** 後於 `QuartzCore → RenderBox` 觸發 **`SIGABRT`**。須於 Build 166 調查 3D 跟車塊預算上限（`Map3DSceneBudget` 遠景／串流塊上限與釋放時機）、記憶體水位回壓與 `RenderBox` 資源耗盡關聯。

## 5. CIOPT-29（Linux 15 分片跨五次全跑分析與調整）

拉取 CIOPT-28（`#3245`）之後全部五次完整 15 分片 Linux 執行（共 75 個 shard log），解析所有 Test Suite 實測秒數並跨次比對排除單次慢 runner 雜訊：

| 執行 | Run ID | Commit | 壁鐘範圍（最短～最長） | 測試總秒數範圍 | `campaigns-4` 測試／壁鐘 | `rest-1` vs `rest-2` 測試秒 | `has no CLASS_WEIGHTS` |
|---|---|---|---|---|---|---|---|
| #3256 push 全跑 | `48033521039` | `b0ba673ff` | 714 s（11.9 m, `-10`）～ **1,333 s（22.2 m, `-4`）** | 586 s ～ **1,218 s** | **1,218 s**／22.2 m | 765 s vs 690 s | **0 筆** |
| #3256 PR 全跑 | `48026601885` | `aac31a018` | 791 s（13.2 m, `-10`）～ **1,407 s（23.4 m, `-4`）** | 600 s ～ **1,210 s** | **1,210 s**／23.4 m | 770 s vs 689 s | **0 筆** |
| 12-08 每晚排程 | `47996920966` | `c95fddddc` | 739 s（12.3 m, `-2`）～ **1,909 s（31.8 m, `-4` TIMEOUT）** | 594 s ～ **1,785 s** | **1,785 s**／31.8 m（**紅燈**） | 734 s vs 625 s | **0 筆** |
| #3247 push 全跑 | `47974365066` | `c34d23c20` | 867 s（14.4 m, `-13`）～ 1,371 s（22.9 m, `-1`） | 596 s ～ **1,212 s** | **1,212 s**／22.6 m（第 2） | 841 s vs 725 s | **0 筆** |
| #3245 push 全跑 | `47968808852` | `8ecfc4919` | 754 s（12.6 m, `-5`）～ **1,379 s（23.0 m, `-4`）** | 582 s ～ **1,204 s** | **1,204 s**／23.0 m | 727 s vs 727 s | **0 筆** |

- **CIOPT-28 驗證與新瓶頸定位**：
  - CIOPT-28 已成功將 `campaigns-8` 降至五次中位數 **715 s**（平均 779 s、壁鐘 14.1–17.5 m），完全退出最重前三。
  - **真實嚴重失衡集中在 `campaigns-4`**：五次中有四次居全場最慢（另一次第 2，差 0.3 分），快 runner 即達 1,204–1,218 s（22.2–23.4 m），12-08 夜跑遇慢 runner 更衝上 **1,785 s（31.8 m）直接觸發 30 分鐘逾時失敗**。主因是 `Map3DStationLandmarksTests` 隨九州車站與佐世保站持續成長至 **713–1,069 s**（中位數 719.3 s、舊權重 821），同片又掛載 `KyushuShinkansenOldMapTests`（中位數 80 s）、`Map3DKyushuLandmarksTests`（74 s）、`KaohsiungLightRailDayTests`（62 s）、`RealLineBoughtAgainTests`（39 s）、`Map3DStreetScootersTests`（36 s）、`Map3DSignTests`（29 s）、`UndergroundStationsTests`（29 s）等 20 個類別。
  - 最輕的五個 campaign 分片在五次中持續有顯著餘裕：`campaigns-10`（中位數 **596 s**、平均 **662 s**，4/5 次低於 600 s）、`campaigns-9`（中位數 **658 s**、平均 **741 s**）、`campaigns-6`（平均 **738 s**、最高僅 865 s／16.6 m）、`campaigns-8`（中位數 **715 s**、平均 779 s）、`campaigns-12`（中位數 **725 s**、平均 774 s）。
  - `rest-1`（中位數 765 s）與 `rest-2`（中位數 690 s）壁鐘皆在 12.4–17.6 m，健康平衡。
- **權重核對**：75 個 shard log 全數 **0 筆** `has no CLASS_WEIGHTS entry` 與 **0 筆** `weight out of date` 警告；本輪新增測試類（`TickPerf1235Tests` 2.3 s、`Map3DCameraGuardTests` 0.2 s、`Map3DCameraRelativeShaderTests` 0.2 s、`CabAnnouncerTests` 0.5 s、`ManualDriveTests` 1.0 s、`MapPackDownloadsTests` 3.9 s）皆輕量。惟 15 個既有機制重類實測高於舊權重 1.25–1.74 倍（含 `Map3DStationLandmarksTests` 821 → 1,069、`NippoLineTests` 216 → 376、`Map3DSceneRebuildTests` 207 → 280、`RealRailwayTracingTests` 125 → 184 等），另 `rest` 內有 9 個未列權重類別達 10–25 s（最重為 `Map3DPushPullTests` 24.9 s、`Map3DLandmarkPlinthTests` 22.4 s）。
- **本 PR 調整（`.github/scripts/swift-shards.sh`）**：
  - 自 `campaigns-4` 移出 **7 個 `GamePresentationTests` 類別**（全為表現層測試，不改變任何 PR 觸發層級）：
    - `KyushuShinkansenOldMapTests`（中位數 80 s）與 `Map3DKyushuLandmarksTests`（74 s）：`campaigns-4` → `campaigns-10`（類別和五次中位數 586 → ~741 s、最慢 908 → ~1,058 s）。
    - `KaohsiungLightRailDayTests`（62 s）與 `Map3DStreetScootersTests`（36 s）：`campaigns-4` → `campaigns-9`（647 → ~745 s、最慢 905 → ~1,002 s）。
    - `RealLineBoughtAgainTests`（39 s）：`campaigns-4` → `campaigns-6`（777 → ~816 s、最慢 850 → ~905 s）。
    - `Map3DSignTests`（29 s）：`campaigns-4` → `campaigns-8`（705 → ~734 s、最慢 905 → ~934 s）。
    - `UndergroundStationsTests`（29 s）：`campaigns-4` → `campaigns-12`（715 → ~744 s、最慢 1,049 → ~1,078 s）。
    - 調整後 `campaigns-4` 預估卸載約 **347 s**（慢 runner 約 **511 s**），五次類別和中位數由 **1,202 s → ~855 s**、12-08 慢 runner 夜跑由 **1,770 s（31.8 m 逾時）→ ~1,259 s（~23.3 m，距離 30 分上限 >6.5 分）**；全場 13 個 campaign 分片五次平均落於 **767–936 s**（極差由 664 s 縮至 169 s）。
  - 同步更新 `CLASS_WEIGHTS`：調升 15 個偏低權重至五次最大值（無任何權重下調），並補列 11 個未列權重類別（9 個 `rest` ≥ 10 s 類別＋`MapPackDownloadsTests:4`、`TickPerf1235Tests:3`），模擬驗證 `rest-1`／`rest-2` 維持平衡（663 s vs 682 s）。
  - 本機驗證：`bash -n .github/scripts/swift-shards.sh` 通過、Python 檢核 13 分片 249 個類別與 HEAD 完全無缺無重且 394 個 `CLASS_WEIGHTS` 零重複、全部類別均存在於 `Tests/`；因 macOS 內建 `/bin/bash` 為 3.2.57（不支援 `declare -A`），完整 `swift-shards-selftest.sh` 與 15 分片實跑交由本 PR 的 Linux CI 驗證。

## 6. 留給下一個

- 確認 Build 165 full lane `48042304674` 的 `iPad tutorial tests`（`147454621898`）最終結果，並重跑 `48042304674` 以取得 `Xcode UI tests, second` 綠燈；同時排修 `LineDraftSummaryUITests.swift:189`（REVIEW-L48 P3-2）。
- 追蹤 REVIEW-L48 P2-1（`OSMMapBackground.swift` `BaseMapFiles.written` 過期快取）與 P2-2（12-08 每晚 `Timetable checkup` 福岡／熊本／山陽九州預算同步）。
- 追蹤 Build 166 兩項實機 iPadOS 27.3 P1：`MODESHIFT-ROUTE-GRAPH-REUSE`（368 次重複建圖）與 `2D 6000×` 長停頓／3D 跟車 `2.54M` 三角形＋`2.88 GB` `RenderBox SIGABRT`。
- 追蹤本 PR 合併後下一次 15 分片全跑，確認 `campaigns-4` 壁鐘回到 20–24 分安全範圍。
- 下一份 DEBUG 從 `631521f17` 之後看。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps（Build 165 本身尚未在實機驗證；§4 為 164.1 iPadOS 27.3 實測結果）。
- Build 165 full lane `48042304674` 的 `iPad tutorial tests`（`147454621898`，截稿時仍執行中）與重跑後的 `Xcode UI tests, second`。
- HEALTH-165 行車健康報告（另交 Colab High-RAM 執行）。
- 本 PR `.github/scripts/swift-shards.sh` 之完整 `swift-shards-selftest.sh`（需 Linux bash 4+）與 15 分片新壁鐘（待本 PR 的 Linux CI 實跑確認）。
