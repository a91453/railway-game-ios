# 九州久留米駅站上九州地圖地面與高架軌道（決策 1197，2026-12-06）

- `before-after.jpg`：上排左起為接回前（九州 `heights.dat` 地形＋九州新幹線 `KS` 高架軌道、兩側岸式月台與預設藍色雨棚，無站房地標）、接回後西口水天宮口西南斜角（`225°, 35°`，可見紅磚半圓大拱門樓、藍綠曲面玻璃新幹線大拱與銀白高架外殼）、接回後東口まちなか口東南斜角（`45°, 35°`，可見紅磚大拱門樓、弧形鋼構玻璃雨棚、東南側暖木垂直格柵附屬站體與地面在來線開放式月台雨棚）；下排左起為南側高架洞口低角度（`100°, 16°`）、北側高架洞口低角度（`280°, 16°`）、近俯視（`90°, 82°`，確認站體軸向偏東 `100.4113°` 與九州新幹線高架軌道對齊且零預設藍色雨棚干擾）。
- `osm-overlay-check.jpg`：工作室 `revision-1` 原版正射疊圖（2.5 px/m 全域＋4.5 px/m 細部），黃框為 Project PLATEAU 久留米市 2020 官方 LOD2 單棟外框（`118.56 × 210.52 m`），紅線為 OSM 站體輪廓（`a775291164` `JR久留米駅`），藍線為周邊 528 棟避讓建物與 32 條遊戲（`KS`）＋OSM 鐵路中心線（含站點 `+` 十字記號）。

## 實測數字（DISPATCH-CHECKLIST §5 & §6）

- **定位與轉角**：原點採 Project PLATEAU 久留米市 2020 官方 LOD2 原點 `33.3205899, 130.5014194`，`--turn 0`（不加 `--centre`），模型外框 `118.52 × 210.53 × 23.37 m` 與 PLATEAU 底稿差僅 `ΔX -0.04 m / ΔY +0.01 m / ΔZ 0.00 m`。
- **地形、高架軌高（`railHeight: 11.5`）與台基檢核**：
  - `fukuoka` 地圖 `heights.dat` 於站體四角實測高程為 SW `10.44 m`、SE `11.41 m`、NW `13.00 m`、NE `13.08 m`，站心高程 `13.01 m`，站區 2 m 網格介於 `10.42–13.99 m`；`kyushushinkansen.json` 久留米站點（`33.320982, 130.501042`）地面高程 `13.00 m`，`rail_structures.json` 確認九州新幹線 `KS`（`way/318706575`）進站為高架橋（`kind = bridge`，`TrackRise.carriedHeight = 10 m`＋`railLift = 0.85 m`，繪製軌高約 `23.85 m`，高出西南最低角約 `13.41 m`）。
  - 依決策 1020 與 `Map3DKumamotoStation`／`Map3DTakeoOnsenStation` 高架站房規則設定 `station: Map3DStationLandmark(railHeight: 11.5)`（不設 `plinth`，因 `Map3DStationLandmarks` 僅在 `railHeight == nil` 時套用台基且 `Map3DLandmarkPlinthTests` 檢查設台基者 `foot == high`）：模型高架混凝土箱梁頂面 `9.90 m`、新幹線 11/12 號月台面 `11.20 m`（拉升對齊 `13.41 m` 軌高後位於軌面下 `0.35 m`，低於 `-0.30 m` 淨空下緣，相較 `railHeight: 10` 可避免 `4,429 m²` 箱梁與 `936 m²` 月台鋪面遭切除）、最低新幹線軌道屋頂 `21.20 m`（高於 `11.5 + 6.50 = 18.00 m` 列車淨空上緣 `+3.20 m`），拉升對齊遊戲繪製高架軌面後切除比例僅約 `0.49%`（遠低於 `15%` 上限）且裁切後零侵入。
- **OSM 周邊避讓實測**：距最近周邊藍線避讓建物為東口北側站前雨棚 `a2986915402` **`0.85 m`**（遠景 `1.32 m`），東口南側站前雨棚 `a2986915404` `2.30 m`、西北側 `a1656151254` `8.35 m`；與全部 528 棟藍線建物重疊面積 **`0.00 m²`**。
- **簡圖說明**：`before-after.jpg` 係於 2 核雲端容器以 `fukuoka/heights.dat` 地形、`KS` 雙線高架軌線與 `Map3DKurumeStationMesh` 經 `tools/layout-overview/render.py` 正交深度緩衝平塗加單向明暗產出（JPEG 85），**不是遊戲的 Metal 實機畫面**；不含周邊底圖建物與道路。

本機完整遊戲場景重畫指令（需具 Swift 編譯環境）：

```sh
KURUME_STATION_GROUND_DIR=/tmp/kurume-ground \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteKurumeStationOnItsGround
G=/tmp/kurume-ground/jp-station-kurume
uv run --with numpy --with pillow python3 tools/layout-overview/render.py \
  docs/art/jp-station-kurume-2026-12/before-after.jpg 3 \
  $G-before@225,35 $G-after@225,35 $G-after@45,35 \
  $G-after@100,16 $G-after@280,16 $G-after@90,82
```
