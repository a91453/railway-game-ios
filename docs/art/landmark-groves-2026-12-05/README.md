# 地標周邊樹林三組八座（決策 1165）

每張上排是現在（只有建築），下排是加了樹林；三欄是三個方向（偏航 200°、20°、110°）。地面是遊戲的 64 m 格地面（`drawnGround`）。

- `jp-shrines-yutoku-inari-grove.jpg`：祐德稻荷神社
- `oita-usa-jingu-grove.jpg`：宇佐神宮上宮
- `tw-cien-pagoda-grove.jpg`：慈恩塔
- `tpe-temple-zhinan-grove.jpg`：指南宮
- `tw-wenwu-main-hall-grove.jpg`：日月潭文武廟（三殿）
- `yamaguchi-rurikoji-pagoda-grove.jpg`：瑠璃光寺五重塔
- `jp-castles-karatsu-grove.jpg`：唐津城
- `jp-shrines-munakata-grove.jpg`：宗像大社邊津宮

```sh
LANDMARK_GROVES_DIR=/tmp/groves swift test --skip-build --filter LayoutOverviewDumpTests/testWriteGrovesOnTheirGround
python3 -I tools/layout-overview/render.py OUT.jpg 3 /tmp/groves/<id>-before@200 /tmp/groves/<id>-before@20 /tmp/groves/<id>-before@110,25 \
    /tmp/groves/<id>-after@200 /tmp/groves/<id>-after@20 /tmp/groves/<id>-after@110,25
```

簡圖，不是遊戲畫面：沒有遊戲的光影、陰影、貼圖，也沒有地圖本來的樹。模型來源：`railway-assets-private-2`
`game-art-previews/docs/art/landmark-groves-2026-12/batch1/revision-1`（#1068）、`batch2/revision-1`（#1076）、`batch3/revision-1`（#1079）。
