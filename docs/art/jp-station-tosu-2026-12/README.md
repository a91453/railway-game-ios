# 鳥栖駅 (`jp-station-tosu`)

九州地圖（`fukuoka`）JR 九州鳥栖駅（`jrkyushu:RK` 海鷗接力號）地標，於 Project PLATEAU 2025 鳥栖市官方 LOD2 六棟 3D 都市模型輪廓與高程上衍生製作。

- 主站體：1903 明治木造寄棟石板瓦屋頂本屋、西向三角山牆主玄關、白色磚砌煙囪、冷調藍灰鑲板外牆、白色飾條與西口深棕鋼構前雨棚
- 月台：三座弧線建築化地面月台（深灰柏油鋪面＋淡黃警戒邊線＋雙排米白舊鋼軌細柱＋淺灰米雙坡雨棚與地下道頂棚）

![鳥栖駅整合前後對照](before-after.jpg)

![鳥栖駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-tosu` (`map: "fukuoka"`)
- 型別：`Map3DTosuStation`
- 登錄座標：`(33.3738297, 130.5196440)`（PLATEAU 2025 官方底稿原點，以 `glb_to_swift.py --turn 0` 原方位無偏移轉碼）
- 外框：`124.32 × 210.70 × 10.21 m`
- 面數：近景 `3,720` 三角面（`40,492 B` 靜態）、遠景 `1,032` 三角面（`27.7%`，`11,128 B` 靜態）；合計 GPU 網格 `513,216 B`
- 夜光垂直接窗材質索引：`glass: [10]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: nil, suppressesPlatforms: .all)` + `plinth: Map3DPalette.concrete`
- 實測放置（`Map3DStationLandmarksTests/testTosuStandsOverTheRelayKamome`）：
  - `footGround = [16.0..17.0] m`；採 `footConnectedParts()` 依連通構件分別鋪設混凝土台基後坐落 `ground = 17.0 m`（`sunk = 0.0 m`，避免 1903 本屋陷地 `1.0 m` 亦不橫跨股道鋪設三角混凝土坪）
  - 軌道淨空裁切：`intrusion = 1,452.83 m² (3.82%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0004 m²`、`farCut = 0.0005 m²`
  - 通用月台抑制：snapshot `[surface × 2]` → `laid = []`，`platformLines` 街道排除留存，無通用站房重疊

## 授權出典

- 3D 建築形狀：`3D都市モデル（Project PLATEAU）鳥栖市（2025）（国土交通省／鳥栖市）（https://www.geospatial.jp/ckan/dataset/plateau-41203-tosu-shi-2025）を加工して作成`（PDL 1.0，<https://www.mlit.go.jp/plateau/site-policy/>）
- 平面輪廓、周邊建物與鐵路中心線：© OpenStreetMap contributors（ODbL 1.0）
