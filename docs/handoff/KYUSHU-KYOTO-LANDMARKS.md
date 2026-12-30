# KYUSHU-KYOTO-LANDMARKS：九州與京都六座地標接入 3D 地圖（決策 2394）

## 進度

- 做到哪：六座的網格、登記、地面、鎖檔、測試、三語小卡、決策檔與總覽圖都在同一個 Draft PR，沒有做到一半的程式。
- 已驗證什麼：清單與數字在 `docs/decisions/2394.md` §10。
- 下一步的第一個指令：看這個 PR 的 CI；有紅就先讀那一項的紀錄，只重跑失敗的項目。

## 還留下什麼

- CI 全綠以後，由接手的 session 向總控回報完單，再由總控審查與合併。私有素材庫有一張配對的 Draft PR（模型清單狀態與六份經驗），在這個 PR 之後合。
- iPhone 與 Android 實機的畫面與幀數沒有看過（UNVERIFIED）。
- 以後要賣門司港段的鐵路時，九州鐵道紀念館西北側的長棚離股道很近，重跑 `Map3DDecision2394LandmarksTests` 的 `testBesideTheLinesOfTheirMaps`。
- 九州鐵道紀念館與杵築城的總覽圖是在最後一次微調以前拍的：紀念館後來抬高 0.4 m，杵築城遠景的格窗換了一個灰色。
- 要重新產生網格：用 `tools/landmarks/glb_to_swift.py --turn 0 --pack`，`--raise` 依決策檔 §1；杵築城遠景的色槽 12 要改成 `arcade`。

存檔版本、golden schema、`GameCore`、`Android/` 與網格上限都沒有動。上下文壓縮次數：2，所以這個 session 停止實作，只收尾這個 PR。
