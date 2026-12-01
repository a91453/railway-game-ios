# DEBUG-157（2026-12-01）

## 摘要

- 派工：157 發版後例行第 2 件（串「完成 157 發版後例行公事」，雲端 Claude）。健檢見 [HEALTH-157](../research/HEALTH_157_2026-12-01.md)。
- 範圍：156 → 157（`1361ed0b8..6151c3b95`，first-parent 71 個合併 #2928～#3000；`Sources/` 與 `RailwayGameApp/` 共 347 檔 +65,769／−21,837 行，其中 `Sources/GameCore/` 11 檔 +626／−26 行）。
- **只量、不改規則**：`GameCore`、存檔版本（維持 116）、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/` 與決策編號都不動。這張 PR 只改一支 UI 測試（`SettingsUITests`）。
- **結論：CONCERNS。** 沒有新 crash、沒有編譯警告；`main` 的紅燈都已修或有人在修；157 的 full lane 紅三支 UI 測試（一支是測試跟不上 #2964，本 PR 修；兩支見 §3）；健檢有兩格新退步（HEALTH-157 §0）。

## 1. 程式碼靜態審查（`1361ed0b8..6151c3b95`）

1. **`Sources/GameCore/`（11 檔）**：
   - `#2935`（決策 1072，`CareerGoal.swift` 新檔、`GameWorld.swift`）、`#2965`（決策 1090，`Freight.swift`、`LandDemand.swift`、`Operations.swift`）：經濟，不動行車。新增的 `CareerGoal` 全以 `guard`／`Optional` 處理，沒有強制解包。
   - `#2938`（`ServicePath.swift`、`LineRoutePreference.swift`，新幹線直通）與 `#2956`（`HeadwayOvertake.swift`、`ScheduledOvertakeTracks.swift`、`PlatformList.swift`、`ServicePath.swift`、`ScheduledTraffic.swift`，高鐵直達車過站走正線）：新增的三個迴圈（二分搜尋 `while lo < hi`、月台清單 `while index < platforms.count`、BFS `while !frontier.isEmpty`）都有明確收斂條件；沒有新增 `try!`、`as!`、`fatalError` 或強制解包。**`#2956` 沒有決策檔**，見 §4。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`**：新增的強制解包集中在 `Map3DRoadBridges` 的併查集（`deckOf[root(n)]!`，每個編號先放進 `deckOf` 才查）與 `rows.min()!…rows.max()!`（前面有非空判斷）；`realWorldRegions.firstIndex(of:)!` 比較的兩值都取自同一陣列。沒找到會在玩家資料上當掉的路徑。

## 2. 編譯警告

- **157 full lane Xcode build**（`ios-build.yml` run `46703392159`，`6151c3b95`，job `142843276861`）：**0 個 Swift／Clang 編譯器警告**。
- **雲端 Linux Swift 6.4.0 release 建置**（`6151c3b95`，`swift build -c release -Xswiftc -enable-testing --build-tests`，2,496 秒）：**0 個警告**。

## 3. `main` 推送與 full lane

### 3.1 期間的紅燈（push `ci.yml`）

| commit | 紅的 job | 原因 | 狀態 |
| --- | --- | --- | --- |
| `d33b12165`（#2985）、`2de5d7ebd`（#2992） | `selected-4` | #2985 換調色盤後沒更新 `hashes.lock.json`（`Map3DModelPackLockTests.testEveryModelIsAsLocked`，12 個模型） | 已由 #2998 修 |
| `606026615`（#2990） | `rest-1` | 30 分逾時，0 失敗 | runner 慢／分片太重，見 #3001 |
| `b2d19f31f`（#2956）、`6151c3b95`（#3000）、`e12d9bcc4`（#3002，157 之後） | `rest-2` | 30 分逾時，0 失敗 | 已由 #3001（CIOPT，規劃串）修；`7d0a79bed` 起 `main` 綠 |
| `69ea46713`（#2989） | `campaigns-1`、`campaigns-10` | 30 分逾時，0 失敗；同碼下一輪 19～22 分 | runner 慢，不改 |

### 3.2 每晚體檢（`ci.yml` schedule，run `46602058064`，`8a9079e20`）

- **福岡地下鐵**（`TimetableCheckupAllBoughtTests.testFukuokaLines`）：四組比 `main` 差（尖峰間隔 +5～+10 分，預算 +4／+8；空港線擬實誤點 44 > 41 + 2）。來自 #2954（決策 1067，箱崎線直通空港線）。**由 #3010（REVIEW-L42 P2-1，錯開箱崎線直通的發車時刻）修，未合。**
- **日本放置稽核**（`Map3DPlacementAuditTests.testWholeAuditHoldsItsBaseline`）：`D6 japan 10 > 9`，多一處擺錯（車站壓到車道一類）。**還沒找出是哪張 PR**，留給下一張（§4）。
- **台灣捷運**（`testTaiwanMetroLines`：`tymc:A simple` 123 > 92 + 4、`trtc:BR realistic` 159 > 149 + 7、`tymc:A realistic` 沒發 2 > 1）與 `ntdlrt:V+VB simple`（4 > 1 + 2）：156 就有的舊項目（DEBUG-156 §4），交 #2943（Claude 本機）。

### 3.3 157 的 full lane

157 發版前沒跑 full lane；發版後在 `6151c3b95` 手動開（`ios-build.yml` run `46703392159`）：lessons、iPad 教學綠；**Xcode build 與 second 兩個 job 紅，三支測試**：

1. `SettingsUITests`：#2964（決策 1088）在音樂與音效開關之間加了音樂情境兩列，手機橫放時 List 還沒做出音效開關那列，`appears(within:)` 找不到。**測試跟不上畫面，不是 App 的錯**：本 PR 改成 `dragUntilWhollyOnScreen(_, clearOf: .slider)` 拖過去（同檔另一處一併改）。
2. `RealWorldMapUITests`（最大字級）：`realWorld.start` 10 秒內沒出現，`236347e` 時還綠。
3. `CoverageShortcutUITests.testTheBuildingLayerShowsWhileBuildingAndGoesWithTheTool`：啟動 App 時「no process ID」，跑了兩次（237 s、134 s）都失敗；`236347e` 時綠。

本分支上用 `only_testing` 重跑這三支（`ios-build.yml` run `46727656090`）：

- `CoverageShortcutUITests`：**過**（71 s）。full lane 那次是 Simulator 啟動 App 失敗，不是 App 的錯。
- `SettingsUITests`：音效開關那段過了，但後面的音樂音量滑桿現在在音效開關**上面**（音樂開關 → 音樂音量 → 音樂情境兩列 → 音效開關），捲到音效開關後 List 丟掉那列、往下拖 24 次都回不來。**本 PR 第二個 commit 改成先檢查音樂音量、再去音效開關**；車站鈴聲與其他音效照舊在後面。重跑 `SettingsUITests` 九支全過（run `46738490444`）。
- `RealWorldMapUITests.testTheRealWorldMapIsReachedWithTheLargestText`：**仍紅**。點台北那列後 10 秒內找不到 `realWorld.start`（Build Here，工具列按鈕）；整支跑 440 s（上限 600 s），光捲地點清單就 217 s。`RealWorldPicker.swift` 在 156 之後沒改過；只在 full lane 跑、不擋 PR。**沒修**，原因未查清（§4）。

## 4. 留給下一個

- **`#2956` 的兩格退步**（HEALTH-157 §0）：台灣高鐵擬實誤點 91 → 110/202、機捷改建後簡＋控沒發 6 → 10 且逐分死結 8 列。**已二分：在 `#2956` 的前一個合併 `6060266` 這三格（含機捷新局預設）都和 156 逐欄相同，所以是 `#2956`。**改它的超車／過站規則前先讀 `depot-work` skill，修好後重跑這三格與 `thsr` 的最高倍速格。
- `#2956` 改了 `GameCore` 行車規則卻沒有決策檔；補決策或在修退步的 PR 一起寫。
- 日本放置稽核 `D6 japan 10 > 9`：從 `1361ed0b8` 起逐個合併跑 `Map3DPlacementAuditTests` 找出哪張。
- 福岡地下鐵每晚體檢：#3010 合併後看下一次每晚體檢。
- `RealWorldMapUITests.testTheRealWorldMapIsReachedWithTheLargestText`（full lane）：157 與本分支各紅一次，同一處（點台北後沒有 Build Here）；`236347e` 的 full lane 還綠。下一步在 Mac 用 Simulator 以最大字級、手機橫放手動走一次。
- 157 自動存檔讀不回（#3012，決策 1101）是發版後玩家回報，不在這份量得到的範圍；158 發版前必須合。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。
- `RealWorldMapUITests`（最大字級）為什麼點了台北後 Build Here 不見：要在 Mac 的 Simulator 上看畫面。
- 含 #3001、#3010 之後的每晚完整 `ci.yml` 還沒跑。
