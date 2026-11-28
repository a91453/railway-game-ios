# 舊版地面站接進遊戲（決策 1042）

`overview.jpg`（決策 1042 §6）：左舊外型（決策 1042 第一次接進來的舊版站房 s／m／l 與藍雨棚）、右 r3 新外型（工作室重畫，assets-2 #704：鋼灰懸浮屋頂、綠採光罩或頂冠、銀邊鋼灰雨棚，和橋上站同一家族），遊戲鏡頭 40° 從站前與月台側看。決策 1042 第一次的改前改後（台灣款一般站 → 舊版站房）在 git 歷史裡這個檔案的上一版。三個場景：兩座側式月台（s）、島式加側式（m）、同一組月台擴建兩級（l）。

重建：`tools/old-models/export-old-ground.swift`（檔頭寫怎麼編）把六個場景寫成 `.m3dmodel`。舊外型是 commit `9e53a536` 編出來的 `*-after`，新外型是這次的 `*-after`，再

```sh
node tools/model-look/shoot.mjs --model <new>/s-after.m3dmodel --before <old>/s-after.m3dmodel \
    --labels 舊外型,新外型 --focus 0,-8,3,22,12,5 --out s.jpg
```

m、l 用 `--focus 0,-12,5,32,20,8`（l 加 `--max-triangles 30000`）；總覽是三張的第二部分接起來。完整的看圖表在 assets-2 `game-art-previews/docs/art/old-port-station-ground-2026-11/in-game/`。
