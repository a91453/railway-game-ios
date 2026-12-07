# 長崎駅 (`jp-station-nagasaki`)

九州地圖（`fukuoka`）西九州新幹線（`kyushushinkansen:NK`）高架海港終點總站地標。僅建模 2020–2023 西遷全高架新站；因長崎市尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓與實景照片原創建模。

- 高架站區：雙層白色張力膜白帆大屋頂（新幹線側最高 `24.62 m`、在來線側 `21.37 m`）、鋼拱桁架、四座高架島式月台、南端海港側玻璃月牙端牆與暖石橋墩木條簷裡
- 東口新站：13 層商業與飯店複合大樓、屋頂綠化露台與站前雨棚

![長崎駅整合前後對照](before-after.jpg)

![長崎駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-nagasaki` (`map: "fukuoka"`)
- 型別：`Map3DNagasakiStation`
- 登錄座標：`(32.7523798, 129.8696599)`（原點 `32.7523, 129.8691` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `+52.36 m` 東、`+8.87 m` 北）
- 外框：`219.14 × 255.04 × 60.00 m`
- 面數：近景 `5,384` 三角面（`57,012 B` 靜態）、遠景 `2,100` 三角面（`39.0%`，`22,468 B` 靜態）；合計 GPU 網格 `808,272 B`
- 夜光垂直接窗材質索引：`glass: [14]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all)`
- 實測放置（`Map3DStationLandmarksTests/testNagasakiStandsOverTheShinkansenAndTram`）：
  - `ground = 2.25 m`、`drawn rails = 13.85 m`（`rails = (model: 9.5, drawn: 11.60)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 7,914.18 m² (2.20%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0009 m²`、`farCut = 0.0007 m²`
  - 通用月台抑制與市電驗證：`長崎` snapshot `[elevated × 4]` → `laid = []`；鄰近 `長崎站前` 長崎電氣軌道停靠站（`covers = false`）5 座地面市電月台全數完整保留

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
