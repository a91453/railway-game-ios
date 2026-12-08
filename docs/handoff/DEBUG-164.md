# DEBUG-164（2026-12-08）

## 摘要

- 派工：0.6.0 (164.1)（`main @ 6de183987`）發版後例行第 2、3 件（DEBUG、CIOPT-28；Mac 本機代理，工作樹 `/tmp/wt-post164-ios`，遵守本機 Swift build 互斥鎖，全程未在本機執行 `swift build`／`swift test`／`xcodebuild`）。PR 審查見 [REVIEW-L47](../research/REVIEW_L47_2026-12-08.md)，金鑰檢查見私有素材庫 `docs/planning/SECRETS-AUDIT-164.md`，健康報告（HEALTH-164）另交 Colab High-RAM 跑。
- 範圍：163 → 164.1（`7b208aff2..6de183987`，first-parent 32 個合併 #3213～#3244，共 73 個 commit，涵蓋 164 與 164.1 熱修）。
- **規則程式不動，僅於 CIOPT-28 平衡 `.github/scripts/swift-shards.sh`**：`GameCore`、`GamePresentation`、`RailwayGameApp`、存檔版本（128）、golden schema（77）全不動。
- **結論：CONCERNS（不擋發版）。** 沒有新 crash 路徑，Linux Swift 6.4 與 Xcode 皆 **0 個編譯器警告**；期間 32 次 `main` push `ci.yml` **0 次失敗**（28 綠、4 取代）；`#3221` 台灣放置稽核分片在 12-07 夜跑實測 62 分／90 分過關時間門檻，已根治 180 分逾時。兩個待追項：(1) 12-07 夜跑 `47717298284` 顯示四國 `whole` 放置稽核基準過期（決策 1182／1196＋四國道路高程 1218／1221／1223／1224 待夜跑同步，REVIEW-L47 P2-1）；(2) 12-07 每晚 full lane `47720621807` 紅在 iOS 27.2 模擬器啟動逾時 flake（`HUDAlignmentUITests/testALessonsCardKeepsTheLines`，無當機報告），164.1 的新 full lane（`ios-build.yml` `47960445205`）目前執行中。CIOPT-28 跨四次全跑確認 `campaigns-8` 持續最重（中位數 1,003 秒、慢 runner 達 24.7 分），已移出 3 個 `GamePresentation` 測試類別至最輕分片。

## 1. 程式碼靜態審查（`7b208aff2..6de183987`）

1. **`Sources/GameCore/`（2 張 PR，REVIEW-L47 逐行讀過）**：`#3221` 移除全庫最後一處 `lazy.compactMap`（`RunDepot.swift:497`）；`#3225`（決策 1207）在 `RouteFollowing.swift` 補純決定論 `depotHasIncoming` 並以 `addingReportingOverflow` 保護時刻計算。新增行 **0 處** `try!`、`as!`、`fatalError`、`preconditionFailure`、強制解包。存檔維持版本 128。
2. **`Sources/GamePresentation/`、`Sources/Map3DMeshData/` 與 `RailwayGameApp/`**：全量掃描新增 Swift 與 Metal 行，**0 處** `try!`、`as!`、`fatalError`、`unsafeBitCast`、`Task.detached`、`lazy…first` 或集合強制解包，共 4 處命中皆已人工驗證：
   - `Map3DMetalView.swift:3315`（`Map3DShaderArchiveBox: @unchecked Sendable`）：背景序列化二進位著色器快取，唯讀持有複本；建議改串行佇列＋原子改名（REVIEW-L47 P3-2）。
   - `Map3DSceneStreaming.swift:264`（`UnsafeBufferPointer` + `bindMemory(to: Map3DPackedVertex.self)`）：前置已檢查 `plain.length == model.vertexCount * stride`，安全。
   - `Map3DJapanCars.swift:61`、`Map3DNatureTrees.swift:140`（各 1 處 `preconditionFailure`）：內建編譯期 Base64 網格不變量，已有單元測試覆蓋。
   - `MapPackDownloader.swift`（`#3218`、`#3244`）：iOS 27 `manifest` 查詢與 `-88404` 原地復原流程安全無崩潰，記 1 處重複重抓小清理（REVIEW-L47 P3-1）。

