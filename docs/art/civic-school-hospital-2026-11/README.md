# 玩家的國小與綜合醫院（決策 963）

`overview.jpg`（決策 963 r6 補記，2026-11-28）：排在地塊上的樣子，由上到下國小改前、國小改後（46 m 地塊）、綜合醫院改前、改後（30 m 地塊）；每排三格是從正面偏 20°、背面、側面俯 45° 看。改前是素材庫 revision-5（作者舊版的 L 形校舍、拱頂體育館、雙棟醫院），改後是 revision-6（工作室重畫：一字長棟校舍加中央冠頂、三跨鋸齒頂體育館、裙樓加退縮主棟加急診雨庇；校舍沿正面、體育館在左後、操場在校舍後）。這是 Linux 上用排好的網格畫的簡圖（平塗、有深度緩衝，`tools/layout-overview/`），**不是遊戲畫面**。

重畫：在改前與改後的 commit 各跑一次

```sh
LAYOUT_OVERVIEW_DIR=<dir> swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py raw.jpg 3 <before>/school-0.bin@200 <before>/school-0.bin@20 <before>/school-0.bin@110,45 \
    <after>/school-0.bin@200 ... <before>/hospital-0.bin@200 ... <after>/hospital-0.bin@110,45
```

再在左邊加一欄標字、縮成 2/3。決策 963 第一次與 2026-11-25 補記的圖在 git 歷史裡這個檔案的前幾版。

2026-12-02 起遊戲用的是 `revision-7`（決策 963 r7 補記：校舍斜瓦長走廊、體育館折板山形頂，醫院沿用 r6）；`overview.jpg` 仍是 r5 對 r6，沒有重畫。r7 和 r6、舊版的並排圖是素材庫的 `compare-r6.jpg`、`compare-old.jpg`，排在地塊上的俯視是 `top-check.jpg`。

模型、七向圖、和舊版與參考新版建築的並排圖在素材庫 `a91453/railway-assets-private-2` 的 `game-art-previews/docs/art/civic-school-hospital-2026-11/revision-7/`（r6 的圖仍在 `revision-6/`）。
