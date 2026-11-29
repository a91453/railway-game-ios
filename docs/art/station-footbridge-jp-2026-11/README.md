# 福岡款跨站天橋（決策 936 補記，2026-11-29）

`before-after.jpg`：兩股軌道、兩座側式月台的日本款天橋（兩座樓梯塔、2 段跨距、兩端端牆、軌道間一支墩），上排改前（r4：照作者舊版網格的人字頂、灰桁架），下排改後（工作室 r5：平頂加綠採光冠、深色玻璃帶、木層帶、白柱）。前三格是近景，從 30°、120°（俯 15°）、210°（俯 42°）看；最後一格是遠景版，從 30° 看。兩排同一個放法、同一個比例。這是 Linux 上用 `Map3DStationFootbridge.add` 照 `Map3DScene.Builder` 的放法排好的網格畫的簡圖（平塗、有深度緩衝，`tools/layout-overview/`），**不是遊戲畫面**。

重畫：在改前（換回舊的 `Map3DStationFootbridgeMesh.swift`）與改後各跑一次

```sh
LAYOUT_OVERVIEW_DIR=<dir> swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py raw.jpg 4 <before>/footbridge-jp.bin@30 <before>/footbridge-jp.bin@120,15 \
    <before>/footbridge-jp.bin@210,42 <before>/footbridge-jp-far.bin@30 <after>/footbridge-jp.bin@30 \
    <after>/footbridge-jp.bin@120,15 <after>/footbridge-jp.bin@210,42 <after>/footbridge-jp-far.bin@30
```

再在左邊加一欄標字、縮成 2/3，存 JPEG 品質 85。

模型、七向圖、和舊版與橋上駅舎的並排圖在素材庫 `a91453/railway-assets-private-2` 的 `game-art-previews/docs/art/station-footbridge-2026-11/revision-5/`。
