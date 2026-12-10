# DEBUG-167（2026-12-10）

## 摘要

- 對象：0.6.0 (167)（`main @ ec5084100`，涵蓋 166 `8fe636cde` 之後 26 次合併 `#3299～#3324`）發版後除錯與 CI 提速（**CIOPT-31**）。程式碼靜態審查見 [REVIEW-L50](../research/REVIEW_L50_2026-12-10.md)。
- **本 PR 改動**：
  1. **CIOPT-31（`.github/scripts/swift-shards.sh`、`.github/scripts/swift-shards-selftest.sh`）**：將 `PRESENTATION_PARTS` 由 `12` 調升至 `20`，補齊 `Map3DKansaiStationsTests:405`、`HongKongSharedCorridorTests:157` 並上調三個實測超重的既有權重（`KansaiEveryLineTests:298`、`SharedStationLayoutKyushuTests:373`、`KansaiRailwaysTests:162`）；全量分片將 `Map3DKansaiStationsTests` 放入 `campaigns-8`、`HongKongSharedCorridorTests` 放入 `campaigns-11`。
  2. **REVIEW-L50 P2-1 清理**：刪除 `Sources/GamePresentation/WhatsNewNext/new/` 殘留之 3 份重複檔，並更正 `WhatsNew.swift`／日文翻譯／`.github/testflight-whats-new.md` 中伊丹機場僅飛九州國內線之說明。
  3. 補入 `REVIEW_L50_2026-12-10.md`、`DEBUG-167.md` 與 `THREADS_WRITING.md` 0.6.0 (167) 紀錄。
  - `GameCore`、存檔版本（128）、golden schema（77）與地圖包均不動。
- **結論：CONCERNS（均已鎖定根因與修法，不影響規則正確性）。**
  - 本機與 Linux CI 編譯均 **0 警告**；`main @ ec5084100` CI `48536231079` 經重跑 30 分鐘逾時分片後 100% 全綠。
  - 期間兩張 `main` push 撞 30 分鐘分片上限（0 測試失敗），本 PR 的 CIOPT-31 將單片上限由 ~33 分鐘壓回 ~20 分鐘。
  - 12-10 每晚排程 `48492641199` 抓到 3 筆預算同步項（日本放置稽核變好 2 項降基線、剛開圖之 `osakametro:M` 尖峰班距 +1 分待建專屬預算）。
  - 實機 iOS 27.3 TestFlight 覆蓋安裝 167 錄得 Apple `Managed Background Assets` 系統目錄寫入 `Manifest.json` 權限失敗（Error 513），導致新包缺 `LicenseInfo` 卡在 1% 與舊包要 v15 授權回 `-88404`（詳見 §4）。

## 1. 編譯警告

- **本機 Swift 建置（本 PR）**：`swift build --build-tests -Xswiftc -warnings-as-errors` 通過，**0 警告**。
- **Linux CI（`48536231079`、`ec5084100`）**：`Swift 6.4 (Linux) build` 通過，0 警告。
- **Xcode iOS 建置（`48529146674`、`cd8c4ea88`）**：`Xcode build (iOS Simulator)` 通過，0 編譯器警告。

## 2. `main` 推送、每晚排程與 Full Lane（`8fe636cde..ec5084100`）

### 2.1 `main` push `ci.yml`（26 次合併）

- **23 次 `success`**（含最終 `ec5084100` `48536231079` 與 `b051dd438` `48526550549`）、**1 次 `cancelled`**（`48464596870` 被後續合併取代）、**2 次 `failure`**（均為 30 分鐘逾時而非程式錯誤）：
  - `48483749202`（`080fe1aab`）：`selected-12` 逾時（新類別無權重擠入末尾分片），由 `#3319` 補 7 個權重修正。
  - `48492717197`（`52f9b7212`）：`rest-2` 逾時，同樣因 `#3319` 合入前新類別擠入 `rest`。
- `#3324` 合入後 `48536231079`（`ec5084100`）初跑時 `selected-11`（32m05s）與 `selected-12`（32m13s）及 `selected-5`（32m06s）均於 0 失敗下逼近／撞上 30 分鐘步驟上限，重跑 `--failed` 後全綠（`selected-12` 29m51s 驚險通過）。

### 2.2 12-10 每晚排程 `48492641199`（`080fe1aab`）

3 筆失敗皆屬預算／基線同步，無程式崩潰：
1. **`Placement audit (japan)`**：`D5 japan 8 < 10`、`D6 japan 19 < 20`（實質改善！需於 168 調降 `Map3DPlacementAuditBaseline.swift`）。
2. **`Timetable checkup / taiwan-metro-realistic`** 與 **`taiwan-metro-simple`**：`osakametro:M` 開圖後納入檢查，第 1 天 `not sent 0, late 0, late out of a depot 0, peak gap +1 min > +0`（預設預算為 `+0`，需於 168 於 `CheckupBudgets/` 補入京阪神專屬預算）。

### 2.3 Full Lane 追認

- `ios-full-lane.yml`（`48556340383`）已對 `ec5084100` 觸發 `ios-build.yml` run `48556373517`，本文件提交時仍在執行中（`Xcode build`、`second`、`lessons` 三線並跑）。

## 3. CIOPT-31：Linux presentation 分片 30 分鐘逾時根因與實測校準

解析 `48536231079`（`ec5084100`）與 `48526550549`（`b051dd438`）全部 12 份 `selected-*` log：

