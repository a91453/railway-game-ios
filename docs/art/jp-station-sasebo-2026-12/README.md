# 佐世保駅 (`jp-station-sasebo`)

九州地圖（`fukuoka`）長崎縣佐世保市 JR 九州佐世保線・松浦鉄道西九州線高架終點總站地標，於日本國土交通省 Project PLATEAU 2022 佐世保市官方 LOD2 三棟 3D 都市模型輪廓與高程上衍生製作。

- 東西門廊與中央站廳：東口粉赭石材三連高拱門廊與紅磚拱頂石（頂高 `18.89 m`）、中央三連白膜筒拱站廳（`14.70–17.19 m`）、東兩翼弧頂拱肋開間與 1F 商業騎樓、西口（みなと口）三連拱石材立面與半圓氣窗（`14.67 m`）、西兩翼 1F 實牆與高架防風玻璃屏
- 高架月台與雨棚：三座 JR 島式高架月台（月台面 `8.08 m`、雨棚頂 `13.94 m`、淨高 `5.48 m`）與西北側松浦鉄道低階島式月台（月台面 `8.05 m`、雨棚頂 `12.04 m`、淨高 `3.75 m`），搭配跨軌銀灰弧形鋼桁拉桿梁，全站零烤入鋼軌與架空線（軌面 `7.00 m`）；配合佐世保港岸 `1.00 m` 坡地（`3.00..4.00 m`）採用多連通混凝土台基（`plinth: Map3DPalette.concrete`），1F 立於高側無埋土，低側港岸橋墩順坡下收混凝土基座

![佐世保駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-sasebo` (`map: "fukuoka"`)
- 型別：`Map3DSaseboStation`
- 登錄座標：`(33.1640068, 129.7258043)`（PLATEAU 2022 官方底稿原點，以 `glb_to_swift.py --turn 0` 原方位無偏移轉碼）
- 外框：`175.86 × 152.62 × 18.89 m`
- 面數與鎖檔（`tools/landmarks/locks/jp-station-sasebo.json`）：
  - 近景 `jp-station-sasebo`：`2,677` 頂點、`4,430` 三角面（`47,076 B` 靜態，FNV-1a `0334d9580da43e08`）
  - 遠景 `jp-station-sasebo-far`：`1,106` 頂點、`1,780` 三角面（`40.18%`，`19,100 B` 靜態，FNV-1a `ca8e126e2875c212`）
  - 合計 GPU 網格：`670,680 B`
- 色票與夜光垂直接窗：15 槽位全用既有 `Map3DPalette`（0 自訂色）；`glass: [14]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`、`Z_min ≥ 8.14 m`）
- 站體整合：`Map3DStationLandmark(railHeight: 7.0, suppressesPlatforms: .all)` + `plinth: Map3DPalette.concrete`
- 實測放置（`Map3DStationLandmarksTests/testSaseboStandsOnNagasakiGroundAndCreditsPlateau`）：
  - 實地景觀立置（長崎開局 `start: 3` 擴地）：`ground = 3.98 m`（`footGround = [3.00..4.00] m`、`sunk = 0.014 m`、`plinths = 34`；未加台基前因港岸 1.00 m 坡度會下陷 `0.995 m`）
  - 玩家鋪設高架軌與車站（沿 JR 佐世保線 `w1323398725`）：`ground = 4.00 m`（`sunk = -0.013 m`、`plinths = 34`）、`drawn rails = 13.83 m`（`rails = (model: 7.0, drawn: 9.84)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 446.18 m² (0.61%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0001 m²`、`farCut = 0.00004 m²`
  - 通用月台抑制：`佐世保` snapshot `[elevated]` → `laid = []`，`platformLines` 街道排除留存，無通用站房與雨棚重疊

## 授權出典

- 3D 建築形狀：`3D都市モデル（Project PLATEAU）佐世保市（2022）（国土交通省／佐世保市）（https://www.geospatial.jp/ckan/dataset/plateau-42202-sasebo-shi-2022）を加工して作成`（PDL 1.0，<https://www.mlit.go.jp/plateau/site-policy/>）
- 平面輪廓、周邊建物與鐵路中心線：© OpenStreetMap contributors（ODbL 1.0）
