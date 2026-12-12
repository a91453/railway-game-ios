# DEBUG-169（2026-12-13，含 0.6.0 (170) 實機熱修）

## 摘要

- 對象：0.6.0 (169)（`main @ 0b6a581b8`，涵蓋 168 `0c7876934` 之後 44 次合併至 `#3389`）與緊接發布之純止血熱修版 0.6.0 (170)（`main @ 58b445a52`，僅新增 `#3398` 決策 1359）。
- **實機重大事件（0.6.0 (169) → 已於 0.6.0 (170) 即時止血）**：
  - M4 iPad Pro（iPad16,3、iPadOS 27.3、8 GB RAM／App 上限 5.0 GB、安裝 16 個地圖包）於 15 分鐘內發生兩次 `EXC_CRASH / SIGABRT`（201 站 13 線跟車至 4,350 MB；141 站 10 線由 2D 切回 3D 卡在 0 場景塊 47 秒、記憶體由 2,109 MB 攀升至 4,611 MB 並觸發 6 次警告）與一次 `CPU 90 sec / 116 sec` 警告。
  - 以 169 dSYM 符號化定位兩組直接根因，並於 **PR `#3398`（決策 1359，34/34 全綠）** 完成六項修復後以 **`0.6.0 (170)`**（`58b445a52`，`VALID`、外部／公開測試送審）獨立發版取代 169：
    1. 預上傳 Metal 緩衝改由 `Map3DBuiltScene.Upload` 共用一次性交接，主執行緒 `take()` 後即釋放，系統／主動預警同步清快取。
    2. 串流改讀 `os_proc_available_memory()` 護欄（低於 `1,000 MiB` 或預警 10 秒內限單建置＋`3×3`；低於 `500 MiB` 連遠景救場一併暫停並卸除視野外遠塊）。
    3. 主動預警門檻依 `DeviceMemoryTier`（`tight`／`roomy`／`ample`）分級為 `300 / 500 / 800 MiB`。
    4. 海外地圖包改為先依 `RealWorldFrame` 世界邊界篩選相交主包再映射 PMTiles（完整保留京阪神 6 包與福岡 8 包）。
    5. `Builder.highSpeedTrack(in:)` 移入 `Map3DSharedBuild.highSpeedTrack(in:)` 共用快取，消除每批串流重算全圖 `GameWorld.lineJourney`／`TrainRoute.shortest` 造成的 90 秒 CPU 飆高。
    6. `Builder.takeChunks(keeping:)` 改為原地執行 `addViaducts`／`addFacadeParts` 與逐塊 `removeValue(forKey:)`，消除 14 個字典同時存在的 Copy-on-Write 雙份峰值，並於串流／增量重建先過濾外圈 256 m 緩衝塊。
- **結論：169 實機閃退與 CPU 飆高已於 170 落地修復；Full Lane 169 記下 2 項 iOS UI 測試失敗留待 0.7.0 追蹤修復。**

## 1. 編譯與主線 CI

- **0.6.0 (169) 封關（`0b6a581b8`）**：`#3389` 39/39 全綠、0 編譯警告；本機 Xcode 27.2 Release Archive 與 `mappack-kansai` v2 驗證 0 錯誤上傳（`READY_FOR_TESTING`）。
- **0.6.0 (170) 熱修（`58b445a52`）**：`#3398` 34/34 全綠（含 `Swift 6.4 (Linux) build` 警告視為錯誤 0 警告、`Xcode build (iOS Simulator)` 通過、11 項 `Map3DStreamingMemoryGuardTests` 通過）；本機 Xcode 27.2 Release Archive 0 錯誤上傳並轉 `VALID`。

## 2. Full Lane 169 結果（`ios-build.yml` run `48993306277`，`0b6a581b8`）

- 總結論：`completed / failure`（`Xcode build` 與 `Xcode UI tests, lessons` 通過，以下兩項失敗）：
  1. **`Xcode UI tests, second (iOS Simulator)`（job `150692924288`）**：
     - `HUDAlignmentUITests.testALessonsCardKeepsTheLines`（`HUDAlignmentUITests.swift:506`）：218.36 s 後報 `Application 'io.github.a91453.RailwayGame' does not have a process ID`（疑似模擬器進程重啟／逾時）。
     - `RealWorldMapUITests.testTheRealWorldMapIsReachedWithTheLargestText`（`RealWorldMapUITests.swift:798`）：兩次（357.34 s、365.87 s）皆報 `place.tra-taipei cannot be scrolled to: missing, app (0.0, 0.0, 874.0, 402.0)`（橫向最大動態字體下實景選單捲動找不到 `place.tra-taipei`）。
  2. **`iPad tutorial tests (iOS Simulator)`（job `150725151020`）**：`completed / failure`（無日誌留存，疑似逾時／中斷）。

## 3. 留給下一個

- 以同一 M4 iPad Pro 存檔（141～201 站、10～13 線、16 個地圖包）在 `0.6.0 (170)` 實機複驗 3D 跟車與 2D↔3D 切換之記憶體峰值、警告次數與 CPU 負載。
- 追蹤並修復 `RealWorldMapUITests.testTheRealWorldMapIsReachedWithTheLargestText` 在橫向最大字體下 `place.tra-taipei` 捲動定位問題，以及 0.7.0 首波合入後的 Full Lane 綠燈狀態。
- 下一份 DEBUG 從 `0.6.0 (170)`（`58b445a52`）之後看。
