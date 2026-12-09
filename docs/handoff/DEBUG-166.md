# DEBUG-166（2026-12-09）

## 摘要

- 派工：派工簡報 #17 `POST-RELEASE-166-AUDIT`，0.6.0 (166)（`main @ 8fe636cde`）發版後例行第 2、3 件（DEBUG-166、CIOPT-30；雲端 Linux session，Swift 6.4.3）。PR 審查見 [REVIEW-L49](../research/REVIEW_L49_2026-12-09.md)。
- 範圍：165 → 166（`631521f17..8fe636cde`，first-parent 39 次合併 #3258～#3297）。
- **規則程式不動，僅 CIOPT-30 補 `.github/scripts/swift-shards.sh` 的權重**，並去敏 `docs/decisions/1249.md` 一行：`GameCore`、`GamePresentation`、`RailwayGameApp`、存檔版本（128）、golden schema（77）、地圖包全不動。
- **結論：CONCERNS（不擋 166）。**
  - Linux Swift 6.4.3 本機 `swift build --build-tests -Xswiftc -warnings-as-errors`：**0 個警告**（VERIFIED，§2）；Xcode 建置 **0 個編譯器警告**。
  - 期間 `main` 的 push `ci.yml` **有 2 次 `failure`**（不是 0）：#3276 只改 App 的 Swift，Linux 工作全部跳過，帶進兩個原始碼規則違規，#3277、#3278 的全 tier 推送才抓到，#3281 修回（REVIEW-L49 P2-1）。
  - Full lane `48265780691`（`3d0d1eb26`）**7 個實跑工作全綠**（另 1 個「Remember that this change passed」照例 `skipped`）；12-09 每晚 full lane（`cc4c1bc9d`）的 `SettingsUITests` 紅由 #3291 修好後，才有這次的綠。
  - 12-09 每晚 `ci.yml` `48216575361` **全綠**：15 分片、6 組時刻體檢、4 組放置稽核、doc-numbers。

## 1. 程式碼靜態審查

見 REVIEW-L49：6 張 GameCore PR 逐行讀過無 P1；全量新增行 0 筆 `try!`、`as!`、`fatalError`、`unsafeBitCast`、`DispatchQueue.main.sync`、`nonisolated(unsafe)`；新發現 P2 兩項（CI 漏網、Android 停駛狀態不在世界裡）、P3 四項。

## 2. 編譯警告

- **Linux Swift 6.4.3（本機，這個雲端 session）**：`8fe636cde` 加上本 PR 的分片腳本與文件（不影響編譯），`swift build --build-tests -Xswiftc -warnings-as-errors` 從零建置成功，**0 個 Swift／Clang 警告**。VERIFIED (Linux)。
- **Linux CI**：#3297 push run `48285208455` 的 `Swift 6.4 (Linux) build`（job `148251608371`，`success`）：0 筆 `warning:`／`error:`。
- **Xcode（iOS Simulator）**：full lane `48265780691` 的 `Xcode build (iOS Simulator)`（job `148171118276`，`success`）：**0 個 Swift／Clang／Metal 編譯器警告**。log 內 155 筆 `warning:` 全是執行期或環境訊息：3 筆 `appintentsmetadataprocessor`、75 筆既有的 `Environment<Bool>`，以及 **75 筆新的 `Environment<AlongThemeValues>'s value outside of being installed on a View`**（與 Bool 成對，`AlongTheme` 換裝起出現，REVIEW-L49 P3-2）。

## 3. `main` 推送、每晚排程、`Release Archive` 與 full lane

### 3.1 期間的 `main` push `ci.yml`（`631521f17` 之後到 `8fe636cde`）

39 次合併的 push run：**30 次 `success`、7 次 `cancelled`、2 次 `failure`**。

