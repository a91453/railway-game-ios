# DEBUG-163（2026-12-06）

## 摘要

- 派工：0.6.0 (163)（`main @ 7b208aff2`）發版後例行第 2、3 件（DEBUG、CIOPT；Mac 本機代理，工作樹 `/tmp/wt-audit-163`）。PR 審查見 [REVIEW-L46](../research/REVIEW_L46_2026-12-06.md)，金鑰檢查見 `assets-2` `docs/planning/SECRETS-AUDIT-163.md`，健康報告（HEALTH-163）另交 Colab High-RAM 跑。
- 範圍：161 → 163（`1b26e0336..7b208aff2`，first-parent 85 個合併 #3122～#3212，含 162）。`Sources/` 與 `RailwayGameApp/` 共 287 檔 +37,528／−3,840 行，其中 `Sources/GameCore/` 37 檔 +2,827／−380 行。
- **規則與 CI 腳本一個都不動**：`GameCore`、`GamePresentation`、`RailwayGameApp`、存檔版本、golden schema、`swift-shards.sh` 都不動。本 PR 純文件。
- **結論：CONCERNS（不擋發版）。** 沒有新 crash 路徑，Linux Swift 6.4 與 Xcode 皆 **0 個編譯警告**；期間 5 次 `main` push 紅燈全數已修回綠燈；近三次 `main` full lane（含 12-05、12-06）皆綠，且 L45 修好的 `full-lane-watch.yml` 每日排程已實測正常回報；15 個 Linux 測試分片均勻且 0 筆漏列權重（CIOPT-27 無需調整）。唯一持續紅點是每晚 `ci.yml` 的 `Placement audit (taiwan)` 在 12-06 夜跑（`47582457675`）觸及 180 分鐘上限被取消（`PLACEMENT-AUDIT-TAIWAN-SLOW`，§3.2）；Build 163 本身的 full lane（`ios-build.yml` `47655513809`）執行中（§3.4）。

## 1. 程式碼靜態審查（`1b26e0336..7b208aff2`）

1. **`Sources/GameCore/`（14 張 PR，REVIEW-L46 逐行讀過）**：新增程式沒有 `try!`、`as!`、`fatalError`、`preconditionFailure`、強制解包。`RunDepot.swift:497`（#3212 改到既有行）有 `line.trains.lazy.compactMap({ id in self.trainIndexFast(of: id) }).first(where: ...)`：`.first(where:)` 屬 `Sequence` 單次迭代且閉包純淨，非 159 當機的 `Collection.first` 雙重求值強制解包，安全（記為 REVIEW-L46 P3-3 風格待清）。存檔版本 119 → 128 全部採選填欄位向後相容，舊存檔不變。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`**：全量掃描新增 Swift 行，沒有 `try!`、`as!`、`fatalError`、`unsafeBitCast`。
   - `SettingsCache: @unchecked Sendable`（#3155）：以 `NSLock` 與 `generation` 計數器保護，無資料競態；惟 `deinit` 寫死從 `NotificationCenter.default` 移除而非建構子傳入的 `center`（正式 `shared` 常駐用 `.default` 不受影響，記為 REVIEW-L46 P3-1）。
   - `Map3DLandmarkGroves.swift`（7 處 `.min()!`/`.max()!`）與 `Map3DRoadBed.swift`（4 處 `.last!`）：均受前置非空守衛或固定網格輸入保護。
   - `Map3DRouteBuses.swift`、`Map3DWaterfowl.swift`（各 1 處 `preconditionFailure`）：編譯期內建 Base64 網格不變量，已有單元測試覆蓋。
   - `ScreenshotScene.swift`（1 處 `Task.detached`）：截圖場景組裝，不共用可變狀態。
   - `CabAnnouncerSpeaker`（#3195）：`@MainActor` 隔離、無系統語音乾淨降級、不觸碰共用 `AVAudioSession`。

## 2. 編譯警告

- **Linux Swift 6.4 建置**：`#3212`（`fb4c055f6`，`7b208aff2` 前一個程式合併）push run `47651642658` 的 `Swift 6.4 (Linux) build`（job `146088951740`，建置含 `-warnings-as-errors`，17.3 分）：**0 個 Swift／Clang 編譯器警告**（log 僅有 2 筆 `actions/cache` 的 Node deprecation warning）。`7b208aff2` 本身（#3211，純更新卡與三語說明）的 `47651654790` Linux build 亦已綠。
- **Xcode build（iOS Simulator）**：`#3211` PR run `47648120015`（`f729ba10b`，job `146077938550`）與 `#3212` PR run `47647906210`（`9bca2d790`，job `146078421551`）兩者合計涵蓋 `7b208aff2` 全部改動：**0 個 Swift／Clang 編譯器警告**。log 裡的 `warning:` 僅為既有 `appintentsmetadataprocessor` 的「no AppIntents.framework」3 次與 UI 測試執行期的 `Accessing Environment<Bool>'s value outside of being installed on a View` 4 次（145 起即存在，同 DEBUG-161）。

