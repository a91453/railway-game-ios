# DEBUG-160（2026-12-03）

## 摘要

- 派工：0.6.0 (160) 發版後例行第 2、3 件（DEBUG、CIOPT；串「跑 160 發版後健檢」，雲端 Claude）。健檢見 [HEALTH-160](../research/HEALTH_160_2026-12-03.md)，PR 審查見 [REVIEW-L44](../research/REVIEW_L44_2026-12-03.md)。
- 範圍：159 → 160（`9732f36e8..57dae0c17`，first-parent 28 個合併 #3042～#3069）。`Sources/` 與 `RailwayGameApp/` 共 126 檔 +27,379／−3,443 行，其中 `Sources/GameCore/` 2 檔 +50／−4 行。
- **只量、不改規則**：`GameCore`、存檔版本（維持 118）、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/`、CI 腳本都不動。這張 PR 只有文件。
- **結論：CONCERNS（輕）。** 沒有新 crash 路徑、Linux 與 Xcode 都 0 個編譯警告；期間 `main` 的紅燈都已修；健檢有兩格日本地圖的小退步（HEALTH-160 §0，二分到 #3052 以前）。**160 的 commit 在發版前沒有跑 full lane**（§3.3），今晚的每晚 full lane 會補上。

## 1. 程式碼靜態審查（`9732f36e8..57dae0c17`）

1. **`Sources/GameCore/`（#3051、#3063，REVIEW-L44 逐行讀過）**：新增程式沒有 `try!`、`as!`、`fatalError`、強制解包。#3063 的 `kept!` 在同一個閉包裡先設值再讀，不會當。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`**：新增行沒有 `try!`、`as!`、`fatalError`、`preconditionFailure`、新的 `)!`／`]!`／`.first!`。159 當機的 `lazy.compactMap { … }.first`（#3060 修）全庫只剩它自己的註解，沒有別處再用。#3054 新的下載要求（`MapPackDownloads.ask`）兩處同時問時，`keepFetching` 保證一城一個工作（REVIEW-L44）。

## 2. 編譯警告

- **雲端 Linux Swift 6.4.3 release 建置**（`57dae0c17`，`swift build -c release -Xswiftc -enable-testing --build-tests`）：2,169 秒，**0 個警告**。
- **Xcode build**：160 的 commit 沒有自己的 iOS run（本機發版、`main` 的 push 不跑 `ios-build.yml`）。讀和它只差發版文字的 #3068 最後一個 head（`a8acbf78f` 併進 `57dae0c17`，中間只多 #3069 的發版文字）的 `ios-build.yml` run `47090007047`，build job `144203696960`（作者的 Mac 執行器）：**0 個 Swift／Clang 編譯器警告**。log 裡的 `warning:` 只有 `appintentsmetadataprocessor` 的「no AppIntents.framework」3 次，與 UI 測試執行期的「Accessing Environment<Bool>'s value outside of being installed on a View」4 次（145 就有，DEBUG-146）。

## 3. `main` 推送與 full lane

### 3.1 期間的紅燈（push `ci.yml`，`9732f36e8` 之後到 `57dae0c17`）

| commit | 紅的 job | 原因 | 狀態 |
| --- | --- | --- | --- |
| `e6eaa828f`（#3045）、`78226261`（#3052） | `selected-2` | 30 分逾時，log 停在 `RovaniemiRailwaysTests`，真正在跑的是 `SharedStationLayoutKyushuTests` | #3058 修（DEBUG-159 §3.2） |
| `ed08a5365`（#3050）、`584fc8c52`（#3053）、`b7fe77a81`（#3056） | `selected-1` | `AsyncRenderClosureSourceTests`：`TrainShowcaseScreen.swift:141` 兩個 `ForEach` 閉包沒有 `@Sendable`（CRASH101 那類） | #3052 的 `3b481094` 修 |
| `40f20857d`（#3064） | `selected-10` | `Map3DLightRail496Tests`：安坑第 3 輪遠景半列 2,668 面，超過近景的一半（2,642） | #3067（`29db54a99`）退回第 2 輪修 |