- `cancelled`（被更新合併取代，決策 187 正常）：`48078666777` #3260、`48079693614` #3261、`48081430258` #3262、`48109206255` #3266、`48204937645` #3275、`48215686887` #3279、`48265707531` #3294。
- **`failure`**：
  - `48203371624`（`5976c0f25`，#3277，GameCore 全 tier）：`rest-2` 的 `AsyncRenderClosureSourceTests.testNoMainActorClosureIsBuiltInALazyContainer`（`AlongComponents.swift:786 ForEach(swatches, id: \.0)`）與 `campaigns-11` 的 `MoneyTextSourceTests.testThePlayersTextWritesNoCurrencyOfItsOwn`（`AlongComponents.swift:660` `"+$482K"`、`:678` `"$128.4M"`）。
  - `48205165812`（`0ff60853e`，#3278）：同兩個測試。
  - 根因：#3276（`da3c28d79`）只加 `RailwayGameApp/Views/AlongTheme.swift` 與 `AlongComponents.swift`，它的 PR run `48194333582` 與 push run `48199329023` 都判定「套件不用測」而跳過全部 Linux 工作（`relevant_paths` 不認 `RailwayGameApp/{App,Views}`），但這兩個測試讀的正是 `RailwayGameApp/Views`。#3281（`e3813bb26`，push run `48210879780` `success`）修回。`main` 紅了約 54 分鐘（01:16Z–02:10Z）。
- 最新 `8fe636cde`（#3297）push run `48285208455`：`success`（GamePresentation tier，12 個 `selected-*` 全綠）。

### 3.2 `Release Archive (unsigned)`

- `48224547299`（2026-12-09T03:55Z 排程，`cc4c1bc9d`）：**`success`**。

### 3.3 每晚排程 `ci.yml`

- **`48216575361`（2026-12-09T02:52Z，`48c171077`，`success`）**：
  - 15 個 Linux 分片全綠（578–1,209 s 測試、11.8–23.1 分；§5）。
  - **6 組時刻體檢全綠**（`kyushu` 32m、`branch-lines-and-rovaniemi` 26m 等），確認 L48 P2-2 的預算同步（#3265）有效。
  - **4 組放置稽核全綠**（`japan` 21m、`taiwan-1` 12m、`taiwan-2` 16m、`hong-kong-and-finland` 3m）。
  - `doc_numbers.py`、分片腳本自我測試綠。

### 3.4 full lane

- **12-09 每晚 full lane**：`ios-full-lane.yml` `48222951761` → `ios-build.yml` **`48222971417`（`cc4c1bc9d`，`failure`）**：
  - `Xcode UI tests, second`（job `148027781959`）：`SettingsUITests.testTheGameMenusReportCanAttachTheSaveAndCommands`（`SettingsUITests.swift:154` 「The attach switch never came into view」）兩次都紅，其餘通過。
  - `iPad tutorial tests`（job `148063886727`）：`cancelled`（52 分鐘後被取消，沒有測試失敗訊息）。
  - #3291（`3d0d1eb26`，只改 `SettingsUITests`、`ToolbarSmokeTests`、`TrainShowcaseUITests` 的捲動）修好。
- **派工指定的 full lane `48265780691`（`3d0d1eb26`，`ios-full-lane.yml` `48265756270` 觸發，`success`）**：

| 工作 | job | 結果 | 時間 |
|---|---|---|---|
| Changes | `148170729183` | success | 0.5m |
| Pick the Mac or a hosted runner | `148171012191` | success | 0.2m |
| Xcode build (iOS Simulator) | `148171118276` | success | 103.7m |
| Xcode UI tests, lessons | `148171012042` | success | 78.9m |
| Xcode UI tests, second | `148171012146` | success | 93.3m |
| iPad tutorial tests | `148226415621` | success | 22.9m |
| Keep only the newest compilation cache | `148232795008` | success | 0.1m |
| Remember that this change passed | `148240187648` | skipped（照例） | — |

- `3d0d1eb26` 到 `8fe636cde` 之間的 #3294、#3295、#3296、#3297 改了 `GamePresentation`（#3294 新檔還沒有呼叫處）、`RailwayGameApp/Views`（#3296 喚醒滿幀）與發版說明。**`8fe636cde` 本身的 full lane**：`ios-full-lane.yml` `48293790713` 已觸發 `ios-build.yml` `48293825108`，截稿時執行中（**未見最終結果，不標綠**）。

