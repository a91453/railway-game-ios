# 佐賀駅 (`jp-station-saga`)

九州地圖（`fukuoka`）JR 九州長崎本線（`jrkyushu:RK` 接力海鷗號）佐賀縣廳全高架雙島四線大站地標。由於佐賀市（`41201`）尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓、高架軌線與現址實景照片原創建模。

- 高架站體：連續高架混凝土邊梁、煙燻玻璃隔音帷幕、兩座高架島式月台與 V 字蝶形雨棚（最高 `16.90 m`）
- 地面站區：高架下 1F 商業廊道、南口三角木格柵大棚與北／南／東南出入口雨棚

![佐賀駅整合前後對照](before-after.jpg)

![佐賀駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-saga` (`map: "fukuoka"`)
- 型別：`Map3DSagaStation`
- 登錄座標：`(33.2641731, 130.2974306)`（原點 `33.264177, 130.297381` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `+4.62 m` 東、`-0.43 m` 北）
- 外框：`333.70 × 99.62 × 16.90 m`
- 面數：近景 `4,572` 三角面（`49,048 B` 靜態）、遠景 `1,432` 三角面（`31.3%`，`15,320 B` 靜態）；合計 GPU 網格 `648,432 B`
- 夜光垂直接窗材質索引：`glass: [13]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all)`
- 實測放置（`Map3DStationLandmarksTests/testSagaStandsOverTheRelayKamome`）：
  - `ground = 4.00 m`（`levelledFoot = [4.0..4.0]`、`sunk = 0.0 m`）、`drawn rails = 14.85 m`（`rails = (model: 9.5, drawn: 10.85)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 2,654.90 m² (3.09%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0008 m²`、`farCut = 0.0002 m²`
  - 通用月台抑制：`佐賀` snapshot `[elevated × 2]` → `laid = []`，`platformLines` 街道排除留存，無通用站房重疊

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
