# DEBUG-168（2026-12-11）

## 摘要

- 對象：0.6.0 (168)（`main @ 0c7876934`，涵蓋 167 `ec5084100` 之後 18 次合併 `#3325～#3343`，無 `#3330`）發版後除錯、CI 分析與權重重校（**CIOPT-33**）。程式碼靜態審查見 [REVIEW-L51](../research/REVIEW_L51_2026-12-11.md)。
- **本 PR 改動**：
  1. **REVIEW-L51 P2-1 修復（`Sources/GamePresentation/MapPackDownloadQueue.swift`、`Tests/GamePresentationTests/MapPackDownloadQueueTests.swift`）**：修正 `MapPackTrouble.needsReinstall(_:)`，移除「兩次純 `.stalled` 即要求刪 App 重裝」之規則，改為僅對明確的系統快取異常碼（`.systemCache`：`NSCocoaErrorDomain (513)`、`-88404`、`0x90008000`、`archive stream read error`、`Staged Subpaths.plist`）顯示重裝提示，避免斷網或不穩網路誤導玩家刪除本機獨有存檔。
  2. **CIOPT-33（`.github/scripts/swift-shards.sh`）**：維持 `PRESENTATION_PARTS=20`，依公開 run `48715210340`（`0c7876934`）與 `48769686123`（`023557685`）實測秒數下修 10 個嚴重高估權重、上調 5 個低估權重，並補齊 5 個遺漏權重（含 `OsakaLoopLineTests:99`，並放入全量最輕分片 `campaigns-6`），將 20 份最慢分片從 `~1,083 s` 壓降至 `~846 s`。
  3. 補入 `docs/research/REVIEW_L51_2026-12-11.md` 與 `docs/handoff/DEBUG-168.md`。
  - `GameCore`、存檔版本（128）、golden schema（77）與地圖包均不動。
- **結論：HEALTHY（CI 全區間 0 失敗，唯一 iOS UI 測試子工作取消待補跑，P2-1 與 CIOPT-33 已於本 PR 同步落地）。**
  - `main @ 0c7876934` 推送 CI（`48715210340`）與 168 每晚排程（`48746823351`）均 **100% 全綠、0 失敗、0 缺權重警告**。
  - 168 區間 18 次 `main` 推送 **16 綠、2 取消**（取消者均由緊接之下一筆合併覆蓋並轉綠），無任何逾時或程式紅燈。
  - `ios-full-lane.yml`（`48750960638`）觸發之 `ios-build.yml` `48750992646`：`Xcode build (iOS Simulator)`、`Xcode UI tests, lessons` 與 `iPad tutorial tests` 皆 `success`，唯 `Xcode UI tests, second` 為 `cancelled`（不影響建置與主教學流程，留待下一輪追蹤）。

## 1. 編譯警告

- **Linux CI（`48715210340`、`0c7876934`）**：`Swift 6.4 (Linux) build` 通過（`success`），0 警告。
- **每晚排程（`48746823351`、`0c7876934`）**：`Swift 6.4 (Linux) build` 通過（`success`，14.8 m），0 警告。
- **Xcode iOS 建置（`48750992646`、`0c7876934`）**：`Xcode build (iOS Simulator)` 通過（`success`），0 編譯器警告。

## 2. `main` 推送、每晚排程與 Full Lane（`ec5084100..0c7876934`）

### 2.1 `main` push `ci.yml`（18 次合併）

- **16 次 `success`**（含最終 `0c7876934` `48715210340`）、**2 次 `cancelled`**、**0 次 `failure`**：
  - `48697223053`（`03a3b2d24`，#3338）：`cancelled`，由 1 分鐘內合併之 `#3339`（`c8d63ce99`，`48697246104` `success`）覆蓋。
  - `48699714407`（`8b60f10ca`，#3340）：`cancelled`，由緊接合併之 `#3341`（`05008e6f8`，`48700331417` `success`）覆蓋。
