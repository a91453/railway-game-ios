# 大分駅 (`jp-station-oita`)

九州地圖（`fukuoka`）JR 九州日豐本線（`jrkyushu:NP`、`jrkyushu:NS`）與豐肥本線（`jrkyushu:HH`）三線全高架交會總站地標。由於大分市尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓與實景照片原創建模。

- 高架站體：四座高架島式月台與銀灰平坡雨棚、北口府內中央口大挑簷與木紋簷裡、南側弧形步廊雨棚與商店群
- 複合站城：8 層商業裙樓、屋頂庭園綠地／鐵道神社／灰色鳥居，及東側 21 層飯店高塔（高 `89.00 m`）

![大分駅整合前後對照](before-after.jpg)

![大分駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-oita` (`map: "fukuoka"`)
- 型別：`Map3DOitaStation`
- 登錄座標：`(33.2328887, 131.6063229)`（原點 `33.2328, 131.6064` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `-7.21 m` 東、`+9.92 m` 北）
- 外框：`302.40 × 211.19 × 89.00 m`
- 面數：近景 `4,388` 三角面（`46,596 B` 靜態）、遠景 `2,074` 三角面（`47.3%`，`21,884 B` 靜態）；合計 GPU 網格 `697,896 B`
- 夜光垂直接窗材質索引：`glass: [17]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all)`
- 實測放置（`Map3DStationLandmarksTests/testOitaStandsOverTheNippoAndHohiLines`）：
  - `ground = 4.34 m`（`LayoutOverviewDumpTests` 整地後 `4.52 m`）、`drawn rails = 16.30 m`（`rails = (model: 9.5, drawn: 11.96)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 9,223.71 m² (4.01%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0019 m²`、`farCut = 0.0016 m²`
  - 通用月台抑制：三線交會 `大分` snapshot `[elevated × 10]` → `laid = []`，`platformLines` 街道排除留存，無通用站房重疊

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
