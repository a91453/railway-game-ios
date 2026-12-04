# DEBUG-161（2026-12-04）

## 摘要

- 派工：0.6.0 (161) 發版後例行第 2、3 件（DEBUG、CIOPT；串「跑 161 發版後健檢」，雲端 Claude）。健檢見 [HEALTH-161](../research/HEALTH_161_2026-12-04.md)，PR 審查見 [REVIEW-L45](../research/REVIEW_L45_2026-12-04.md)。
- 範圍：160 → 161（`57dae0c17..1b26e0336`，first-parent 54 個合併 #3070～#3125）。`Sources/` 與 `RailwayGameApp/` 共 217 檔 +39,058／−9,505 行，其中 `Sources/GameCore/` 15 檔 +674／−84 行。
- **規則一個都不動**：`GameCore`、存檔版本、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/`、`swift-shards.sh` 都不動。這張 PR 改的程式只有一支 UI 測試（§3.3）與 CI 的看門工具（§3.4）。
- **結論：CONCERNS。** 沒有新 crash 路徑，Linux 與 Xcode 都 0 個編譯警告，期間 `main` 的 push run 沒有紅。但 **160 的每晚 full lane 其實是紅的**（§3.3，DEBUG-160 寫綠是看錯 run），而且 `full-lane-watch.yml` 從 11-25 起就看不到每晚的 full lane（§3.4）；兩件都在這張 PR 修。161 是 Chien 說「先發」、沒等 full lane 就發的，Mac 本機的 full lane 還在跑（§3.5）。

## 1. 程式碼靜態審查（`57dae0c17..1b26e0336`）

1. **`Sources/GameCore/`（六張，REVIEW-L45 逐行讀過）**：新增程式沒有 `try!`、`as!`、`fatalError`、強制解包。#3115 的 `Train.type` `didSet` 在初始化與讀檔時不觸發，舊存檔的車保留舊的滿載上限。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`**：新增行沒有 `try!`、`as!`、`fatalError`、`preconditionFailure`、`lazy.…first`（159 當機的樣式）。新的併行寫法三處：`RetiredBuffers: @unchecked Sendable`（#3119，只把要釋放的 `MTLBuffer` 帶到 GPU 完成回呼裡丟掉）、`Map3DSceneStreaming` 兩個 `Task.detached`（#3088、#3103），讀過都沒有共用的可變狀態（REVIEW-L45）。唯一新的強制解包 `axles.last!-axles.first!`（#3110）用在同一處寫死的非空陣列。

## 2. 編譯警告

- **雲端 Linux Swift 6.4.3 release 建置**（`1b26e0336`，`swift build -c release -Xswiftc -enable-testing --build-tests`）：2,279 秒，**0 個警告**。
- **Xcode build**：161 的 commit 沒有自己的 iOS run（本機發版，`main` 的 push 不跑 `ios-build.yml`）。#3123 最後一個 head `5e67169f1` 的樹和 `1b26e0336` **完全相同**（`git diff` 沒有差），讀它的 `ios-build.yml` run `47345493484`，build job `145087273389`（作者的 Mac 執行器）：**0 個 Swift／Clang 編譯器警告**。log 裡的 `warning:` 只有 `appintentsmetadataprocessor` 的「no AppIntents.framework」3 次，與 UI 測試執行期的「Accessing Environment<Bool>'s value outside of being installed on a View」4 次（145 就有，DEBUG-146）。

## 3. `main` 推送與 full lane

### 3.1 期間的紅燈（push `ci.yml`，`57dae0c17` 之後到 `1b26e0336`）

**沒有紅的 push run**：54 次裡 35 次綠，19 次被更新的合併取代（cancelled，決策 187 的並行群組），每次都和最後一次成功的 push run 比，中間沒有沒測到的 commit。

### 3.2 每晚完整 `ci.yml`

- `47180495751`（`d2b0be53c`，12-04 01:37 台灣那次）：紅在 `Timetable checkup / branch-lines-and-rovaniemi`（宜蘭線簡化第 1 天比預算差）與 `Placement audit (whole)` 跑滿 90 分被取消。兩件都是 assets-2 `docs/priorities/HEALTH-161.md` 的第 1、4 項，Mac claude-max 工作單 8 在修（#3131 宜蘭線、#3127 夜跑稽核分三個工作），這裡不重派。
- 每晚時刻體檢福岡簡化的紅（DEBUG-160 §3.4，#3052）由 #3097（決策 1129）修；HEALTH-161 第 2、3 項（福岡七隈線擬實誤點 40、熊本市電出庫誤點 8）工作單 10 在修。

