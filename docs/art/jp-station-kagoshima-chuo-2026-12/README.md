# 鹿兒島中央駅 (`jp-station-kagoshima-chuo`)

九州地圖（`fukuoka`）九州新幹線（`kyushushinkansen:KS`）南端總站與鹿兒島市電（`kagoshimatram:1/2`）轉乘樞紐地標。由於鹿児島市尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓與實景照片原創建模。

- 高架站體：3F 東西向高架新幹線雙島月台與銀灰弧形大屋頂、2F 跨線大廳
- 商業與廣場：東口商業大樓與屋頂 `91 m` 紅色摩天輪、紅磚基座別館、西口飯店塔與東西口廣場歩廊雨棚

![鹿兒島中央駅整合前後對照](before-after.jpg)

![鹿兒島中央駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-kagoshima-chuo` (`map: "fukuoka"`)
- 型別：`Map3DKagoshimaChuoStation`
- 登錄座標：`(31.5841424, 130.5417289)`（原點 `31.5840, 130.5420` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `-25.35 m` 東、`+15.63 m` 北）
- 外框：`355.16 × 244.70 × 91.00 m`
- 面數：近景 `4,574` 三角面（`48,696 B` 靜態）、遠景 `2,226` 三角面（`48.7%`，`23,692 B` 靜態）；合計 GPU 網格 `734,400 B`
- 夜光垂直接窗材質索引：`glass: [13]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 12.0, suppressesPlatforms: .elevated)`
- 實測放置（`Map3DStationLandmarksTests/testKagoshimaChuoStandsOverTheShinkansenAndTram`）：
  - `ground = 5.0 m`、`drawn rails = 33.85 m`（`rails = (model: 12.0, drawn: 28.85)` 延展貼合高架橋面）
  - 軌道淨空裁切：`intrusion = 9,687.64 m² (4.55%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0013 m²`、`farCut = 0.0006 m²`
  - 通用月台抑制與市電驗證：`鹿兒島中央` 高架通用月台 snapshot `[elevated × 4]` → `laid = []`；東口外 `鹿兒島中央站前` 市電停靠站未受覆蓋（`covers = false`），2 座地面市電月台完整保留，東口市電軌道暢通

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
