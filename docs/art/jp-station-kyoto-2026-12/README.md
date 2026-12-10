# 京都駅站上京阪神地圖地面（決策 1284，2026-12-10）

模型：工作室 `jp-station-kyoto-2026-12/revision-2`（私有素材庫）。總覽圖的遊戲狀態：收購 `jrwest:A`（JR 京都線，京都開局）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角（`225°, 35°`）、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔（素材庫 commit `e0b69aa5`），紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點 `34.9854853, 135.7585846`，`--turn 0`；模型南擴（13・14 番大棚）讓外框偏南，接回用 `--centre`，網格往東 `+3.36 m`、往北 `-10.45 m`，登錄中心 `34.9853914, 135.7586214`。
- **軌高與地面**：照總控提醒，`railHeight: 11.5`（新幹線 11–14 番軌面）、`suppressesPlatforms: .elevated`（只收高架月台，不整站 `.all`），`plinth: concrete`。站下地面 `26.3–29.0 m`（坡差 2.7 m），站房立在 `29.0 m` 台基，`0 m` 埋地。遊戲 `A` 在京都是地面（世界 `28.0 m`，畫出 `28.85 m`），低於 11.5 m 的一半，站房照地面立、不拉，遊戲五座地面月台全留，切掉 `1.49%`（平地 `1.19%`）。
- **淨空**：離京都タワー `107.71 m`；工作室量的最近藍線建物北側 `w451980287` `0.35 m`、南側 `w888812491` `1.87 m`，689 棟 `0` 重疊；120 條軌 `0` 侵入。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-kyoto
python3 -I tools/layout-overview/render.py docs/art/jp-station-kyoto-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
