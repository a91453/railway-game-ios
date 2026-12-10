# 新大阪駅站上京阪神地圖地面（決策 1284，2026-12-10）

模型：工作室 `jp-station-shin-osaka-2026-12/revision-1`（私有素材庫）。總覽圖的遊戲狀態：收購 `jrwest:A`、`osakametro:M`（御堂筋線）。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角（`225°, 35°`）、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔（素材庫 commit `e0b69aa5`），紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點（PLATEAU 底稿）`34.7336642, 135.5001544`，`--turn 0`，不加 `--centre`。
- **三層**：在來線（地面，模型月台 `1.10 m`）、御堂筋線（高架，模型軌面 `5.9 m`）、新幹線（模型 4F，月台 `13.60 m`）。遊戲 `A` 在新大阪是地面（世界 `1.34 m`），`M` 是高架（世界 `12.0 m`），新幹線尚未上架。
- **軌高與地面**：`railHeight: 5.9`（御堂筋軌面）、`keepsBelow: 1.2`（拉高時在來線月台不跟著升高）、`suppressesPlatforms: .elevated`（只收掉遊戲的高架月台，地面在來線月台留著）、`plinth: concrete`。站下地面 `0.0–2.0 m`，站房立在 `2.0 m` 台基，`0 m` 埋地。只買 `A`：遊戲軌道低於模型軌面一半，站房照地面立、不拉，遊戲月台全留，切掉 `1.55%`。買了 `M`：`5.9 → 10.85 m` 拉高，切掉 `0.90%`（只 `M`）到 `2.30%`（`A`＋`M`），兩種收購順序相同。
- **淨空**：工作室量的最近藍線建物 `w288137161` `0.30 m`、`w181978557`（新大阪阪急ビル）`0.35 m`，468 棟 `0` 重疊。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-shin-osaka
python3 -I tools/layout-overview/render.py docs/art/jp-station-shin-osaka-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
