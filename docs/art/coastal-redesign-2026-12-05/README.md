# 海濱套件翻新接回（決策 1172）

`overview.jpg`：玩家的碼頭與遊艇港站在真實位置的 `drawnGround` 上，上排 `main`、下排這一張。左起基隆（25.1520, 121.7410）的碼頭（退岸 6 m）、
高雄旗津（22.6120, 120.2680）的碼頭、基隆的遊艇港（退岸 6 m）、淡水（25.1830, 121.4110）的遊艇港。

簡圖（`tools/layout-overview/render.py`，平塗加一個方向的明暗），不是遊戲的 Metal 畫面。重做：

```sh
SHORE_GROUND_DIR=/tmp/shore SHORE_GROUND_AT=25.1520,121.7410 swift test --skip-build --filter LayoutOverviewDumpTests/testWriteShoresOnTheirGround
python3 -I tools/layout-overview/render.py OUT.jpg 2 /tmp/shore/wharf-6@40 /tmp/shore/marina-6@40
```

模型與來源：`a91453/railway-assets-private-2` `game-art-previews/docs/art/coastal-redesign-2026-12/revision-2`。