### 3.3 160 的每晚 full lane 其實是紅的

DEBUG-160 §3.4 寫「每晚 full lane `47185686249` 綠」，**看錯了 run**：`ios-full-lane.yml` 只負責判斷要不要跑、然後用 `gh workflow run` 起一個 `ios-build.yml`，自己幾秒就 success。真正的 full lane 是它起的 `ios-build.yml` run `47185714975`（`d2b0be53c`），**failure**：

- `Xcode UI tests, lessons`：`Feature284To286UITests.testBlueTrainAndHaiFengHaveAReachableSightseeingNoteAndChoice` 兩次（`-retry-tests-on-failure`）都紅在 `Feature284To286UITests.swift:222`：`Cannot reveal "line.staff.catalog" Button`。同一工作的 `LessonUITests.testDoubleTrackIsReachableInTheFifthLesson` 第一次紅、重試綠（偶發，不算）。
- 原因：#3053（160，決策 915 後記，「型錄直接買車開始營運」）。線還沒有車時，型錄的「購買 N 列並開始營運」會買車開線；線一有車，`LinesPanel.trainsSection` 就不放 `staffSection`（`line.staff.catalog` 在裡面），改放 `headwaySection` 與 `refitSection`（`line.refit.catalog`）。#3053 改了這支測試的第一段（期待「購買」），第二段「線開了之後選這款」還去找 `line.staff.catalog`。這支只在 full lane 的 lessons 工作跑，#3053 的 gate 清單沒有它，所以合併時沒人看到。
- 修法（這張 PR）：第二段改開 `line.refit.catalog`。型錄的 `chooseTitle` 在沒有 `startsAtHeadway` 時是「選這款」，測試第二段的期待不用改；測試的用意（線有車後「選這款」關掉型錄、保留選的車種）不變。只改測試，App 的行為是對的。
- 驗證：VERIFIED，`ios-build.yml` 手動 `only_testing` run `47364380158`（這張 PR 的分支，作者的 Mac 執行器）：`testBlueTrainAndHaiFengHaveAReachableSightseeingNoteAndChoice` 第一次就過（163.8 秒）。
- 160 的 commit 本身也帶著這個紅（#3053 在 160 裡）；161 的 Mac 本機 full lane 應該也會紅在這支（§3.5）。

### 3.4 `full-lane-watch.yml` 看不到每晚的 full lane

- 決策 329 的 `full-lane-watch.yml` 靠 `workflow_run`（iOS App Build 完成）觸發。**GitHub 不會為 github-actions[bot] 起的 run 觸發 `workflow_run`**，而 `ios-full-lane.yml` 用 workflow 自己的 `github.token` 起 `ios-build.yml`，所以每晚的 full lane（和用 `ios-full-lane.yml` 手動起的）都不會被看到；只有作者帳號直接起的 `ios-build.yml` 會。
- 證據：11-25 之後 `full-lane-watch.yml` 只跑過兩次（11-28 06:07、12-02 00:02 UTC），都接在作者帳號手動起的 `ios-build` 結束後（`46112789174`、`46754807044`）；actor 是 github-actions[bot] 的 full lane，11-26 到 12-03 綠或紅的有 16 次，一次都沒有。其中 8 次是紅的（11-26、11-27、12-01 各兩次，11-28、12-03 各一次），#2878 都沒有自動留言。
- 修法（這張 PR）：`full-lane-watch.yml` 加 `schedule`（每天 21:47 UTC，台灣 05:47，每晚 full lane 02:17 起跑約兩小時）與 `workflow_dispatch`；這兩種觸發跑 `full_lane_watch.py --bot-hours 24`：找最近 24 小時內結束、github-actions[bot] 起的最新一次 full lane，照 `--run` 原本的規則比上一次、有新消息才留言。`workflow_run` 那條不變。每個 bot 的 run 只會落在一天的視窗裡，不會重複留言；cron 晚跑幾分鐘的邊界可能漏一次或多看一次，可以接受。
- 驗證：`python3 -I tools/ci-watch/full_lane_watch.py --selftest`（加三個例子：只挑 bot 的、24 小時內、綠或紅的最新一次，人起的、取消的、`UI tests by hand` 不算）；對真的 API `--bot-hours 48 --dry-run` 找到 `47185714975`，留言稿是「main 的 full lane 紅了」、紅的測試兩支、上一次是 `46910307823`（綠），和 §3.3 一致。
- 合併後第一次排程是隔天 05:47（台灣）；要馬上看可以手動跑這個 workflow。

### 3.5 161 的 full lane