- 167 時因 12 份撞 30 分鐘上限之逾時事件在 CIOPT-31（20 份）與 CIOPT-32 後完全消失。

### 2.2 12-11 每晚排程 `48746823351`（`0c7876934`）

- **全綠（35 `success`、2 `skipped`、0 失敗）**：
  - 所有 13 個 `campaigns-*`（13.7–25.4 m）與 `rest-1`（28.6 m）／`rest-2`（20.6 m）全數通過。
  - 4 項 `Placement audit`（`japan` 19.1 m、`taiwan-1` 12.9 m、`taiwan-2` 15.8 m、`hong-kong-and-finland` 4.9 m）、4 項 `Every line bought`（`taiwan-real` 5.9 m、`taiwan-flat` 4.6 m、`kyushu-real` 7.9 m、`kyushu-flat` 5.9 m）與 6 項 `Timetable checkup`（10.5–35.3 m）全綠，DEBUG-167 紀錄之日本放置基線與 `osakametro:M` 預算同步項均已清零。
  - 需留意 `rest-1` 已達 `28.6 m`（逼近 30 m 上限），故本 PR CIOPT-33 將後續合入的 `OsakaLoopLineTests`（99 s）直接配置到最輕分片 `campaigns-6`（13.7 m）而非留在 `rest`。

### 2.3 Full Lane 追認（`0c7876934`）

- `ios-full-lane.yml`（`48750960638`）觸發 `ios-build.yml` run `48750992646`（`0c7876934`）：
  - `Xcode build (iOS Simulator)`：**`success`**
  - `Xcode UI tests, lessons (iOS Simulator)`：**`success`**
  - `iPad tutorial tests (iOS Simulator)`：**`success`**
  - `Xcode UI tests, second (iOS Simulator)`：**`cancelled`**（104.5 分鐘後取消）

## 3. CIOPT-33：20 份 presentation 分片實測權重重校

解析 168 封板推送 `48715210340`（`0c7876934`）與 168 後首筆程式推送 `48769686123`（`023557685`）全部 20 份 `selected-*` job log：

1. **高估舊權重造成嚴重分片偏斜**：
   - `48715210340` 最慢分片 `selected-19` 實測 **`1,075.3 s`**（`Map3DSceneRebuildTests` 274.0 s ＋ `KansaiEveryLineTests` 272.9 s ＋ `Map3DRealBuildingsTests` 175.2 s 等），最輕分片 `selected-3` 僅 `400.0 s`（相差 2.69 倍）。
   - `48769686123` 最慢分片 `selected-19` 實測 **`1,083.3 s`**（`KansaiEveryLineTests` 276.1 s ＋ `Map3DSceneRebuildTests` 275.8 s ＋ `Map3DRealBuildingsTests` 176.0 s 等），`selected-2` 達 `1,078.2 s`、`selected-5` 達 `1,073.1 s`，而最輕分片 `selected-10` 僅 `371.2 s`（相差 2.92 倍）。
   - 主因在於 10 個早期高估類別（經 `WorldPath.Near` 與多次路線優化後大幅提速，原權重 317–756 s 實測僅 46–271 s）獨佔半數分片配額，迫使真正耗時的類別集中擠進末尾分片。
2. **實測對比與權重重校**（`.github/scripts/swift-shards.sh`）：

