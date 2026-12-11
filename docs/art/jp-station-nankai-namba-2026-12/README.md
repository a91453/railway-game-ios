# 南海難波駅站上京阪神地圖地面（決策 1293，2026-12-11）

模型：工作室 `jp-station-nankai-namba-2026-12/revision-2`（私有素材庫）。總覽圖的遊戲狀態：收購 `osakametro:M`（御堂筋線；本站自己的線尚未開賣）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔，紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.66314, 135.50208`（`--turn 0`），`--centre` 網格往東 `-37.08 m`、往北 `-23.12 m`，登錄中心 `34.6629323, 135.5016750`。
- **軌高與地面**：`railHeight: 10.0`（高架頭端月台層），`suppressesPlatforms: .elevated`（模型自帶高架月台；地下的御堂筋線なんば等不收），`plinth: concrete`。站下地面 `3.0 m` 全平，`0 m` 埋地；只買御堂筋線時站下沒有遊戲軌道（隧道不算），`0` 切除，也沒有遊戲車站落在站房下。
- **淨空**：離新今宮駅站房 `1,059.9 m`。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_ONLY=jp-station-nankai-namba KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-nankai-namba
python3 -I tools/layout-overview/render.py docs/art/jp-station-nankai-namba-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
