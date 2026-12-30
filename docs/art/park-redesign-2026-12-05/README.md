# 公園套件翻新（決策 1171）

`parks-on-drawn-ground.jpg`：公園組景站在遊戲的 64 m 格地面（`drawnGround`）上，上排是 `main`（`228afee2`），下排是決策 1171；
四欄是台北車站周邊的池畔景與遊戲區、北投的遊戲區、基隆的社區花園，圖下寫各自腳下地面的落差。偏航 215°、俯角 45°。

真實公園不再擺組景（決策 2428），產生下排資料的 `testWriteParksOnTheirGround` 已一起刪除；圖留作當時的紀錄。當時的指令：

```sh
PARK_GROUND_DIR=/tmp/parks PARK_GROUND_AT=25.0478,121.5170 swift test --skip-build --filter LayoutOverviewDumpTests/testWriteParksOnTheirGround
python3 -I tools/layout-overview/render.py OUT.jpg 4 /tmp/parks/park-4.bin@215,45 ...
```

簡圖，不是遊戲畫面：沒有遊戲的光影、陰影、貼圖，地面只畫公園的綠。模型來源：`railway-assets-private-2`
`game-art-previews/docs/art/park-redesign-2026-12/revision-2`（#1089）。