## 2. 編譯警告

- **Linux Swift 6.4 建置（`-warnings-as-errors`）**：
  - `6de183987`（`#3244`，164.1）push run `47952998667`（job `147096014491`，`success`）：**0 個 Swift／Clang 編譯器警告**（log 僅有 2 筆既有 `actions/cache` Node `DEP0040`/`DEP0169` 棄用提示）。
  - `0bf77c2a3`（`#3243`，164）push run `47882850738`（job `146852442130`，`success`）與 12-07 夜跑 `47717298284`（job `146296722673`，`success`）：皆 **0 個 Swift／Clang 編譯器警告**。
- **Xcode build（iOS Simulator）**：
  - `#3244` PR run `47946985583`（`823b85003`，job `147075421047`，`success`）與 `#3243` PR run `47876250497`（`7b2c0ab33`，job `146829536260`，`success`）：**0 個 Swift／Clang 編譯器警告**。log 裡 9 筆 `warning:` 全為既有環境雜訊（2 筆 Node deprecation、3 筆 `appintentsmetadataprocessor`「no AppIntents.framework」、4 筆 UI 測試執行期 `Accessing Environment<Bool>'s value outside of being installed on a View`，自 145 版即存在，同 DEBUG-161／163）。

## 3. `main` 推送、每晚排程與 full lane

### 3.1 期間的 `main` push `ci.yml`（`7b208aff2` 之後到 `6de183987`）

32 次合併的 push run：**28 次 `success`、4 次 `cancelled`**（`47656808956` `#3213`、`47663798696` `#3217`、`47665014827` `#3218`、`47779929733` `#3234`，皆被更新合併取代，決策 187 正常）、**0 次 `failure`**。最新 `6de183987`（`#3244`）push run `47952998667` 已 `success`。

### 3.2 每晚排程 `ci.yml`

- **`47717298284`（2026-12-06T23:37Z，`fb52b1f60`，`failure`）**：
  - **15 個 Linux 測試分片、6 組時刻體檢、`Placement audit (taiwan-1)`（62 分 11 秒）全部綠燈**。
  - `#3221` 台灣分片成效實證：`taiwan-1`（62m11s）與 `taiwan-2`（89m44s，地面月台後半＋9 區道路）雙雙遠低於 135 分上限，徹底終結 L46 P2-1 的 180 分逾時取消問題。
  - 失敗的 3 個工作皆為 `Map3DPlacementAuditTests.testWholeAuditHoldsItsBaseline` 基準未同步（該 commit 位於決策 1182／1196 之後、四國實測道路高程 `#3235`～`#3239` 之前）：
    - `Placement audit (taiwan-2)`（job `146300352974`，89m44s）：全數為優化低於基準（`D7 8 < 10`、`D10 3 < 6`、`D11 193 < 296`），零惡化。
    - `Placement audit (japan)`（job `146300353028`，51m58s）：`D6 15 > 13`、`D7 13 > 11`（對應決策 1196 市電貼齊路面）及 5 項大幅下降（`D2 8 < 17`、`D4 6 < 8`、`D5 9 < 42`、`D10 6 < 7`、`D11 134 < 208`）。
    - `Placement audit (hong-kong-and-finland)`（job `146300353050`，4m02s）：`D1 hongKong 16 > 15` 及 7 項大幅下降（HK `D4/D5/D9/D10/D11`、FI `D7/D11`）。
  - 其後 `#3235`（香港）、`#3236`（芬蘭）、`#3238`（日本）、`#3239`（台灣）陸續補齊四國實測道路高程並皆註記「Whole baseline awaits nightly `PLACEMENT_AUDIT=1`」，故列為 **REVIEW-L47 P2-1**，待下一次 `6de183987` 夜跑產出四國數值後一併同步。
- 備註：12-07 排程 `cron: '37 17 * * *'` 至截稿時（12-08 01:28 UTC）尚未被 GitHub Actions 排程啟動（無 queued／in_progress 之 `ci.yml` run）。

### 3.3 `full-lane-watch.yml` 與近期 full lane

