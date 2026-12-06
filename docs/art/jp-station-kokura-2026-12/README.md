# jp-station-kokura（小倉駅 / Kokura Station，2026-12）

九州地圖福岡包（`fukuoka`）北九州市小倉駅 3D 站體地標與專用大型車站高架通用月台板抑制機制（決策 1200）。

- **模型來源**：`a91453/railway-assets-private-2` `game-art-previews/docs/art/jp-station-kokura-2026-12/revision-1/`（`assets-2#1152`）
- **公開建物底稿與授權**：MLIT／北九州市 `3D都市モデル（Project PLATEAU）北九州市（2020）`（<https://www.geospatial.jp/ckan/dataset/plateau-40100-kitakyushu-shi-2020>，PDL 1.0，<https://www.mlit.go.jp/plateau/site-policy/>）
- **原地標原點與方位**：`(33.8869182, 130.8832203)`，`--turn 0`（沿真實 `-14.036°` 車站軸線）
- **尺寸**：`401.63 × 197.60 × 58.46 m`（`X=[-200.76, 200.87]`、`Y=[-98.82, 98.78]`、`Z=[0.00, 58.46]`）
- **網格與鎖檔（`tools/landmarks/locks/jp-station-kokura.json`）**：
  - 近景 `jp-station-kokura`：`3,307` 頂點、`5,450` 三角形、`57,996 B`（FNV-1a `906b1680668cc200`）
  - 遠景 `jp-station-kokura-far`：`1,504` 頂點、`2,392` 三角形、`25,772 B`（FNV-1a `707a16e0388d2528`）
  - 色票與玻璃：11 色全用既有 `Map3DPalette`（`cityConcreteWalls[4]`、`cityConcreteWalls[5]`、`roof`、`steel`、`cityRoofs[1].color`、`slateRoofTile`、`arcade`、`concrete`、`terrazzo`、`paneSky`、`water`），`glass: [9, 10]`（近景 `198`／遠景 `56` 垂直玻璃面，`max|glass.nz|=0.0000`）
- **月台抑制（`suppressesPlatforms: .elevated`）與軌面高程**：
  - 模型內建新幹線高架島式月台（`Z=13.25 m`）與北九州單軌島式月台／門洞（`Z=13.00 m`），在來線地面月台不建由遊戲繪製；因此設定 `Map3DStationLandmark(railHeight: 12.3, suppressesPlatforms: .elevated)`，僅抑制高架／橋樑（`sanyoshinkansen:SY`）通用月台板與對應雨棚／道具／站名牌，完整保留地面層（`jrkyushu:NP`）通用月台與兩側街道淨空（`platformLines`）及 `stationRoom` 淨空裁切。

## 檢視圖檔

1. [before-after.jpg](before-after.jpg)：由 `LayoutOverviewDumpTests/testWriteKokuraStationOnItsGround`（於小倉地塊先收購 `jrkyushu:NP`＋`jrkyushu:NS` 使在來線鋪於地面，再收購 `kyushushinkansen:KS`＋`sanyoshinkansen:SY`）對九州真實 `drawnGround` 輸出並以 `tools/layout-overview/render.py`（2 欄、4 組同視角 Before／After 對照：`220,25`、`315,22`、`180,14`、`90,82`）繪製。
   - 實測對位（含地面 `NP+NS`＋高架 `SY`＋真實路線 `realTrackLines`）：`ground = 2.0 m`、`rails = (model: 12.3, drawn: 13.2875)`（實繪高架軌面 `15.2875 m`）、`centre = (1.3955207, 0.0, -4.8085957)`、淨空裁切 `14,375.148 m²`（`4.523 % ≤ 15 %`、`nearCut = 0.00255 m²`、`farCut = 0.00183 m²`）；`snapshot` 含 `3` 面 `.surface`＋`4` 面 `.elevated`，抑制後 `laidPlatforms` 保留 `2` 面 `.surface` 通用月台。
   - After 視圖顯示高架通用月台板與雨棚已完整抑制，地面在來線月台與軌道於 2.0 m 地面穿過南口大廳下層，站體座落無下陷、無浮空、無穿刺。
2. [osm-overlay-check.jpg](osm-overlay-check.jpg)：Studio revision-1 產出之 OpenStreetMap 建物與 75 條遊戲／OSM 鐵路走廊平面疊圖驗證（對避讓建物 `1,189` 棟 0 重疊，最近距離 `0.14 m`）。
