# MAP-PACK-UPDATE（2026-12-03）

- 派工：協調（Chien 12-03：「有時候地圖包不會自動更新，要按刪除再下載才會更新，要多更新按鈕嗎」）。雲端 Linux，分支 `claude/project-thread-2qzz2k`。
- 存檔版本、決策號、golden schema、GameCore 不動；原因與修法寫在[決策 819](../decisions/819.md)「後來（MAP-PACK-UPDATE）」。

## 做了什麼

- `RailwayGameApp/App/MapPackDownloader.swift`：舊版時每個包都要最新版（不只 `checkForUpdates()` 名單裡的）；讀舊版時再問 6 次、回前景再問；「更新」與「重新下載」要不到就整包重抓。
- `RailwayGameApp/App/RailwayGameApp.swift`：回到前景呼叫 `MapPackDownloader.lookForNewVersions()`。
- `RailwayGameApp/Views/SettingsView.swift`：讀舊版時「更新」按鈕＋說明，沒在玩時旁邊照樣有「刪除地圖資料」。
- `Sources/GamePresentation/MapPackDownloads.swift`：`MapPackStatus.earlier` 寫「有新版」、`Offer.update`、`triesWhileEarlier`、`looksAgain`；日文三句。

## 還留下什麼

- 實機驗收（下一版 TestFlight）：見決策 819 最後一行。Apple 代管下載只有實機能驗，Linux 與 Simulator 都跑不到 `AssetPackManager`。
