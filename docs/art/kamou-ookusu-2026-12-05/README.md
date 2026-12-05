# 蒲生的大楠站上姶良市蒲生八幡神社的地面（決策 1179，2026-12-05）

`before-after.jpg`：上列從正面（正南，面向神社參道）看，下列從背面（正北）與東側低角度看；左是接之前（只有地面），中是接之後，右是低角度看板根與台基接縫。

- 地面是 `fukuoka` 地圖包的 `heights.dat` 畫出的 64 m 格網 `drawnGround`（每 0.50 m 一點，模型外 8 m，整體 26.00–33.91 m），草地色；站法照遊戲的 `landmarkFooting` 與 `plinth: Map3DPalette.embankment`：板根底面腳下地面從 28.54 m 升到 30.66 m（落差 2.13 m），樹站在腳下最高點 30.66 m，下方補上與板根苔蘚同色（`embankment` `#9DB07E`）的土坡台基（下探至最低地面下 0.30 m，埋入 `0.00 m`，通過 `Map3DLandmarkGroundTests`）。
- 簡圖（同 `tools/layout-overview/render.py` 正交深度緩衝平塗加單向明暗，JPEG 85），**不是遊戲的 Metal 畫面**；沒有城市建物、道路與神社建築。

本機／有快取環境重畫：

```sh
LANDMARK_STANDING_DIR=/tmp/ground LANDMARK_STANDING=kagoshima-tree-kamou-ookusu \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteRegisteredLandmarksOnTheirGround
G=/tmp/ground/kagoshima-tree-kamou-ookusu
python3 -I tools/layout-overview/render.py before-after.jpg 3 $G-before@90,30 $G-after@90,30 $G-after@90,8 \
  $G-before@270,30 $G-after@270,30 $G-after@0,12
```