- `47655513809`（Build 163 `7b208aff2`，12-06 13:31 UTC）：**`success`**（8/8 全綠，正式補記 163 full lane 結案）。
- `47720621807`（12-07 00:10 UTC 每晚排程，`fb52b1f60`）：**`failure`**。
  - `full-lane-watch.yml` run `47738660837`（12-07 02:53 UTC，排程）正常抓到 bot 起的失敗 run 並自動留言回報至 `#2878`（`issuecomment-7470264216`）。
  - 唯一失敗 job：`Xcode UI tests, second (iOS Simulator)`（job `146307394336`，87m58s）；其餘 `Xcode build`、`Xcode UI tests, lessons`、`iPad tutorial tests` 全綠。
  - 逐項追查失敗日誌與下載 `ui-second-trace` artifact：
    - `RealWorldMapUITests/testTheLoadingScreenGoesBackToTheStartScreen`：第 1 次失敗、重試第 2 次通過（已標 flaky）。
    - `HUDAlignmentUITests/testALessonsCardKeepsTheLines`：2 次重試皆在 `HUDAlignmentUITests.swift:506`（`app.launch()`）報 `Application 'io.github.a91453.RailwayGame' does not have a process ID`（第 1 次 221.7 秒、第 2 次 107.5 秒）。核對 `ui-second-trace.log`，兩個行程（PID `36856` 與 `40927`）在逾時前持續以 60–120 fps 穩定繪圖且 **0 份當機報告**（未產出 crash artifact，後續 `testAStationsPanelKeepsTheLines` 並成功終止仍在執行的 PID `40927`），確認屬 iOS 27.2 Simulator 啟動階段 XCTest 附著／靜止等待 flake，非 App 當機。

### 3.4 164.1（`6de183987`）的 full lane

- 協調者透過 `ios-full-lane.yml` run `47960417406`（觸發器 `success`，2026-12-08T01:11:27Z）啟動真正的 **`ios-build.yml` run `47960445205`**（`main @ 6de183987`，2026-12-08T01:11:38Z 開始，URL `https://github.com/a91453/railway-game-ios/actions/runs/47960445205`）。
- 截稿時 `47960445205` 仍為 **`in_progress`**（`Changes` 與 `Pick the Mac or a hosted runner` 已 `success`；`Xcode build`、`Xcode UI tests, second`、`Xcode UI tests, lessons` 執行中）。**嚴守規範：未見最終 `conclusion == success` 絕不標綠**，待完成後再補記至私有素材庫 `docs/memory/post-release-log-6.md`。

## 4. CIOPT-28（Linux 15 分片跨四次全跑分析與調整）

拉取近四次完整 15 分片 Linux 執行（皆在 CIOPT-26 `#3145` 與 `#3221` 之後）完整 log，解析所有 Test Suite 實測秒數並跨次比對以排除單次慢 runner 雜訊：

| 執行 | Run ID | Commit | 壁鐘範圍（最短～最長） | 測試總秒數範圍 | `campaigns-8` 測試／壁鐘 | `rest-1` vs `rest-2` 測試秒 | `has no CLASS_WEIGHTS` |
|---|---|---|---|---|---|---|---|
| #3234 PR 全跑 | `47774405670` | `d152079c6` | 577 s（9.6 m, `-6`）～ **1,484 s（24.7 m, `-8`）** | 464 s ～ **1,353 s** | **1,353 s**／24.7 m | 661 s vs 655 s | **0 筆** |
| 12-07 每晚排程 | `47717298284` | `fb52b1f60` | 688 s（11.5 m, `-10`）～ 1,329 s（22.1 m, `-13`） | 566 s ～ 1,160 s | **1,038 s**／19.8 m | 803 s vs 651 s | **0 筆** |
| #3225 push 全跑 | `47702828349` | `d932bc40c` | 755 s（12.6 m, `-6`）～ **1,064 s（17.7 m, `-8`）** | 615 s ～ **946 s** | **946 s**／17.7 m | 808 s vs 615 s | **0 筆** |
| #3221 push 全跑 | `47693351078` | `5a448d000` | 696 s（11.6 m, `-10`）～ 1,168 s（19.5 m, `-12`） | 581 s ～ 1,045 s | **967 s**／18.2 m | 694 s vs 904 s | **0 筆** |

