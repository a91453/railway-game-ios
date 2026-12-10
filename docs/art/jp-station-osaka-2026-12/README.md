# 大阪駅站上京阪神地圖地面（決策 1284，2026-12-10）

模型：工作室 `jp-station-osaka-2026-12/revision-1`（私有素材庫）。總覽圖的遊戲狀態：收購 `jrwest:A`（JR 京都線・神戶線）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角（`225°, 35°`）、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔（素材庫 commit `e0b69aa5`），紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.7025000, 135.4961111`（`--turn 0`），模型外框東西不對稱，接回用 `--centre`，網格往東 `-67.07 m`、往北 `-0.44 m`，登錄中心 `34.7024960, 135.4953782`。
- **軌高與地面**：`railHeight: 7.0`（模型高架軌面），`suppressesPlatforms: .all`（模型自帶 1–11 番六座高架月台），`plinth: concrete`。遊戲 `A` 在大阪是高架（世界 `10.7 m`，畫出 `11.55 m`）；站下地面 `0.0–1.0 m`，站房立在最高角 `1.0 m` 的台基上，`0 m` 埋地；7.0 m 的模型軌面拉到畫出的 `10.55 m`（高出站地面），切掉 `0.32%`（`2,042 m²`，上限 15%）。平地 `10.85 m`、同樣 `0.32%`。
- **淨空**：離阪急大阪梅田駅站房 `79.16 m`；工作室量的最近藍線建物 `w1316299649` `0.47 m`、`w974021326` `1.42 m`，314 棟 `0` 重疊；85 條高架軌 `0` 侵入。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-osaka
python3 -I tools/layout-overview/render.py docs/art/jp-station-osaka-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
