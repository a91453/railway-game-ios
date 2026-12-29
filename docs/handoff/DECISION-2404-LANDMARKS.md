# DECISION-2404-LANDMARKS：五座地標接回 3D 地圖

派工簡報 #372，決策 [2404](../decisions/2404.md)，分支 `claude/project-thread-p2z4kk`，PR #4503，疊在 #4487 上。存檔與 golden 不動。上下文壓縮 2 次，這個 session 依規則停手，不再加新工作。

## 進度

- 做到哪：藥師寺、唐招提寺、三鳳宮、甘棠第、拉普蘭廳都已接回，文案、鎖檔、總覽圖與決策寫完；私有素材庫的清冊與經驗檔另有一張配對的 Draft PR。
- 已驗證：雲端 Linux 編譯零警告；`Map3DDecision2404LandmarksTests` 12 項與相關類別通過，數字與清單在決策第 10 節。
- 下一步的第一個指令：`gh api "repos/a91453/railway-game-ios/commits/<PR 的 head>/check-runs?per_page=100"`，看 CI；紅了只修那一項，全綠後在總控的討論單回報，由總控審合。

## 還留下什麼

- #4487 要先合。#4489、#4490 改到相鄰的登錄行，後合的可能要解一次衝突。
- Android 台灣南部場景包單獨量是 81,751,280 bytes。和 #4490 都合入後推算約 85,009,712 bytes，超過這個分支上的測試上限 80 MiB。總控已裁決改成 100 MiB，數字由 #4490 改，所以 #4490 先合比較順。
- 地面高度若要再調，跑 `testNothingOfTheMapsIsDrawnOverTheirFloors`：它用含底圖的完整場景量，只量裸地看不出公園草地貼著鋪面。

## UNVERIFIED

- iPhone 與 Android 實機畫面與幀數、iOS 與 Android 建置、整套測試。
- 和 #4489、#4490 一起合入後的方格面數與場景包大小（上面是推算）。
