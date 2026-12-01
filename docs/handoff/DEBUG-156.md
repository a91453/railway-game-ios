# DEBUG-156（2026-11-30）

## 摘要

- 派工：156 發版後例行檢查（HEALTH-156 與 DEBUG-156）。雲端 Linux，分支 `gemini/health-156`（Antigravity）。
- 範圍：155 → 156（`2f1cc5c89..1361ed0b8`，first-parent 24 個合併；`Sources/` 與 `RailwayGameApp/` 共 86 檔 +5,068／−582 行，其中 `Sources/GameCore/` 9 檔 +256／−27 行）。
- **只量、不改規則**：`GameCore`、存檔版本（維持 116）、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/` 與決策編號皆不動。
- **結論：HEALTHY（無新 crash、無新編譯警告、無新退步；155 遺留的香港寫實準點率退步已於 `#2922` 修復）**。

## 1. 程式碼靜態審查（`2f1cc5c89..1361ed0b8`）

1. **`Sources/GameCore/`（9 檔，+256／−27 行）**：
   - `#2918`（`TrackFouling.swift`、`TrackSpacing.swift`、`RailwayNetwork.swift`、`GameWorld.swift`）：批次延後 `foulingSpans` 更新，以 `beginDeferringFouling()`／`endDeferringFouling(flushing:)` 成對管理深度並加 `precondition(foulingDeferralDepth > 0)` 保護；`planBox(of:)` 改零配置。
   - `#2922`（`ApproachLocking.swift`、`RouteNeeds.swift`、`WorldMovement.swift`，決策 1064）：區間閉塞跟馳套用進站號誌 `approachLimit`，並保留 `startedBeyondApproachReach` 避免影響 > 14 km 長區間。
   - `#2924`（`LimitedRunningCurve.swift`、`ServiceRun.swift`、`WorldMovement.swift`，決策 1061）：長途高速列車進站限速區二分搜尋，上下界皆有 `guard slow >= 1, slow < top` 與 `max(1, longest >> 12)` 防無窮迴圈或除零。
   - 未發現未保護的強制解包、除零或越界風險。
2. **`Sources/GamePresentation/` 與 `RailwayGameApp/`（77 檔，+4,812／−555 行）**：
   - 掃描所有新增的 `!`、`fatalError`、`precondition`、`as!`、`try!`：僅兩處 `v.map(\.x).min()!`／`.max()!` 位於 `corners(triangle)` 固定 3 頂點陣列，不會為空；其餘 3D 建物、水平面、高鐵台中月台、道路接合等皆以 `guard !...isEmpty` 守住。

## 2. 編譯警告檢查

- **156 full lane Xcode build**：`ios-full-lane.yml` run `46382080212` → `ios-build.yml` run `46382100049`（commit `1361ed0b8`，`Xcode build (iOS Simulator)` job `141723650853`）log 中 **0 個 Swift／Clang 編譯器警告**（僅有既有 runner Node deprecation、`appintentsmetadataprocessor`、warm-up launch 與 UI test 執行期 SwiftUI `Environment<Bool>` 訊息）。
- **雲端 Linux Swift 6.4.0 release 建置**：於 `acb37a8`（156 `1361ed0b8` 後另合進 4 個純 3D／UI PR `#2928`–`#2931`）執行 `swift build -c release -Xswiftc -enable-testing --build-tests`（5,172 秒），**0 個編譯器警告**。

## 3. `main` 推送檢查與 full lane 確認

- **156 發版 commit `1361ed0b8`**：
  - push `ci.yml`（run `46382065705`）：**綠**。
  - `ios-full-lane.yml`（run `46382080212` → `ios-build.yml` run `46382100049`）：**全綠**（Xcode build、UI tests、second、lessons、iPad tutorial 全數 `success`，僅 `Remember that this change passed` 略過）。依 `post-release-routine.md` 不重複觸發。
- **`2f1cc5c89..1361ed0b8` 期間曾紅的 push `ci.yml`（4 次，已修）**：
  - `9d503920d`（`#2919`）、`fa61de318`（`#2920`）、`cd25a39ba`（`#2921`）、`40cf0053a`（`#2923`）在 `selected-7` 失敗，原因全為 `#2919` 更新 `scenery-coalBunker` 模型後漏更 `hashes.lock.json`（`Map3DModelPackLockTests.testEveryModelIsAsLocked`），已於 `#2925`（`90fcfef88`）修復，之後至 `1361ed0b8` 全綠。

## 4. 每晚時刻表體檢追蹤（`ci.yml` schedule）

- 最近一次每晚體檢（run `46322617616`，2026-11-29 23:18 UTC，commit `cecd12f50`）跑在 `#2922`（決策 1064）合併之前：
  - **已收尾**：熊本市電誤入臺灣捷運體檢（`DEBUG-155`）已於 `#2918` 修復；香港寫實組（`hk SIL realistic` 129、`hk EAL_LMC realistic` 24、`hk TCL+AEL+DRL realistic` 15）已於 `#2922`（決策 1064）大幅修復（SIL 129→11、EAL_LMC 24→1、TCL+AEL+DRL 15→5），並於 `HEALTH-156` 交叉確認 `hk-sil-tcl` 誤點由 159/732 大降至 30/732。
  - **仍留待後續（155 既有遺留，非 156 新退步）**：`trtc:BR realistic`（159 > 149+7）、`tymc:A realistic`（2 > 1）、`tymc:A simple`（123 > 92+4）、`taiwan ntdlrt:V+ntdlrt:VB simple`（4 > 1+2），`#2922` 刻意保留不動 `Taiwan.swift`（見 `docs/decisions/1064.md` §4），待下一次含 `#2922`／`#2924` 的每晚體檢驗證後另案收尾。

## UNVERIFIED

- 含 `#2922`（決策 1064）與 `#2924`（決策 1061）的下一次每晚完整 `ci.yml`（schedule）尚未執行；本輪未另行重跑整套 `TimetableCheckupFullTests`。
- iOS 實機、Metal 繪圖、聲音與跟車 fps。
