# 福岡的木造駅舎（決策 922 補記，2026-11-29）

`before-after.jpg`：日本一座月台、沒擴建的一般小站，上排改前（決策 922 第一次：作者舊版網格轉色票面），下排改後（工作室 r2：入母屋頂、正面切妻玄關、白灰泥配杉木腰板、和主屋分開的月台單坡雨庇）。每排三格是從正面（街側）偏 20°、月台側、側面俯 45° 看。每格各自縮放到填滿，兩排大小不能直接比（改前 30.7 m 長，改後 22.8 m）。這是 Linux 上用 `StationKitBuilder.genericHouse` 排好的網格畫的簡圖（平塗、有深度緩衝，`tools/layout-overview/`），**不是遊戲畫面**。

重畫：在改前與改後的 commit 各跑一次

```sh
LAYOUT_OVERVIEW_DIR=<dir> swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py raw.jpg 3 <before>/station-jp-wooden.bin@20 <before>/station-jp-wooden.bin@200 \
    <before>/station-jp-wooden.bin@110,45 <after>/station-jp-wooden.bin@20 <after>/station-jp-wooden.bin@200 <after>/station-jp-wooden.bin@110,45
```

再在左邊加一欄標字、縮成 2/3，存 JPEG 品質 85。

模型、七向圖、和舊版與日南、菁桐站的並排圖在素材庫 `a91453/railway-assets-private-2` 的 `game-art-previews/docs/art/old-port-japan-wooden-station-2026-11/revision-1/`。
