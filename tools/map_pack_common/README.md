# 日本各地圖包共用的模組（決策 1839）

照都道府縣切包的地圖（`tools/kansai-map/`、`tools/tokyo-map/`）用同一套程式。每張地圖自己的資料夾只放設定、常數與命令列入口，不要再複製一份邏輯。這裡的檔不是命令列工具，由各地圖的工具 `import`。

| 模組 | 內容 | 需要 |
|---|---|---|
| `box_geometry.py` | 範圍框內外、線段裁切、GameCore 的座標單位 | 標準庫 |
| `game_portals.py` | 從 GameCore 的 Swift 讀 `RegionID` 與 `BorderPortalCatalog` | 標準庫 |
| `pack_config.py` | 讀 `<地區>_region.json`、`<地區>_packs.json`，兩份檔的檢查，找各包的資料夾 | 標準庫 |
| `pack_manifest.py` | `pack.json`：檔案、大小、來源、授權 | 標準庫 |
| `pack_checks.py` | 每包大小上限、檔案齊不齊、每一格土地歸哪一包 | 標準庫 |
| `gsi_tiles.py` | 國土地理院標高瓦片：列清單、下載、續傳 | 標準庫 |
| `street_levels.py` | 街道高度 `road_levels.dat` | 下載與試跑只用標準庫；建置要 `numpy`、`imagecodecs`、`scipy`、`mapbox_vector_tile` |
| `prefecture_borders.py` | 從 OpenStreetMap 量縣界、切瓦片用的形狀 | 量測要 `osmium`，切包另要 `shapely` |
| `ground_steps.py` | 地面的九個步驟，接 `tools/fukuoka-map/` 等既有工具 | 各步驟自己的需求 |

加一張新地圖：寫兩份 JSON，再照 `tools/tokyo-map/build_tokyo_ground.py` 與 `build_tokyo_road_levels.py` 填 `ground_steps.py`、`street_levels.py` 開頭表列的名稱。

改了這裡，兩張地圖的測試都要跑：

```sh
python3 -B -m unittest discover -s tools/kansai-map
python3 -B -m unittest discover -s tools/tokyo-map
```
