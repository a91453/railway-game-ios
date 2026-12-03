# DEBUG-159（2026-12-03）

## 摘要

- 派工：158、159 發版後漏做的例行第 2 件，一次補做（串「補做 158、159 發版健檢」，雲端 Claude）。健檢見 [HEALTH-159](../research/HEALTH_159_2026-12-03.md)，PR 審查見 [REVIEW-L43](../research/REVIEW_L43_2026-12-03.md)。
- 範圍：157 → 159（`6151c3b95..9732f36e8`，first-parent 42 個合併 #2943、#3001～#3041；158 的 App 是 `d13115fca`（#3022））。`Sources/` 與 `RailwayGameApp/` 共 192 檔 +35,102／−1,664 行，其中 `Sources/GameCore/` 32 檔 +972／−181 行。
- **只量、不改規則**：`GameCore`、存檔版本（維持 118）、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/` 都不動。這張 PR 只有文件。
- **結論：CONCERNS。** 沒有新 crash 路徑、沒有編譯警告；期間 `main` 的紅燈都已修；158、159 發版前的 full lane 都綠；健檢有三格新退步（HEALTH-159 §0）。

## 1. 程式碼靜態審查（`6151c3b95..9732f36e8`）

1. **`Sources/GameCore/`（七張 PR，REVIEW-L43 逐行讀過）**：新增程式沒有 `try!`、`as!`、`fatalError`；唯一的強制解包是 #3012 的 `abandoned[origin]!`，鍵取自同一個字典，不會當。#3028（存檔 117）、#3031（存檔 118）都用 `decodeIfPresent`，舊存檔讀得回（`SavedGameTests` 38 支全過，HEALTH-159 §1）。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`**：新增程式沒有 `try!`、`as!`、`fatalError`；新增的強制解包只有一處 `[…五個常數點…].map { … }.min()!`（陣列固定非空）。沒找到會在玩家資料上當掉的路徑。

## 2. 編譯警告

- **159 發版前的 full lane Xcode build**（`ios-build.yml` run `46910307823`，`31d066313`，job `143564169788`；這個 commit 和 159 只差發版說明文字）：**0 個 Swift／Clang 編譯器警告**。log 裡的 `warning:` 只有 `appintentsmetadataprocessor` 的「no AppIntents.framework」4 次與暖機啟動提示，都不是程式碼。
- 同一個 job 的執行期警告「Accessing Environment<Bool>'s value outside of being installed on a View」76 次：145 就有（DEBUG-146），不是這兩版帶來的。
- **雲端 Linux Swift 6.4.3 release 建置**（`9732f36e8`，`swift build -c release -Xswiftc -enable-testing --build-tests`，2,660 秒）：**0 個警告**。

## 3. `main` 推送與 full lane

### 3.1 期間的紅燈（push `ci.yml`，`6151c3b95` 之後到 `9732f36e8`）

| commit | 紅的 job | 原因 | 狀態 |
| --- | --- | --- | --- |
| `e12d9bcc4`（#3002） | `campaigns-1`、`rest-2` | 30 分逾時，0 失敗 | `rest-2` 由 #3001 修 |
| `13b24d657`（#3007）、`25c976ffa`（#3011）、`d33013fa4`（#3014）、`18e158fd6`（#3019） | `selected-2`、`selected-4`、`selected-9`、`selected-1` 各一次 | 30 分逾時，0 失敗，每次不同分片 | runner 慢，下一輪同分片綠，不改 |
| `d115e5794`（#3016） | `campaigns-4`、`campaigns-8`、`rest-2` | `Map3DModelPackLockTests`、`Map3DModelPackSizeTests` 失敗（民航機鎖檔寫的是 Mac 的值），另一個分片 30 分逾時 | 由 #3021 修 |
| `db4ed4578`（#3020） | `campaigns-11` | 30 分逾時，0 失敗 | 由 #3026（CIOPT-23）重排 |

### 3.2 159 之後（寫這份時的 `main`）

- `ed08a5365`（#3050）起 `selected-1` 紅：`AsyncRenderClosureSourceTests.testNoMainActorClosureIsMeasuredOffTheMainThread`，`TrainShowcaseScreen.swift:141` 的兩個 `ForEach` 閉包沒有 `@Sendable`（CRASH101 那類）。**#3052（`78226261`）的 `3b481094` 已修。**
- `e6eaa828f`（#3045）、`78226261`（#3052）的 `selected-2` 30 分逾時：log 停在 `RovaniemiRailwaysTests.testRovaniemiIsOpen`，但 #3058（`b863eb9c`，串「修好羅瓦涅米測試偶發卡死」）查出真正在跑的是 `SharedStationLayoutKyushuTests`（輸出整塊才寫出），已加速並讓超過 15 分的測試報名字停下。

### 3.3 每晚體檢與完整檢查

- 每晚 `ci.yml`（run `46904402789`，`c3819ea`，159 前一天）：Swift 分片全綠；**宜蘭線全日體檢紅**（擬實沒發 173 > 0；簡化沒發 42 > 39、出庫誤點 18 > 14、尖峰空檔 +45 > +29 分），158 前的手動完整檢查 `46788362818`（`72e65a6`）就有，規劃已排 160（REVIEW-L43 P2-1）。
- 日本放置稽核（`Map3DPlacementAuditTests`）在兩次完整跑都被取消，**沒有新數字**；L42 的 `D6 japan 10 > 9` 仍未歸因。

### 3.4 158、159 的 full lane（沿用發版前的結果，不重跑）

| 版 | commit | iOS Full Lane | iOS App Build | 結果 |
| --- | --- | --- | --- | --- |
| 158 | `d13115fca` | `46814956002` | `46814978045` | 全綠（上傳後約 8 分開跑） |
| 159 | `31d066313`（和 `9732f36e8` 只差發版說明） | `46910279427` | `46910307823` | 全綠（12-02 23:05 台灣） |

157 紅的三支 UI 測試（DEBUG-157 §3.3）在 159 前的 full lane 都過了，包括 `RealWorldMapUITests` 最大字級。

## 4. 留給下一個

- **HEALTH-159 的三格新退步**（熊本市電簡＋控新死結、台灣高鐵擬實誤點 110 → 113、機捷改建後擬實最多 5 列死結）：已二分：熊本與機捷這兩格是 `#2943`（決策 1071，同一張也讓機捷簡＋控大幅改善），高鐵誤點 110 → 112 在 `#2943` 之前（最可能 `#3039`，也可能 `#3030`，沒再二分）、112 → 113 是 `#2943`。評分在 assets-2 `docs/priorities/HEALTH-159.md`。改出庫、終點站規則前先讀 `depot-work` skill。
- CIOPT-24：每晚 `46904402789` 的 `campaigns-11` 測試步驟 1,721 秒（30 分只剩約 5 分），`SharedStationLayoutKyushuTests` 一支 1,225 秒。本來要搬分片，但 #3058（`b863eb9c`）已把這支從 723 秒加速到 272 秒（雲端 4 核）、權重 891 → 360，這裡不再改 `swift-shards.sh`；下一次全跑後看 `campaigns-11` 的實際秒數。
- 日本放置稽核 `D6 japan 10 > 9`：仍要從 `1361ed0b8` 起逐個合併跑 `Map3DPlacementAuditTests`；每晚完整跑這格被取消，要先讓它跑完。
- 宜蘭線全日體檢：160 修。
- 下一份 DEBUG 從 `9732f36e8` 之後看。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。
- 執行期 Environment 警告的來源：要在 Mac 的 Xcode 下 SwiftUI 中斷點。
- 含 #3052 之後的每晚完整 `ci.yml` 還沒跑完。