## 3. `main` 推送、每晚排程與 full lane

### 3.1 期間的 `main` push `ci.yml`（`1b26e0336` 之後到 `7b208aff2`）

85 次合併的 push run：50 次 `success`、29 次 `cancelled`（被更新合併取代，決策 187 正常）、**5 次 `failure`**（全數已修並驗證轉綠）、1 次 `in_progress`（`47651654790`，`7b208aff2`，Linux build 已綠、selected 分片執行中）：

| Run ID | Commit / PR | 失敗工作 | 原因與修復 |
|---|---|---|---|
| `47371803436` | `0e176ed9f` (#3127) | `Self-test the shard script` | `testNippoLine` 未列入每晚 `kyushu` 時刻體檢群組（與 #3123 交錯合併）；已由 #3135／#3140 修好。 |
| `47378419062` | `9ad158416` (#3133) | `Self-test the shard script` | 同上。 |
| `47385534258` | `1f4f50464` (#3139) | `Self-test the shard script` | 同上。 |
| `47405547752` | `b3beadb12` (#3135) | `Swift 6.4 (Linux) / rest-2` | 執行滿 30 分鐘逾時（CIOPT-26 #3145 尚未合併，當時 `NippoLineTests` 仍在 `rest-2`）；#3145 合併後消失。 |
| `47519007376` | `8e6e8b72c` (#3173) | `Swift 6.4 (Linux) / selected-3` | `Map3DBoxInstanceTests.testASceneWithInstancesDrawsTheSameCity` 失敗；已由 #3179 修好。 |

### 3.2 每晚完整 `ci.yml`

- **`47452103863`（12-05 00:07 UTC，`b56b63a0d`，`failure`）**：15 個 Linux 測試分片與 6 組時刻體檢（含 `branch-lines-and-rovaniemi` 與新加入的 `kyushu`）全部綠燈；`Placement audit (japan)` 與 `(hong-kong-and-finland)` 綠燈；僅 `Placement audit (taiwan)` 以 6,794 秒（113 分）跑完但紅在 `屏遮那 R2`（1 vs 0）與 `R4`（196 vs 2，當時阿里山之字形坡度／月台尚未修）。#3153 與 #3167 合併後該數值已回基線。
- **`47582457675`（12-05 23:26 UTC，`ed4871479`，`cancelled`）**：
  - 15 個測試分片、6 組時刻體檢、`Placement audit (japan)`（52.5 分）與 `Placement audit (hong-kong-and-finland)`（3.6 分）**全部綠燈**——確認 HEALTH-161 第 1～3 項（宜蘭線簡化、福岡七隈線、熊本市電）已穩定過關。
  - 唯一未過：`Placement audit (taiwan)`（job `145873092117`）跑滿 **180 分鐘**被取消。進度檔顯示 `R4` 僅 2 條（1 秒完成、無 `屏遮那 R2`），但月台稽核加第一區 `內灣線竹東合興` 耗掉 **9,812 秒（163.5 分）**，之後每區約 100 秒，跑到第 7／9 區 `木柵機廠`（10,422 秒）時觸頂取消。對照同日手動全跑 `47510468922`（`8a8a673b3`），同一工作跑 152 分鐘通過，顯見慢 runner（~1.3×）疊加 `PLACEMENT-AUDIT-TAIWAN-SLOW` 會撞破 180 分鐘上限（記為 REVIEW-L46 P2-1）。

### 3.3 `full-lane-watch.yml` 與近期 full lane

- `full-lane-watch.yml`（REVIEW-L45 P2-2 新增每日排程）**已於正式排程驗證生效**：
  - `47471264752`（12-05 03:05 UTC）：抓到 bot 起的 `47457814919`（`e45339337`，綠），自動留言回報 #2878（`issuecomment-7430798824`）。
  - `47599823982`（12-06 02:45 UTC）：抓到 bot 起的 `47585332416`（`ed4871479`，綠），因前一次 `47517051566` 已綠，正確不重複留言。
- 期間已完成之 `main` full lane（`ios-build.yml`，`workflow_dispatch`）：
  - `47457814919`（12-05 00:55 UTC，`e45339337`）：**success**（驗證 REVIEW-L45 P2-1 型錄 UI 測試修復）。
  - `47517051566`（12-05 11:56 UTC，`8a8a673b3`）：**success**。
  - `47585332416`（12-05 23:59 UTC，`ed4871479`）：**success**。

### 3.4 163（`7b208aff2`）的 full lane

- 主控已透過 `ios-full-lane.yml` run `47655504515`（觸發器 `success`）啟動真正的 **`ios-build.yml` run `47655513809`**（`main @ 7b208aff2`，2026-12-06T13:31:51Z 開始）。
- 截稿時 `47655513809` 仍為 **`in_progress`**（`Xcode build`、`Xcode UI tests, second`、`Xcode UI tests, lessons` 進行中），須待 `47655513809` 的最終 `conclusion` 出爐再確認並補記於 `post-release-log-5.md`。

## 4. CIOPT-27（Linux 15 分片分析）

比對近三次完整 15 分片 Linux 執行（皆在 CIOPT-26 #3145 之後），避免單一慢 runner 誤差：

| 執行 | Run ID | Commit | 總壁鐘範圍（最短～最長） | 測試總秒數範圍 | `rest-1` 測試秒 | `rest-2` 測試秒 | `has no CLASS_WEIGHTS` 警告 |
|---|---|---|---|---|---|---|---|
| #3212 push 全跑 | `47651642658` | `fb4c055f6` | 711 s（11.8 m, `-12`）～ 1,283 s（21.4 m, `-13`） | 602 s ～ 1,150 s | 684 s（壁鐘 831 s） | 701 s（壁鐘 868 s） | **0 筆** |
| 12-06 每晚排程 | `47582457675` | `ed4871479` | 625 s（10.4 m, `-6`）～ 1,375 s（22.9 m, `-8`） | 517 s ～ 1,235 s | 964 s（壁鐘 1,157 s） | 714 s（壁鐘 896 s） | **0 筆** |
| 12-05 手動全跑 | `47510468922` | `8a8a673b3` | 718 s（12.0 m, `-3`）～ 1,247 s（20.8 m, `-13`） | 603 s ～ 1,126 s | 633 s（壁鐘 793 s） | 618 s（壁鐘 814 s） | **0 筆** |

- **Runner 差異核對**：
  - `campaigns-8` 在 12-06 夜跑最慢（測試 1,235 s，其中 `Map3DFarViewTests` 923 s），但在 #3212（838 s，`Map3DFarViewTests` 624 s）與 12-05（789 s，`579 s`）皆屬中段，純屬 ~1.5× 慢 runner。
  - `campaigns-13` 在 #3212（1,150 s）與 12-05（1,126 s）最長，但在 12-06 夜跑僅 734 s，同樣屬 runner 速度浮動（且最長壁鐘 21.4 分仍遠低於 25 分警告線與 30 分上限）。
  - `rest-1` 與 `rest-2` 在 #3212（684 s vs 701 s）與 12-05（633 s vs 618 s）幾乎完全平手；12-06 夜跑 `rest-1` 多出約 250 s 為該台 runner 偏慢約 1.4× 所致（多支小類別同比例拉長）。
- **權重核對**：3 次全跑皆 **0 筆** `has no CLASS_WEIGHTS entry` 警告；以腳本額外交叉比對所有實測 ≥ 25 秒的測試類別，無任何漏列權重，亦無任何類別顯著重於其 `CLASS_WEIGHTS`。
- **結論：均勻無需調整**，本輪不動 `.github/scripts/swift-shards.sh`。

## 5. 留給下一個

- 確認 Build 163 的 `ios-build.yml` run `47655513809` 最終結論（§3.4），以及 Colab High-RAM 的 HEALTH-163 報告。
- 追蹤 `Placement audit (taiwan)` 180 分鐘逾時問題（`PLACEMENT-AUDIT-TAIWAN-SLOW`，REVIEW-L46 P2-1）：需拆出月台與道路兩支 job 或縮減 debug 耗時，讓每晚 `ci.yml` 穩定轉綠。
- 下一份 DEBUG 從 `7b208aff2` 之後看。

## UNVERIFIED

- iOS 實機、Metal、聲音、跟車 fps。
- Build 163 的 full lane `ios-build.yml` `47655513809`（執行中）與 `main` push `47651654790` 的 `selected` 分片（執行中）。
- HEALTH-163 行車健康報告（另交 Colab High-RAM 執行中）。
