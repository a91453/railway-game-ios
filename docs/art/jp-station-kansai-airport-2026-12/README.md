# 関西空港駅站上京阪神地圖地面（決策 1293，2026-12-11）

模型：工作室 `jp-station-kansai-airport-2026-12/revision-2`（私有素材庫）。總覽圖的遊戲狀態：收購 `osakametro:M`（御堂筋線；本站自己的線尚未開賣）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔，紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.43607, 135.24347`（`--turn 0`），`--centre` 網格往東 `-6.32 m`、往北 `-15.48 m`，登錄中心 `34.4359309, 135.2434012`。
- **軌高與地面**：不設 `railHeight`（模型軌面＝腳下 `0.00 m`，照建好的樣子立在地面），`suppressesPlatforms: .all`（模型自帶 2 面 4 線地面月台；站下只會有本站，空側ウイングシャトル不是遊戲車站），`plinth: concrete`。站下地面 `0.0–1.0 m`，站房立在 `1.0 m`，`0 m` 埋地；未收購與只買御堂筋線都 `0` 切除。
- **淨空**：工作室量的避讓建物 16 環 `0` 重疊（第二駐車場 `0.53 m`）。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_ONLY=jp-station-kansai-airport KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-kansai-airport
python3 -I tools/layout-overview/render.py docs/art/jp-station-kansai-airport-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