| 類別 | 調整方向 | 原權重 | `48715210340` 實測 | `48769686123` 實測 | 新權重 |
|---|---|--:|--:|--:|--:|
| `LoopsStraightBesidePlatformsTests` | 高估下修 | 756 | 150.5 s | 150.3 s | **150** |
| `ShinkansenThroughRunsTests` | 高估下修 | 734 | 383.7 s | 271.2 s | **271** |
| `SanyoShinkansenTests` | 高估下修 | 610 | 165.1 s | 186.1 s | **186** |
| `RealLineBoughtAgainKyushuTests` | 高估下修 | 504 | 106.4 s | 106.8 s | **107** |
| `HongKongSharedTrackBuyOrderTests` | 高估下修 | 432 | 95.7 s | 76.6 s | **96** |
| `ThsrTaichungPlatformsTests` | 高估下修 | 388 | 90.2 s | 91.2 s | **91** |
| `RealLineBundleTests` | 高估下修 | 380 | 106.2 s | 88.7 s | **89** |
| `ThsrEndPlatformsTests` | 高估下修 | 372 | 136.0 s | 83.2 s | **83** |
| `YilanLineSaleTests` | 高估下修 | 360 | 99.1 s | 76.2 s | **76** |
| `ThsrExpressThroughAndSpeedTests` | 高估下修 | 317 | 50.6 s | 45.6 s | **46** |
| `HongKongCorridorBoughtAgainTests` | 低估上調 | 140 | 140.8 s | 240.8 s | **241** |
| `Map3DLandmarkPlinthTests` | 低估上調 | 22 | 32.7 s | 37.9 s | **38** |
| `Map3DRealBuildingsTests` | 低估上調 | 161 | 175.2 s | 176.0 s | **176** |
| `AirRoutesTests` | 低估上調 | 98 | 77.5 s | 112.3 s | **112** |
| `Map3DShadowTests` | 低估上調 | 15 | 29.3 s | 28.7 s | **29** |
| `OsakaLoopLineTests` | 補齊遺漏 | — | — | —（PR #3346 `48789218676` 實測 98.9 s） | **99** |
| `Map3DBusRegistryTests` | 補齊遺漏 | — | 9.2 s | 13.6 s | **14** |
| `RealLineStoreysTests` | 補齊遺漏 | — | 17.1 s | 12.8 s | **13** |
| `HongKongEveryLineFlatTests` | 補齊遺漏 | — | 12.1 s | 12.6 s | **13** |
| `LandPriceGridTests` | 補齊遺漏 | — | 12.0 s | 12.3 s | **12** |

3. **效果預估**：
   - 維持 `PRESENTATION_PARTS=20` 不減片數；重校後 `GamePresentationTests` 總權重由 `24,177` 降至 `20,825`，`Map3DStationLandmarksTests`（權重 1,069，兩 run 實測 `848.1 s`／`845.5 s`）於 `selected-1` 獨立一片，其餘 19 片配額均落在 `1,039–1,040`，最慢分片實測由 **`~1,083 s` 壓降至 `~846 s`**（約節省 4 分鐘尾端等待時間）。
   - 全量分片將 `OsakaLoopLineTests` 放入 `campaigns-6`（12-11 每晚最輕之 13.7 m 分片，重校後總權重 `1,199 → 1,298`），防止 `rest-1` 逼近 30 分鐘上限。

## 4. REVIEW-L51 P2-1 同步修復摘要

- 168 新增之 `MapPackTrouble.needsReinstall(_:)`（決策 1288）原先在出現兩次 `.stalled` 時即顯示「刪除 App 並重新安裝」警告；在純斷網或訊號極差環境下，連點兩張地圖包停滯 60 秒便會誤判系統快取毀損，進而誘導玩家刪除僅存於本機的存檔。
- 本 PR 將 `MapPackTrouble.needsReinstall(_:)` 收斂為僅在任一失敗訊息包含明確 `.systemCache` 特徵碼時回傳 `true`，並同步更新 `MapPackDownloadQueueTests` 驗證兩次純 `.stalled` 回傳 `false`、各類系統快取異常碼回傳 `true`。

## 5. 留給下一個

- 觀察 CIOPT-33 合併後 20 份 `selected-*` 與每晚 `rest-1`／`campaigns-6` 的實測收斂情形；若 20 份最慢一片穩定低於 16 分鐘，下一輪可再評估是否微調 `PRESENTATION_PARTS`。
- 追蹤後續 `ios-build.yml` 中 `Xcode UI tests, second` 的執行時間與取消原因。
- 下一份 DEBUG 從本 PR 之後看。