`29db54a99` 之後到 `57dae0c17` 的四次 push run 都綠。被取消的 push run 是 `main` 的並行群組換掉的（決策 187），中間沒有沒測到的 commit：每次都和最後一次成功的 push run 比。

### 3.2 每晚體檢與完整檢查

- 這段期間**沒有新的每晚完整 `ci.yml`**：最後一次是 `46904402789`（`c3819ea`，159 前一天），DEBUG-159 §3.3 已記。下一次是今晚 01:37（台灣）。
- 宜蘭線全日體檢：#3063（決策 1112）在 Mac 本機量到擬實沒發 173 → 9，預算同 PR 放寬到 9；CI 上的每晚數字要等今晚（REVIEW-L44 P3-1）。

### 3.3 160 的 full lane

**160 的 commit `57dae0c17` 在發版前沒有跑 full lane**：160 是 Mac 本機發的，最後一次 full lane 是 159 的 `31d066313`（`46910279427`，全綠），之後 28 個合併都只跑了 pull request 的 gate 清單。這次沒有手動補跑（`main` 已經多了 #3070，手動只能跑 `main` 的最新 commit）。今晚 02:17（台灣）的每晚 full lane 會跑 `main` 當時最新的 commit，它包含 160 的全部內容；結果補在這一節的後記。

### 3.4 後記：每晚 full lane 與完整 `ci.yml`（2026-12-04 台灣）

- **full lane 綠**：`ios-full-lane.yml` 每晚 run `47185686249`（`d2b0be53c`，含 160 的全部內容加 #3070～#3078）。160 發版前沒跑的 full lane 由這次補上，沒有紅。
- **每晚完整 `ci.yml`** run `47180495751`（`d2b0be53c`）：build、15 個分片、gate 全綠；五個時刻體檢四個綠，`branch-lines-and-rovaniemi` 紅，兩件：
  1. **福岡地鐵簡化，新的紅**：`fksubway:K+fksubway:H simple` 誤點 23 > 8 + 2、尖峰間隔 +8 > +6；`fksubway:N+fksubway:K+fksubway:H simple` 誤點 25 > 3 + 2、+8 > +6（`CheckupBudgets/Fukuoka.swift`）。上一次每晚（`46904402789`，159 前）是 8、3、+6。本機在 `b7fe77a81` 量到 8／+6（綠）、`782262615` 量到 23／+8（紅）：**是 #3052**（HEALTH-160 後記）。擬實四格與 `fksubway:N` 單獨不變。
  2. **宜蘭線簡化，舊的紅**：沒發 42 > 39、出庫誤點 18 > 14、尖峰間隔 +45 > +29，和上一次每晚一字不差（#3063 之前就紅）。宜蘭線擬實這次是沒發 9、誤點 24、出庫誤點 7、+7 分，在 #3063 放寬的預算內（綠），173 → 9 在 CI 上也成立。
- 日本放置稽核（`Placement audit (whole)`）寫這段時還在跑（19:19 UTC 開始），結果不等。

## 4. CIOPT-25

- 這段期間沒有每晚或手動的完整 `ci.yml`，只能看 push run。動到 GameCore 的 `fa9dda5bb`（#3063）push run `47049884257` 跑了全部 15 個分片（push 的 campaign 有縮減，數字比每晚小）：
  - 分片 job 時間 579～1,364 秒，最慢 `campaigns-6`、`rest-2` 1,364 秒（約 23 分，離 30 分還有 6 分多）；測試類別秒數合計最重 `rest-2` 1,146、`campaigns-2` 1,099、`rest-1` 1,096、`campaigns-6` 1,046，最輕 `campaigns-10` 421。
  - 最大的類別：`Map3DFarViewTests` 540（`campaigns-8`）、`ShinkansenThroughRunsTests` 522（`campaigns-6`）、`SharedStationLayoutSanyoTests` 316（`campaigns-2`）、`SanyoShinkansenTests` 306（`campaigns-5`）、`SharedStationLayoutKyushuTests` 276（`campaigns-11`，#3058 之前每晚 967）。
  - 唯一的權重警告：`RealRailwayTracingTests took 120 s in campaigns-9; CLASS_WEIGHTS says 19`。
