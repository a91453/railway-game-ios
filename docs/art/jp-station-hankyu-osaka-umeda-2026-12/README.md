# 阪急大阪梅田駅站上京阪神地圖地面（決策 1284，2026-12-10）

模型：工作室 `jp-station-hankyu-osaka-umeda-2026-12/revision-1`（私有素材庫）。總覽圖的遊戲狀態：先收購 `hankyu:HK`（阪急京都本線）再收 `osakametro:M`、`jrwest:A`。

- `before-after.jpg`：上排左起為接回前（京阪神 `heights.dat` 地形＋收購後的遊戲軌道與月台，西南斜角 `225°, 35°`）、接回後西南斜角（`225°, 35°`）、接回後東北斜角（`45°, 35°`）；下排為東南低角度（`135°, 18°`）、西北低角度（`315°, 18°`）、近俯視（`270°, 85°`）。用 `tools/layout-overview/render.py` 在 Linux 上平塗出圖（JPEG 85），**不是遊戲的 Metal 畫面**，不含周邊底圖建物與道路。
- `osm-overlay-check.jpg`：工作室交件的正射疊圖原檔（素材庫 commit `e0b69aa5`），紅線 OSM 站體、藍線周邊避讓建物、軌線。

## 實測（VERIFIED，Linux Swift 6.4.3，`Map3DKansaiStationsTests`）

- **定位**：工作室原點（PLATEAU `bldg_8e4695fb`）`34.7052300, 135.4983945`，`--turn 0`，不加 `--centre`。
- **軌高與地面**：`railHeight: 9.0`（模型 3F 月台層軌面）、`suppressesPlatforms: .all`（模型自帶九股月台），不設台基（站下地面 `0.0 m` 全平）。先買阪急時遊戲把大阪梅田的月台鋪在世界 `5.73 m`（畫出 `6.58 m`），9.0 m 的模型軌面壓到 `6.58 m`，切掉 `2.02%`，`0 m` 埋地，遊戲月台全收。先買 JR 再買阪急時，遊戲把阪急月台鋪在地面（`0.87 m`），低於 9.0 m 的一半，站房照地面立、不壓，遊戲月台留著，切掉 `0.25%`。
- **淨空**：離大阪駅站房 `79.16 m`；工作室量的最近藍線建物 `w540687232` `4.75 m`，631 棟 `0` 重疊；阪急 148 條＋JR 高架 25 條軌 `0` 侵入。

本機重畫（需 Swift 6.4）：

```sh
swift build --build-tests
KANSAI_STATIONS_GROUND_DIR=/tmp/kansai-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKansaiStationsOnTheirGround
G=/tmp/kansai-ground/jp-station-hankyu-osaka-umeda
python3 -I tools/layout-overview/render.py docs/art/jp-station-hankyu-osaka-umeda-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 $G-after@135,18 $G-after@315,18 $G-after@270,85
```
