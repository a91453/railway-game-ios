# LANDMARK-GROUND：台北地標那條路的 8 個地標站上地面（決策 1162 後記，2026-12-05）

每張圖左邊是改之前（站在本體四角最低的地面），右邊是改之後；上下兩列是兩個方向。
簡圖（`tools/layout-overview/render.py`，平塗加一個方向的明暗），地面是遊戲畫的地面（`drawnGround`）取格點，草地色；不是遊戲畫面。

| 圖 | 內容 |
| --- | --- |
| `kaohsiung-main-station.jpg` | 高雄車站中央 230 m：站廳、舊站房原本埋 2 m |
| `taipei-101.jpg` | 台北 101 裙樓（60 m 以下） |
| `chiang-kai-shek-memorial-hall.jpg` | 中正紀念堂 |
| `grand-hotel.jpg` | 圓山大飯店：入口落在地面上，背面嵌進山坡 |
| `others.jpg` | 台北車站、西門紅樓、旗津渡輪站、高雄流行音樂中心 |

重畫：

```sh
LANDMARK_GROUND_DIR=/tmp/ground swift test --skip-build --filter LayoutOverviewDumpTests/testWriteTaipeiLandmarksOnTheirGround
python3 -I tools/layout-overview/render.py OUT.jpg 2 /tmp/ground/grandHotel-before@40,15 /tmp/ground/grandHotel-after@40,15
```