## 4. Build 166 實機待驗（沿用，不是本輪新發現）

- 決策 1239（#3263）：iPad 2D 交給系統繪圖的路徑以畫面為界，防 RenderBox 中止；1244（#3272）：3D 跟車每塊遠景層級與最重一格拆帳，draw call、場景塊數、陰影未做；1256（#3282）：偵錯卡位置與 Hang Risk；1258（#3285）、1263（#3289）、1267（#3296）：路線頁、鏡頭讓位與緩動喚醒。都要 Build 166 在 iPad M4 上看過才結案。UNVERIFIED（需要實機）。

## 5. CIOPT-30（Linux 15 分片，CIOPT-29 之後四次全跑）

| 執行 | Run ID | Commit | 壁鐘（最短～最長） | 測試秒數（最短～最長） | `campaigns-4` | `has no CLASS_WEIGHTS` |
|---|---|---|---|---|---|---|
| 12-09 每晚 | `48216575361` | `48c171077` | 11.8m（`-5`）～ 23.1m（`-7`） | 578 ～ 1,209 s | 824 s／16.4m | 0 |
| #3293 push | `48261437366` | `a3bf95053` | 11.8m（`-5`）～ 20.9m（`-10`） | 598 ～ 1,129 s | 849 s／15.8m | **1**（`KansaiRailwaysTests` 74 s） |
| #3283 push | `48225528121` | `36694ccb1` | 12.0m（`-6`）～ 19.3m（`-5`） | 620 ～ 1,046 s | 788 s／15.3m | 0 |
| #3268 push | `48117933020` | `a86a2170a` | 12.6m（`-6`）～ 21.9m（`-1`） | 631 ～ 1,184 s | 870 s／17.4m | 0 |

- **CIOPT-29 驗證**：`campaigns-4` 四次 788–870 s（15.3–17.4 分），由 12-08 夜跑的 1,785 s／31.8 分逾時回到中段。
- **沒有明顯偏重的分片**：四次的最慢分片各不相同（`campaigns-7`、`-10`、`-5`、`-1`），沒有一片兩次墊底，最慢 23.1 分離 30 分上限還有近 7 分。偏差來自 runner 快慢（同一片在四次間差到 1.7 倍，例如 `campaigns-5` 598–1,046 s），搬類別只會換一片當最慢，所以**本輪不搬類別**。
- **權重**：60 個 shard log 解析出 1,460 個類別的秒數，與 `CLASS_WEIGHTS` 比對：
  - 沒有權重且 ≥ 13 s：`KansaiRailwaysTests`（74 s，#3292 新增，`rest-2`，CI 唯一的警告）、`RealLineBoughtAgainKansaiTests`（31 s，新）、`Map3DPaintLUTTests`（13 s）。
  - 慢於權重兩倍且 ≥ 20 s：`RovaniemiBuildingsTests`（中位數 15 s、最慢 22 s，權重 6）。
- **本 PR 調整（`.github/scripts/swift-shards.sh`）**：補 `KansaiRailwaysTests:74`、`RealLineBoughtAgainKansaiTests:31`、`Map3DPaintLUTTests:13`，`RovaniemiBuildingsTests` 6 → 22；`classes_of` 不動。這四個都在 `rest`，只影響 `rest-1`／`rest-2` 與 PR 的 `selected-*` 分配。
- 本機驗證：`bash -n` 通過；`.github/scripts/swift-shards-selftest.sh` **通過**（VERIFIED，Linux）。15 分片實跑交給本 PR 的 CI（GameCore 以外的 CI 腳本改動是全 tier）。

## 6. 留給下一個

- 確認 `8fe636cde` 的 full lane `48293825108` 最終結果。
- REVIEW-L49 P2-1（只改 App 的 PR 跳過讀 App 原始碼的 Linux 測試）：評分後派小單。
- REVIEW-L49 P2-2（Android 停駛狀態不進存檔）：Android 發行前做。
- Build 166 實機：§4。
- 下一份 DEBUG 從 `8fe636cde` 之後看。
