# 社區診所與社區活動中心接回（決策 1173）

`civic-lots-on-drawn-ground.jpg`：城市公共地塊的診所與活動中心站在遊戲的 64 m 格地面（`drawnGround`）上，上排是改站法之前（模型已換新，
站在地塊中心的地面高度），下排是決策 1173。四欄：台北車站旁的活動中心（平地）、新店的診所（落差 0.23 m）、淡水的活動中心（0.56 m）、
淡水的診所從背面看（0.47 m）。偏航 25°（最後一欄 205°）、俯角 40°。

```sh
CIVIC_GROUND_DIR=/tmp/civic CIVIC_GROUND_AT=25.1700,121.4420 swift test --skip-build --filter LayoutOverviewDumpTests/testWriteCivicLotsOnTheirGround
python3 -I tools/layout-overview/render.py OUT.jpg 4 /tmp/civic/hall.bin@25,40 /tmp/civic/clinic.bin@205,40 ...
```

簡圖，不是遊戲畫面：沒有遊戲的光影、陰影、貼圖，地面只畫草地的綠。模型來源：`railway-assets-private-2`
`game-art-previews/docs/art/civic-clinic-community-2026-12/revision-1`（#1106）。