- **這次不改 `swift-shards.sh`**：push run 的 campaign 有縮減，不是 CIOPT 該用的時間；沒有分片接近 30 分；CIOPT-24 說的「九州、山陽那幾支的權重等一次完整跑的時間」也還沒有資料。改 CI 腳本會讓這張 PR 跑全部 19 個 job，換來的只是一支權重。
- 留給下一輪：今晚的每晚完整 `ci.yml` 出來後，看 `campaigns-11`（`SharedStationLayoutKyushuTests` 加速後）與 `campaigns-6`（`ShinkansenThroughRunsTests`），照 CIOPT-24 更新 `SharedStationLayoutKyushuTests`、`RealLineBoughtAgainKyushuTests`、`SanyoShinkansenTests`、`SharedStationLayoutShinkansenTests`、`ShinkansenThroughRunsTests`、`RealRailwayTracingTests` 的權重；有分片超過約 1,500 秒再搬類別（最輕的是 `campaigns-10`）。

### 4.1 後記：每晚完整跑的時間（`47180495751`）

- 分片 job 時間 726～1,323 秒，最慢 `campaigns-6` 1,323（約 22 分）、`rest-2` 1,257、`campaigns-2` 1,250、`rest-1` 1,199；最快 `campaigns-11` 726。沒有分片超過約 1,500 秒，**不搬類別**。
- CIOPT-24 要等的幾支（實測秒數／`CLASS_WEIGHTS`）：`ShinkansenThroughRunsTests` 668／734、`SanyoShinkansenTests` 449／610、`SharedStationLayoutSanyoTests` 358／538、`SharedStationLayoutKyushuTests` 275／360、`SharedStationLayoutShinkansenTests` 113／354、`RealLineBoughtAgainKyushuTests` 101／504、`RealRailwayTracingTests` 108／19、`Map3DFarViewTests` 575／932。
- 唯一的權重警告仍是 `RealRailwayTracingTests`（108 秒，權重 19）。其他都是權重比實測大（保守），不會讓分片超時。**這次不另開 CI 腳本 PR 只改權重**（會跑全部 19 個 job）；下一張本來就要改 `swift-shards.sh` 的 PR 順手照上面的秒數更新。

## 5. 留給下一個

- **HEALTH-160 的兩格小退步**（福岡地鐵擬實誤點 30 → 40、熊本市電簡＋控的 4 列死結多一天）：二分到 `782262615`（#3052，日本地圖加山口縣）以前，評分在 assets-2 `docs/priorities/HEALTH-160.md`。
- ~~160 的 full lane：今晚每晚 full lane 的結果（§3.3）。~~ 綠（§3.4）。
- 福岡地鐵簡化的每晚時刻體檢紅（§3.4 第 1 件，#3052）：和 HEALTH-160 第 1 項一起修，修好時預算不放寬。
- CIOPT：權重的秒數已在 §4.1，下一張改 `swift-shards.sh` 的 PR 順手改。
- 日本放置稽核 `D6 japan 10 > 9`（L42）：每晚完整跑這格仍被取消，沒有新數字。
- 下一份 DEBUG 從 `57dae0c17` 之後看。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。（160 的 UI 全部測試已由每晚 full lane 補上，§3.4。）
- #3054 日本地圖要用時才下載的實機三項（`docs/handoff/JAPAN-ONDEMAND.md`）。
- 執行期 Environment 警告的來源：要在 Mac 的 Xcode 下 SwiftUI 中斷點。