1. **總權重超過 12 份承載極限**：`GamePresentationTests` 1,172 個類別總權重由 11-30 的 `13,019 s` 成長至 `23,880+ s`，即使完美平均分 12 份每份權重仍高達 **`1,990 s`（33.2 分）**，直接頂穿 `timeout-minutes: 30`。
2. **兩個新類別漏列 `CLASS_WEIGHTS`**（雙 run 唯一兩條 `has no CLASS_WEIGHTS entry` 警告）：
   - `Map3DKansaiStationsTests`：**`405.3 s`**（`48536231079` `selected-12`）／`385.1 s`（`48526550549` `selected-12`）。
   - `HongKongSharedCorridorTests`：**`156.5 s`**（`48536231079` `selected-5`）／`83.9 s`（`48526550549` `selected-5`），直接把 `selected-5`（已有 `KansaiShinOsakaTests 628 s`＋`Map3DSceneRebuildTests 274 s`）推到 `32m06s`。
3. **三個既有類別實測高於原權重**：`KansaiEveryLineTests`（275 → 實測 `297.6 s`）、`SharedStationLayoutKyushuTests`（360 → 實測 `372.5 s`）、`KansaiRailwaysTests`（155 → 實測 `161.7 s`）。
4. **本次調整**：
   - `PRESENTATION_PARTS` **`12 → 20`**（每份最重權重約 `1,200 s`／20 分，加上準備約 22 分，保留 ~8 分鐘安全餘裕）。
   - `CLASS_WEIGHTS` 補入 `Map3DKansaiStationsTests:405`、`HongKongSharedCorridorTests:157` 並同步上調上述三項。
   - 全量分片將 `Map3DKansaiStationsTests` 放入較輕的 `campaigns-8`（`1,100 → 1,505 s`），`HongKongSharedCorridorTests` 放入 `campaigns-11`（`1,228 → 1,385 s`），避免拖慢 `rest-1`/`rest-2`。

## 4. Build 167 實機診斷

### 4.1 iOS 27.3 TestFlight 覆蓋更新後地圖包全卡 1%

在 iPhone 17 Pro（iOS 27.3）從 166 覆蓋安裝 167 後，出現 6 包京阪神地圖包全卡 `下載中 1%`／`下載中` 且 `mappack-fukuoka` 無法升至 v16（對照同版 167 在 iPad 上全部 16 包皆正常下載 `used`）。以系統日誌查獲完整根因（與 `DEBUG-150` 之 `Staged Subpaths.plist` 權限 513 同源）：

1. **系統層權限鎖死**：`Managed Background Assets Helper Service` 嘗試把新版 `Manifest.json` 寫入系統內部目錄（`/private/var/mobile/Containers/Data/InternalDaemon/.../io.github.a91453.RailwayGame/Manifest.json`）連續失敗 19 次（`Checking for updates failed: 你沒有在檔案夾「io.github.a91453.RailwayGame」裡面儲存檔案「Manifest.json」的權限`），使磁碟上的 `Manifest.json` 永遠停在 166 舊版（僅含 `fukuoka:v15`，無 `kansai*`）。
2. **連鎖效應**：
   - `mappack-kansai*`：`STExtractionService.privileged` 讀舊磁碟清單找不到 `LicenseInfo`，將加密 `.aar` 直接餵給 `libAppleArchive`，0.1 s 內報 `[0x90008000] archive stream read error (header)` 後卻不中止，管線卡死在首個 ~334–365 KB 緩衝區（`363,072 / 24,263,140 = 1.5% → 1%`）。
   - `mappack-fukuoka`：`STExtractionService` 讀舊清單以已淘汰的 `v15` UUID 向 Commerce 伺服器要授權，回傳 `-88404`。
3. **168 App 端防護規劃**（另案實作）：
   - `MapPackDownloader` 捕捉 `checkForUpdates()` 的權限 513 錯誤（目前 `try?` 吞掉）並偵測下載進度停滯逾時，在設定頁明確提示重開機或備份後重裝 App。
   - 下載器改為序列化佇列（一次 1–2 包），避免「下載全部」同時開啟 6–7 條 `STExtractionService` 管線。
   - 錯誤摘要改將錯誤碼置於 `manifest=[...]` 之前，不再因 16 個地圖包清單過長而截斷關鍵錯誤碼。

### 4.2 iPadOS 27.3 點擊 2D 地圖右下角 MapLibre `(i)` 閃退

在 iPad Pro M4（iPadOS 27.3）剛自 3D 切回 2D（記憶體約 3.25 GB／5.0 GB）時，點擊 MapLibre 內建 `(i)` 按鈕觸發 `EXC_BREAKPOINT (SIGKILL)`（`Namespace FOUNDATION, Code 0x1`）：
- 符號化堆疊：`-[MLNMapView showAttribution:]` → `+[MLNAttributionInfo attributionInfosFromHTMLString:]` → `-[NSHTMLReader _loadUsingWebKit]` → `WebKitLegacy +[WebPreferences initialize]` → `JavaScriptCore pas_bootstrap_free_heap_allocate_with_alignment` → `pas_crash_with_info_impl0`。
- 168 修法（另開專單）：於 `OSMMapBackground.swift` 攔截 `attributionButton` 點擊，改為直接開啟遊戲原生的「資料來源」頁面（`onCredit`），徹底避免載入 `WebKitLegacy`／`JavaScriptCore`。

## 5. 留給下一個

- 追蹤 167 Full Lane `48556373517` 結果與 `HEALTH-167`。
- 168 處理 `Placement audit (japan)` 降基線、`osakametro:M` 時刻體檢預算、REVIEW-L50 P2-2（京阪神地面資料署名）與上述 `MapPackDownloader` 防護。
- 下一份 DEBUG 從本 PR 之後看。
