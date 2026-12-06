# 九州武雄温泉駅站上九州地圖地面與高架軌道（決策 1192，2026-12-06）

- `before-after.jpg`：上排左起為接回前（九州 `heights.dat` 地形＋西九州新幹線 `NK`／海鷗接力號 `RK` 高架軌道與預設藍色雨棚，無站房地標）、接回後南口御船山口 45°（`56°, 35°`，可見深褐炭灰斜傾大屋頂、暖木垂直格柵立面、白色 1F 入口大廳與落地高架橋墩）、接回後北口樓門口 45°（`236°, 35°`，可見紅磚 1F、古銅綠半圓拱門廊與 2F 深框玻璃幕牆）；下排左起為西南高架貫通低角度（`33°, 14°`）、東北延伸翼低角度（`213°, 14°`）、近俯視（`90°, 82°`，確認站體主軸偏東 `33.40°` 與高架軌道同向對齊且零預設藍色雨棚干擾）。
- `osm-overlay-check.jpg`：工作室 `revision-1` 原版正射疊圖（2.5 px/m 全域＋5.0 px/m 細部），黃框為 Project PLATEAU LOD2 四棟外框（`164.98 × 130.35 m`），紅線為 OSM 站體輪廓（`a908505574` 武雄温泉駅、`a908991656` 武雄温泉駅新幹線駅舎），藍線為周邊 311 棟避讓建物與 21 條遊戲＋OSM 鐵路中心線（含 `NK`/`RK` 站點 `+` 十字記號）。

## 實測數字（DISPATCH-CHECKLIST §5 & §6）

- **定位與轉角**：原點採 Project PLATEAU 武雄市 2022 官方 LOD2 原點 `33.1962508, 130.0230564`，`--turn 0`（不加 `--centre`），模型外框 `164.97 × 130.36 × 21.66 m` 與 PLATEAU 底稿差僅 `ΔX -0.01 m / ΔY +0.01 m / ΔZ 0.00 m`。
- **地形、高架軌高（`railHeight: 10`）與台基檢核**：
  - `fukuoka` 地圖 `heights.dat` 在站體腳底範圍（`z ≤ 0.50 m`）實測高程為 `10.62–12.63 m`（四角為 SW `10.51 m`、SE `11.00 m`、NE `12.12 m`、NW 站外山坡 `23.97 m`），站心高程 `11.44 m`；`rail_structures.json` 確認西九州新幹線（`NK`）與海鷗接力號（`RK`）於武雄溫泉均為高架橋（`kind = bridge`，`TrackRise.carriedHeight = 10 m`＋`railLift = 0.85 m`）。
  - 依決策 1020 與 `Map3DKumamotoStation` 同款高架站房規則設定 `station: Map3DStationLandmark(railHeight: 10)`（不設 `plinth`，因 `Map3DStationLandmarks` 僅在 `railHeight == nil` 時套用台基且 `Map3DLandmarkPlinthTests` 要求設台基者 `foot == high`）：模型橋面板 `8.40 m`、月台面 `9.60 m`（`< 10.0 - 0.30 = 9.70 m`）、最低軌道雨棚 `16.56 m`（`> 10.0 + 6.50 = 16.50 m`），拉升對齊遊戲繪製高架軌面後全 21 條鐵路走廊零侵入。
- **OSM 周邊避讓實測**：距最近周邊藍線避讓建物南側 `a2767577484` **`3.03 m`**（遠景 `8.16 m`），次近 `a2632798278` `11.84 m`、`a1968568940` `14.11 m`；與全部 311 棟藍線建物重疊面積 **`0.00 m²`**。
- **簡圖說明**：`before-after.jpg` 係於 2 核雲端容器以 `fukuoka/heights.dat` 地形、`NK`/`RK` 高架軌線與 `Map3DTakeoOnsenStationMesh` 經 `tools/layout-overview/render.py` 正交深度緩衝平塗加單向明暗產出（JPEG 85），**不是遊戲的 Metal 實機畫面**；不含周邊底圖建物與道路。

本機完整遊戲場景重畫指令（需具 Swift 編譯環境）：

```sh
TAKEO_ONSEN_STATION_GROUND_DIR=/tmp/takeo-onsen-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteTakeoOnsenStationOnItsGround
G=/tmp/takeo-onsen-ground/jp-station-takeo-onsen
uv run --with numpy --with pillow python3 tools/layout-overview/render.py \
  docs/art/jp-station-takeo-onsen-2026-12/before-after.jpg 3 \
  $G-before@56,35 $G-after@56,35 $G-after@236,35 \
  $G-after@33,14 $G-after@213,14 $G-after@90,82
```
