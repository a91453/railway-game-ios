# 新今宮駅站上京阪神地圖地面（決策 1293，2026-12-11）

模型：工作室 `jp-station-shin-imamiya-2026-12/revision-2`（私有素材庫）。總覽圖的遊戲狀態：收購 `osakametro:M`（御堂筋線；本站自己的線尚未開賣）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔，紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.65020, 135.50050`（`--turn 0`），`--centre` 網格往東 `106.41 m`、往北 `33.54 m`，登錄中心 `34.6505013, 135.5016620`。
- **軌高與地面**：`railHeight: 6.0`（JR 高架軌面，站房中線那一層；南海 `14.60 m` 跟著升降），`suppressesPlatforms: .elevated`，`plinth: concrete`。站下地面 `2.0–3.0 m`，站房立在 `3.0 m` 台基上，`0 m` 埋地；只買御堂筋線 `0` 切除。
- **淨空**：離通天閣 `395.6 m`、天王寺駅 `951.5 m`。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_ONLY=jp-station-shin-imamiya KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-shin-imamiya
python3 -I tools/layout-overview/render.py docs/art/jp-station-shin-imamiya-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