161 是 Chien 12-04 說「先發」、沒等 full lane 就從 `1b26e0336` 發的（#2878 的【解凍】）。Mac 本機正在跑 full lane（三台 Simulator），結果由「推進 162 規劃」串回報；**這裡沿用那次，不在雲端重跑**。預期會紅在 §3.3 那支（測試的修正在這張 PR，`main` 之後的 full lane 才有）。結果出來補在這一節的後記。

**後記（12-05 05:17 台灣）**：Mac 那次結果**不可靠**，04:15 已停掉並放鎖。拿到鎖時 `main` 已是 `2cdcf344b`（161＋#3124），不是 `1b26e0336`；機器滿載（load 37，五個 Fable 加三台 Simulator）。lessons 有 4 支逾時 10 分；second 紅 HUDAlignment、LineDraftSummary、RealWorldMap 等 5 支；build job 跑到第 69 支時紅 LoadChart、MapInteraction 平台放置、TrainRosterArrange 兩支，大多是「Timed out evaluating UI query」。§3.3 的 Feature284 沒有單獨紅出來（lessons 逾時重啟時跳過了）。對照 CI 12-03 `main` 的 full lane 只紅 Feature284 與 lessons 雙線一支，這些多半是負載造成。下一步（Mac 串）：負載低時只單跑這約 13 支；目前沒有證據要撤外測。之後每晚的 full lane 由 `full-lane-watch.yml` 的 05:47 排程回報（§3.4）。

## 4. CIOPT-26

這段期間的每晚完整 `ci.yml` 只有 `47180495751`，DEBUG-160 §4.1 已經量過（分片 726～1,323 秒，沒有超過約 1,500 秒，不搬類別）。今晚（12-05 01:37 台灣排程，實際約 03:00 起跑）的每晚完整跑出來後，秒數補在這一節的後記；健檢與這份都不動 `swift-shards.sh`（會讓 PR 跑全部 19 個 job）。

### 4.1 後記（12-05 台灣清晨，CIOPT-26）

- 今晚的每晚排程到 05:12（台灣）還沒開始跑（GitHub 排程常晚一兩個小時），改用 12-04 16:04 UTC 手動起的完整 `ci.yml` `47371837462`（`main` `0e176ed9f`，161 之後的 `main`，不是發版的 commit）。
- 13 個 campaign 加 2 個 rest 的工作時間：campaigns 583（-5）～1,117 秒（-3），**rest-2 1,439 秒（24.0 分，最長；測試本身 1,294 秒）**、rest-1 1,080 秒（測試 872 秒）。rest 照權重分得很平（1,894 對 1,893），但 `NippoLineTests`（#3123 日豐本線整日）216 秒、沒有權重（算 1），全落在 rest-2。
- 另一個警告：`RealRailwayTracingTests` 在 campaigns-9 跑 125 秒，權重 19（DEBUG-160 就看到 108 秒）。
- 這次改（這張 PR 的 `swift-shards.sh`）：`NippoLineTests` 搬到最輕的 campaigns-5（約 13.3 分），權重 216；`KagoshimaTramTests` 48、`SanyoShinkansenOldMapTests` 53 補權重，`Map3DKyushuLandmarksTests` 40 → 63、`RealRailwayTracingTests` 19 → 125。照這些權重重分那次的 rest，約 856 與 1,095 秒。`swift-shards-selftest.sh` 本機過（VERIFIED，雲端 Linux）；分片劃分的檢查在 PR 的 CI。
- 同一次的 `Self-test the shard script` 紅在「`testNippoLine` 不在每晚 timetable-checkup 的任何一組」，`main` 已由 `804718df` 修好（`e39eb4f61` 的 push run 綠）。

## 5. 留給下一個

- 161 的 full lane（§3.5）：Mac 本機的結果；§3.3 那支以外有紅的，照 HANDOFF §1.2 查。
- HEALTH-161 的四項（宜蘭線簡化、福岡七隈線、熊本出庫、放置稽核）工作單 8、10 在修，合了以後的每晚 `ci.yml` 看它們有沒有綠。
- REVIEW-L45 的 P3 兩項（`shortestHomeLeg` 註解、`trackWanted` 的掃描），評分在 assets-2 `docs/priorities/REVIEW-L45.md`。
- 下一份 DEBUG 從 `1b26e0336` 之後看。寫「full lane 綠」之前看的是 `ios-build.yml` 那個 run 的 conclusion，不是 `ios-full-lane.yml`。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。
- 161 的 full lane（Mac 本機，§3.5）。
- `full-lane-watch.yml` 的排程觸發要合併後的第一個早上才真的跑一次（這裡只驗了 selftest 與對真 API 的 dry run）。