- **跨四次確認真實不平衡（非慢 runner 雜訊）**：
  - `campaigns-8` 四次測試秒數中位數 **1,002.6 s**、平均 **1,076.1 s**（`946–1,353 s`），在快慢 runner 上皆居前 3、兩次為全場最慢，在 `47774405670` 已逼近 25 分鐘警戒線（24.7 分）。主因是 `Map3DFarViewTests` 隨新地標與 3D 場景增長達 702–1,035 s（中位數 753.6 s），同片還掛著 `SharedStationLayoutTests`（中位數 75.8 s）、`LiujiaLineTrainsTests`（53.4 s）、`Map3DFrontageTests`（43.1 s）等 13 個類別。
  - 最輕的三個 campaign 分片在四次中持續有明顯餘裕：`campaigns-3`（中位數 **646.4 s**、平均 669.2 s）、`campaigns-7`（中位數 **657.2 s**、平均 **656.3 s**、`602–708 s`）、`campaigns-11`（中位數 **658.1 s**、平均 667.5 s，且 `CLASS_WEIGHTS` 總和 1,034 為全場最低）。
  - `rest-1`（中位數 748 s、平均 742 s）與 `rest-2`（中位數 653 s、平均 707 s）平均僅差 35 秒，四次互有領先，屬正常 runner 浮動，不動 `rest`。
- **權重核對**：4 次全跑皆 **0 筆** `has no CLASS_WEIGHTS entry` 警告；交叉核對所有實測 ≥ 25 秒的測試類別，0 筆漏列、0 筆超過權重 1.8 倍，無需增改 `CLASS_WEIGHTS`。
- **本 PR 調整（`.github/scripts/swift-shards.sh` `classes_of`）**：
  - `SharedStationLayoutTests`（中位數 76 s，`GamePresentationTests`）：`campaigns-8` → `campaigns-7`（預估中位數 657 → 733 s）。
  - `LiujiaLineTrainsTests`（中位數 53 s，`GamePresentationTests`）：`campaigns-8` → `campaigns-3`（預估中位數 646 → 700 s）。
  - `Map3DFrontageTests`（中位數 43 s，`GamePresentationTests`）：`campaigns-8` → `campaigns-11`（預估中位數 658 → 701 s）。
  - 調整後 `campaigns-8` 預估卸載約 172 s（慢 runner ~220 s），4 次中位數由 **1,003 s → ~830 s**、慢 runner 壁鐘由 **24.7 分 → ~21.0 分**；三者皆屬 `GamePresentationTests`，不改變任何 PR 觸發層級。本機 macOS 內建 bash 3.2 不支援 `declare -A`，已以腳本驗證分片類別集合完全無缺無重且 `bash -n` 通過，完整 `swift-shards-selftest.sh` 與 15 分片實測交由本 PR 的 Linux CI 驗證。

## 5. 留給下一個

- 確認 Build 164.1 的 `ios-build.yml` run `47960445205` 最終結論（特別留意 `HUDAlignmentUITests/testALessonsCardKeepsTheLines` 是否正常綠燈），並更新至私有素材庫 `docs/memory/post-release-log-6.md`。
- 執行 Colab High-RAM 的 HEALTH-164 健檢（驗證 `#3225` 修復香港南港島綫＋東涌綫誤點回到 32／732 且零新退步）。
- 追蹤 REVIEW-L47 P2-1：從下一次 `6de183987` 夜跑 `PLACEMENT_AUDIT=1` 收集四國最新 `whole` 數據，統一更新 `Map3DPlacementAuditBaseline{Taiwan,HongKong,Japan,Finland}.swift`。
- 下一份 DEBUG 從 `6de183987` 之後看。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。
- Build 164.1 的 full lane `ios-build.yml` `47960445205`（執行中）。
- HEALTH-164 行車健康報告（待 Colab High-RAM 執行）。
- 本 PR `.github/scripts/swift-shards.sh` 調整之 `swift-shards-selftest.sh` 與 15 分片新壁鐘（待 Linux CI 實跑確認）。
