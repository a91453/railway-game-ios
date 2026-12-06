# 香港大嶼山竹篙灣樂園線終點站站房站上香港地圖地面與軌道（決策 1187，2026-12-06）

- `before-after.jpg`：上排左起為接回前（香港 `drawnGround`＋支線軌道與月台，無站房地標）、接回後東南 45°（八角門廳與大弧形鐵棚）、接回後西北 45°（西側貫通軌道廊道與月台）；下排左起為東端低角度（`0°, 12°`）、西端低角度（`180°, 12°`，可見開放式階梯大堂完整露出且暖灰石台基貼合坡地）、近俯視（`90°, 82°`，確認南股軌道正穿大弧棚北懸臂下且無預設站房／藍色雨棚干擾）。
- `osm-overlay-check.jpg`：工作室 `revision-1` 原版正射疊圖（2.5 px/m 全域＋8.0 px/m 細部），紅線為 OSM `way/112659018`（`84.83 × 35.41 m`），黃框為目標尺寸（`84.8 × 35.4 m`），藍線為周邊避讓建物與遊戲軌道點（`local [0.08, 16.15]`）。

## 實測數字（DISPATCH-CHECKLIST §5 & §6）

- **定位與轉角**：原點採工作室驗收之 OSM `way/112659018` 中心 `22.3153919, 114.0451412`，`--turn 0`（不加 `--centre`），遊戲內 `stationLandmarkPlace` 實測零位移（`centre = (-0.01, 0.00, 0.00) m`）、零侵入（`0.0 m²` / `0.0%` 裁切）。
- **地形與台基（`LANDMARK-PLINTH`）**：`hongkong` 地圖 `heights.dat` 畫出的 64 m 格網 `drawnGround` 在站房腳底（`Y ≤ +10.50 m`，完全位於北側軌道廊道以南）落差為 `8.12–9.18 m`（約 `1.07 m`）。設定 `plinth: Map3DPalette.limestoneWarm` 讓站房地板立於最高地面 `9.17 m`（實測被地形蓋過僅 `0.016 m`，遠低於 `0.50 m` 上限），低側以同色暖灰石台基延伸至最低地面以下 `0.30 m` 避免浮空。
- **OSM 周邊避讓實測**：對外最大突出 OSM 紅線 `0.36 m`（平面 IoU `98.93%`）；距周邊藍線建物最近為西側 `way/160663216` **`8.19 m`**、北側候車棚 `way/555324109` **`11.55 m`**／`way/258430319` **`11.75 m`**、南側亭棚 `way/1026937868` **`21.40 m`**，壓到藍線面積 **`0.00 m²`**。
- **簡圖說明**：`before-after.jpg` 為 `tools/layout-overview/render.py` 正交深度緩衝平塗加單向明暗（JPEG 85），**不是遊戲的 Metal 實機畫面**；不含周邊底圖建物與道路。

本機重畫指令：

```sh
HK_RESORT_STATION_GROUND_DIR=/tmp/hk-resort-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteHKResortStationOnItsGround
G=/tmp/hk-resort-ground/hk-resort-station
uv run --with numpy --with pillow python3 tools/layout-overview/render.py \
  docs/art/hk-resort-station-2026-12/before-after.jpg 3 \
  $G-before@45,35 $G-after@45,35 $G-after@225,35 \
  $G-after@0,12 $G-after@180,12 $G-after@90,82
```
