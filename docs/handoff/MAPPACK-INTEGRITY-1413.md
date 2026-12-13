# MAPPACK-INTEGRITY-1413 交接

決策 [1413](../decisions/1413.md)。GamePresentation 已能判斷大小相符的壞檔，並以
`Refusal.damaged` 拒收；玩家按「重新下載」時，App 既有的整包重抓路徑會清掉舊檔。

## 留給後續（App 目標，本次未動）

1. **自動重試只刪壞複本。**`RailwayGameApp/App/MapPackDownloader.swift` 的 `fetch` 在
   `take` 回 `.damaged` 且非 `refetch` 時，可先呼叫
   `MapPackDownloads.removeDamagedFiles(target, within: [copiesFolder 下該包資料夾])`，
   再 `take` 一次（Copier 會從系統下載重新複製）。仍是 `.damaged`，或
   `MapPackCleanup.notOwned` 非空，才走整包重抓。`isComplete == false` 時不可標成
   `.downloaded`。
2. **`missingAfterEnsure`**（同檔約 1209–1213 行）目前只對 `.noManifest`／分包
   `.incomplete` 自動重抓一次。要不要把 `.damaged` 也納入，由下載負責人決定。
3. **`Copier.removeCopies()`** 用 `try?` 吞掉刪除錯誤（稽核 P03）。可比照
   `MapPackCleanup` 回報失敗，留待下次重試。
4. **實機驗收**（UNVERIFIED）：毀損複本的冷啟、重新下載、首次啟動讀檢查的耗時。

需要修改 App 目標時，照 CLAUDE.md 的 iOS 檢查（`ios-build.yml`）。
