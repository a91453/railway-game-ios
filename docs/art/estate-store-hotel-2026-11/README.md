# 玩家的百貨與高塔飯店（決策 398 補記，2026-11-29）

`before-after.jpg`：上排改前（決策 398：EstateKit 的高塔飯店；百貨兩款各是四座商業館圍十字步道），下排改後（工作室的模型）。每排四格：高塔飯店、百貨第 1 款「購物中心」、百貨第 2 款「展覽宴會館」、高塔飯店。改後的飯店左邊是 A 組（米色）、右邊是 C 組（深色玻璃），B 組（褐色石材）沒畫；百貨第 1 款白牆、第 2 款淺灰牆。都從正面偏 20°、俯 40° 看。每格各自縮放到填滿，大小不能直接比（舊飯店塔 13 m 見方、新的 29 m；舊百貨每座館 17–21 m、新的整棟 44 m）。改前的屋頂畫成決策 398 四色中的第一色（藍）。這是 Linux 上用遊戲排好的網格畫的簡圖（平塗、有深度緩衝，`tools/layout-overview/`），**不是遊戲畫面**。

重畫：在改後的 commit 跑

```sh
LAYOUT_OVERVIEW_DIR=<dir> swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py raw.jpg 4 <old>/hotel-0.bin@20 <old>/departmentStore-0.bin@20 <old>/departmentStore-1.bin@20 <old>/hotel-0.bin@20 \
    <dir>/hotel-0-0.bin@20 <dir>/departmentStore-0-0.bin@20 <dir>/departmentStore-1-0.bin@20 <dir>/hotel-0-2.bin@20
```

`<old>` 是改前的網格：改前的 commit（`a013490`）沒有這幾種的輸出，所以用一個沒提交的暫時測試照當時 `placedKitLayouts` 的擺法（`Map3DEstateKit` 的零件、屋頂換成 `placedRoofs[0]`）寫出同格式的檔。再在左邊加一欄標字、縮成 2/3，存 JPEG 品質 85。

模型、七向圖、和照片的並排圖在素材庫 `a91453/railway-assets-private-2` 的 `game-art-previews/docs/art/estate-department-store-2026-11/revision-1/` 與 `estate-hotel-tower-2026-11/revision-2/`。
