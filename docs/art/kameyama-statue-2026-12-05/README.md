# 龜山上皇像站上東公園的地面（決策 1167，2026-12-05）

`before-after.jpg`：上列從正面（西北偏西、台階那一側）看，下列從背面看；左是接之前（只有地面），中是接之後，右是低角度看台座腳。

- 地面是測試建出的福岡地圖 `drawnGround`（每 0.5 m 一點，模型外 8 m），草地色；站法照遊戲的 `landmarkFooting`：站在腳下最低的地面 5.50 m，腳下最高 5.66 m，高的那角台座底埋 0.16 m，沒有到 0.5 m（`Map3DLandmarkGroundTests`），也沒有到要加台基的程度。
- 簡圖（`tools/layout-overview/render.py`，平塗加一個方向的明暗），**不是遊戲的 Metal 畫面**；沒有城市建物、道路、樹與公園步道。

重畫：

```sh
LANDMARK_STANDING_DIR=/tmp/ground LANDMARK_STANDING=fukuoka-statue-kameyama \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteRegisteredLandmarksOnTheirGround
G=/tmp/ground/fukuoka-statue-kameyama
python3 -I tools/layout-overview/render.py before-after.jpg 3 $G-before@209,30 $G-after@209,30 $G-after@209,8 \
  $G-before@29,30 $G-after@29,30 $G-after@119,12
```
