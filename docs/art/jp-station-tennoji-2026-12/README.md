# 天王寺駅站上京阪神地圖地面（決策 1293，2026-12-11）

模型：工作室 `jp-station-tennoji-2026-12/revision-2`（私有素材庫）。總覽圖的遊戲狀態：收購 `osakametro:M`（御堂筋線；本站自己的線尚未開賣）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔，紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.64684, 135.51425`（`--turn 0`），`--centre` 網格往東 `90.06 m`、往北 `24.27 m`，登錄中心 `34.6470580, 135.5152334`。
- **軌高與地面**：`railHeight: 5.0`（阪和線＝街面層），`keepsBelow: 1.2`（掘割月台不跟著拉高），`suppressesPlatforms: .elevated`，`plinth: concrete`。遊戲地面在站下由 `12.0` 升到 `16.98 m`（64 m 格斜面），站房立在最高處 `16.95 m`、低側補約 5 m 混凝土台基，埋地 `0.03 m`；模型腳＝掘割底，所以街面層高出周邊遊戲地面，是決策 1293 §3 的選擇。只買御堂筋線 `0` 切除（御堂筋線天王寺在隧道內）。
- **淨空**：離新今宮駅站房 `951.5 m`。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_ONLY=jp-station-tennoji KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-tennoji
python3 -I tools/layout-overview/render.py docs/art/jp-station-tennoji-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
