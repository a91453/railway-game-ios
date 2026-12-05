# 維多利亞女王像站上香港維多利亞公園的地面（決策 1179，2026-12-05）

`before-after.jpg`：上列從正面（正南，面向高士威道與香港中央圖書館）看，下列從背面（正北）與東側低角度看；左是接之前（只有地面），中是接之後，右是低角度看花崗岩台座底階。

- 地面是 `hongkong` 地圖包的 `heights.dat` 畫出的 64 m 格網 `drawnGround`（每 0.50 m 一點，模型外 8 m，整體 5.35–5.93 m），草地色；站法照遊戲的 `landmarkFooting`（不設額外 `plinth`）：台座底（2.16 × 2.04 m）腳下地面為 5.62–5.68 m（落差僅 0.07 m，遠小於 `Map3DLandmarkGroundTests` 的 0.50 m 上限），站在 5.62 m 保持官方實測總高 **4.94 m**（銅像 2.49 m＋花崗岩台座 2.45 m）不拉高、不加厚。
- 簡圖（同 `tools/layout-overview/render.py` 正交深度緩衝平塗加單向明暗，JPEG 85），**不是遊戲的 Metal 畫面**；沒有城市建物、道路與公園步道。

本機／有快取環境重畫：

```sh
LANDMARK_STANDING_DIR=/tmp/ground LANDMARK_STANDING=hk-statue-queen-victoria \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteRegisteredLandmarksOnTheirGround
G=/tmp/ground/hk-statue-queen-victoria
python3 -I tools/layout-overview/render.py before-after.jpg 3 $G-before@90,30 $G-after@90,30 $G-after@90,8 \
  $G-before@270,30 $G-after@270,30 $G-after@0,12
```
