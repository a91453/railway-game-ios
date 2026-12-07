# 別府駅 (`jp-station-beppu`)

九州地圖（`fukuoka`）JR 九州日豐本線（`jrkyushu:NP`）別府溫泉門戶全高架雙島四線大站地標。由於別府市尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓、高架軌線與現址實景照片原創建模。

- 高架站體：高架下 1F 商業廊道（外斜深木色格柵帶與磚紅／開窗店面立面）、南側立體停車場附屬棟與外露樓梯間、兩座高架島式月台與人字形雨棚（脊高 `16.40 m`）
- 東西廣場：東口（海岸口）白色斜棚與紅磚廣場邊緣、西口（山手口）平雨棚；配合別府海岸東低西高坡地（`8.70..11.56 m`）採用多連通混凝土台基（`plinth: Map3DPalette.concrete`），1F 立於高側無埋土，低側順坡下收混凝土基座

![別府駅整合前後對照](before-after.jpg)

![別府駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-beppu` (`map: "fukuoka"`)
- 型別：`Map3DBeppuStation`
- 登錄座標：`(33.2797279, 131.5003701)`（原點 `33.280006, 131.500312` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `+5.41 m` 東、`-30.96 m` 北）
- 外框：`163.73 × 329.21 × 16.40 m`
- 面數：近景 `5,382` 三角面（`58,444 B` 靜態）、遠景 `1,862` 三角面（`34.6%`，`19,500 B` 靜態）；合計 GPU 網格 `782,352 B`
- 夜光垂直接窗材質索引：`glass: [11]`（`Map3DPalette.cityRoofs[1]`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all)` + `plinth: Map3DPalette.concrete`
- 實測放置（`Map3DStationLandmarksTests/testBeppuStandsOverTheNippoLine`）：
  - `ground = 11.56 m`（`footGround = [8.70..11.56]`、`sunk = 0.0 m`、`plinths = 121`）、`drawn rails = 21.48 m`（`rails = (model: 9.5, drawn: 9.92)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 336.34 m² (0.35%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0009 m²`、`farCut = 0.0008 m²`
  - 通用月台抑制：`別府` snapshot `[elevated × 2]` → `laid = []`，`platformLines` 街道排除留存，無通用站房重疊

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
