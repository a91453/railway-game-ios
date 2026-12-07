# 宮崎駅 (`jp-station-miyazaki`)

九州地圖（`fukuoka`）JR 九州日豐本線（`jrkyushu:NS`）宮崎縣廳全高架雙島四線大站地標。由於宮崎市尚無 Project PLATEAU 資料，本模型依 OpenStreetMap 輪廓、高架軌線與現址實景照片原創建模。

- 高架站體：1993 年高架立面（白色鏤空鋼格柵、四座藍灰拱門框與紅磚飾邊、金色波浪帶、1F 騎樓廊道）、兩座高架島式月台與 V 字蝶形雨棚
- 西口站城：西廣場大雨棚與西南側 10 層階梯狀圓角商業大樓（高 `44.20 m`），屋頂附鐵道神社與鳥居

![宮崎駅整合前後對照](before-after.jpg)

![宮崎駅 OSM 疊圖檢驗](osm-overlay-check.jpg)

## 遊戲登錄與實測規格

- `id`: `jp-station-miyazaki` (`map: "fukuoka"`)
- 型別：`Map3DMiyazakiStation`
- 登錄座標：`(31.9155242, 131.4315605)`（原點 `31.916115, 131.431826` 經 `glb_to_swift.py --turn 0 --centre` 置中修正 `-25.09 m` 東、`-65.77 m` 北）
- 外框：`134.77 × 213.95 × 44.20 m`
- 面數：近景 `4,304` 三角面（`46,080 B` 靜態）、遠景 `1,964` 三角面（`45.6%`，`20,904 B` 靜態）；合計 GPU 網格 `676,944 B`
- 夜光垂直接窗材質索引：`glass: [12]`（`Map3DPalette.paneSky`，法線垂直 `|n.z| = 0.000`）
- 站體整合：`Map3DStationLandmark(railHeight: 9.5, suppressesPlatforms: .all)`
- 實測放置（`Map3DStationLandmarksTests/testMiyazakiStandsOverTheNippoLine`）：
  - `ground = 5.93 m`（`LayoutOverviewDumpTests` 整地後 `5.97 m`、`levelledFoot = [5.98..6.00]`、`sunk = 0.03 m`）、`drawn rails = 16.85 m`（`rails = (model: 9.5, drawn: 10.92)` 對齊高架橋面）
  - 軌道淨空裁切：`intrusion = 1,653.34 m² (2.24%)`（`≤ 15%` 上限），裁切後 `nearCut = 0.0002 m²`、`farCut = 0.0002 m²`
  - 通用月台抑制：`宮崎` snapshot `[elevated × 2]` → `laid = []`，`platformLines` 街道排除留存，無通用站房重疊

## 授權出典

- 平面輪廓與鐵路參考：© OpenStreetMap contributors（ODbL 1.0）
- 本模型係依輪廓與公開現地實景照原創製作，未使用 Project PLATEAU 或外部第三方 3D 模型
