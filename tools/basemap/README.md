# 台灣的 OSM 底圖（決策 151）

實景地圖的 OpenStreetMap 底圖在台灣用遊戲自己的向量圖磚：`RailwayGameApp/Resources/BaseMap/taiwan.pmtiles`，和實景地圖的水域、分區、地點（`tools/real-world-population/`）讀同一份 osmtoday.com 的台灣整包檔，所以底圖畫的海、河、公園和遊戲的地形、分區是同一份 OSM；隨 App 打包，不用網路。樣式是遊戲自己的（`Sources/GamePresentation/BaseMapStyle.swift`），台灣以外照舊用 OpenFreeMap 的圖磚、套同一份樣式。App 把真實鐵道畫在標籤下面，並沿線放看不見的圖示讓標籤避開，地名沒有位置時移到旁邊（`text-variable-anchor`，決策 189）。

## 圖磚

`build_basemap.py` 用 pyosmium（BSD 2-Clause，作者同意的資料工具依賴，決策 93）讀整包檔，切成 zoom 0–14 的 Mapbox Vector Tiles，寫成 PMTiles v3。圖層照 OpenMapTiles schema 的一部分（圖層名、`class` 與欄位；CC BY 4.0，地圖上標「© OpenMapTiles」），所以同一份樣式也畫得了 OpenFreeMap 的圖磚：

| 圖層 | 內容 | 從哪個 zoom |
| --- | --- | --- |
| `water` | 海（台灣陸地外 2° 的框，海岸線的環是洞）、湖泊、水庫、河面、船塢；魚塭不是水（決策 96） | 海 0；湖依面積 6–13 |
| `waterway` | 河 8、運河 12、溪流 13；沒有排水溝 | 8 |
| `landcover` | 森林、草地與灌叢、濕地、沙灘、農地（`farmland`：農田、果園、葡萄園、魚塭、農舍、溫室、苗圃，和分區格網的農地同一組標籤，決策 96、393） | 依面積 7–12 |
| `park` | 國家公園 6、自然保留區、公園（依面積） | 6 |
| `boundary` | 縣市（admin_level 4）5、鄉鎮市區（7）10，`maritime` | 5 |
| `transportation` | 國道 5、快速道路 6、省道等主要道路 8、次要 9、三級 11、一般道路 13、服務道路 14（沒有停車場與車道）；匝道 9 起；`brunnel`；2 層以上的橋帶 OSM 的 `layer`（決策 391） | 5 |
| `transportation_name` | 路名與編號（多簡化四倍，只用來排字） | 10–14 |
| `place` | 直轄市與市 4、縣 7、鄉鎮 8、區 11、村里 12、聚落 13–14、島 | 4 |

沒有建物（遊戲畫自己的城市，決策 126）、土地使用（遊戲的分區）、興趣點與鐵道（遊戲畫真實鐵道），所以也沒有軍事設施的標示。

切法照 geojson-vt（ISC，Copyright (c) 2015, Mapbox）：每個圖形的點先排一次簡化的順序，再由上一層的圖磚切成四塊、留 64 單位的邊；移植成 Python。MVT 2.1 與 PMTiles v3 的編碼都用標準函式庫寫在同一個檔裡。zoom 7 以下各塊交給工作行程，四核心約 3.5 分鐘。

瘦身（決策 1005）：`build_basemap.py` 寫完後呼叫 `slim_tiles.basemap`，z13 不放 `minor` 道路（巷弄在 2D 晚一級出現）；z14 不動，因為 3D 地圖、道路格、公車路網讀它。已經做好的檔可以就地轉，範圍、中心、zoom 照舊：

```sh
python3 tools/basemap/slim_tiles.py basemap <底圖.pmtiles>
python3 tools/basemap/slim_tiles.py buildings <建物.pmtiles>   # footprints/2 → footprints/3
python3 tools/basemap/slim_tiles.py terrain <terrain.pmtiles>  # 拿掉 z10
```

## 字型

`fetch_glyphs.py` 下載 OpenFreeMap 的字型 glyph（OpenMapTiles 版的 Noto Sans，SIL Open Font License 1.1，授權條款在 `Resources/Licenses/NotoSans-OFL.txt`；參考庫 `Ci/reference_snapshot/external/openfreemap-tiles/fonts/` 的三個檔逐位元相同）。MapLibre Native 用裝置的字型畫中文、假名與諺文，不會要那些範圍；其他範圍裡，地名用到的拉丁字母、標點與符號是真的 glyph，其餘是空的檔：MapLibre 等不到某個範圍時，整塊圖磚的文字都不排，所以意料外的文字也要有檔可讀（空的檔只少那幾個字）。`build_basemap.py` 最後會列出地名用到哪些範圍。

## 山的陰影

`build_terrain.py` 把遊戲的地面高度（`Resources/RealWorld/taiwan_heights.dat`，決策 124）寫成 `Resources/BaseMap/taiwan_terrain.pmtiles`：Terrarium 編碼（高度 = 紅 × 256 + 綠 + 藍 ÷ 256 − 32768 公尺）的 512 像素 PNG，zoom 0–9（決策 1005 拿掉 z10：2D 拉到最近時由 z9 放大），只寫有陸地的圖磚。照 `Railway/` 網站的 `rail-3d/integration/map3d.js`（`raster-dem` 加 `hillshade`）。陰影和遊戲判斷路堤、隧道的高度是同一份資料。需要 numpy，約 1 分鐘；2026-10-10：115 塊、10.0 MB；2026-11-23（決策 943，內政部 DTM）：115 塊、9.73 MB。

## 重新產生

```sh
pip install osmium
curl -LO https://osmtoday.com/asia/taiwan.pbf
python3 tools/basemap/build_basemap.py taiwan.pbf RailwayGameApp/Resources/BaseMap/taiwan.pmtiles
python3 tools/basemap/fetch_glyphs.py RailwayGameApp/Resources/BaseMap/fonts
python3 tools/basemap/build_terrain.py RailwayGameApp/Resources/RealWorld/taiwan_heights.dat RailwayGameApp/Resources/BaseMap/taiwan_terrain.pmtiles
```

`build_basemap.py` 需要 `tools/real-world-population/build_water_grid.py`（海岸線接成環的方法）。換了圖層、`class` 或欄位時，同時改 `BaseMapStyle` 與 `BaseMapStyleTests`。

## 2026-10-10 的資料

osmtoday.com 2026-10-10 下載的台灣檔（OSM 資料到 2026-10-08；水域、分區與地點是 2026-10-06 的檔）：988,019 筆圖形，接起來是 815,812 筆；海岸線 704 個島（1 段被整包檔切斷、不算）。353,695 塊圖磚、12,340 種不同的內容（大部分是整塊的海），檔案 47.4 MB；字型 15 個有 glyph 的範圍與 179 個空的，1.19 MB。

## 2026-10-24 的資料（決策 393）

加了 `landcover` 的農地，重切：osmtoday.com 2026-10-24 下載的台灣檔（OSM 資料到 2026-10-21）：1,050,316 筆圖形，接起來是 878,285 筆；海岸線 708 個島（1 段被切斷、不算）。353,695 塊圖磚、12,342 種不同的內容，檔案 53.4 MB（多 6.0 MB），約 3.7 分鐘。

合法的多邊形與島名（決策 1252）：海是一個「方框＋陸地當洞」的多邊形，切進圖磚時每個環各自切到圖磚加邊的方框，海岸跨過圖磚邊的地方，洞就沿著外環走，不是合法的多邊形，MapLibre 會把這種海的洞丟掉、整塊填成海（香港的維多利亞港上出現方塊）。`build_basemap.py` 寫圖磚時（`mended`）把它改寫成它代表的合法多邊形：沿邊的線段去掉，剩下的各段順時針沿方框接起來；沒有任何洞的點落在方框上。島與小島的名字一個 OSM 物件只發一次，放在它最大的那一圈（之前每一圈各發一個，香港島的關係有 39 圈）。已經做好的檔可以就地修，不必重切；島名要給一份整包檔（不必是原來那一份，只取島名）：

```sh
python3 -I tools/basemap/mend_tiles.py --selftest
python3 -I tools/basemap/mend_tiles.py polygons <底圖.pmtiles>
python3 -I tools/basemap/mend_tiles.py islands <整包檔.pbf> <底圖.pmtiles>
python3 -I tools/basemap/mend_tiles.py check <底圖.pmtiles>   # 還有洞貼邊的多邊形數、z12 重複的島名
```

2026-12-09 只修了香港的下載包（`tools/hk-map/README.md`）。台灣與其他下載包的檔是決策 1252 之前切的，`check` 量到同一種多邊形（台灣 12,277 個、羅瓦涅米 11,171、九州八包 1,235–10,456），還沒修，也還沒量 MapLibre 畫錯幾塊；下次重切或用 `polygons` 就地修時一併處理。Android 用的 `sea_box.py`（決策 1117，把方框往外推）不受影響。

## 2026-10-24 的資料（決策 391 續）

`transportation` 的橋加了 OSM 的 `layer`：只有 2 以上的才寫（沒有 `layer` 或 1 都是一層，3D 地圖當 1；0 與負的也當 1），讓 3D 地圖的雙層、三層橋抬到 12 m、18 m（`Map3DBaseMap.bridgeLevel(_:)`，最多 5 層）。同一份 osmtoday.com 2026-10-24 的檔（OSM 資料到 2026-10-21）：台灣的公路橋 43,282 條 way，`layer` 1 有 31,601、沒寫 9,373、2 有 1,643、3 有 460、4 有 88、5 有 14、9 有 1。接起來是 878,838 筆（多 553 筆：層數不同的橋不再接在一起）；353,695 塊圖磚、12,342 種不同的內容，檔案 53,486,595 位元組（多 53 KB），約 5.2 分鐘。

## 2026-10-29 的資料（決策 474）

`transportation` 的路加了 `oneway`：OSM 的 `oneway=yes/true/1` 與沒寫 `oneway` 的圓環寫 1；`oneway=-1/reverse` 把線倒過來再寫 1，所以圖磚裡的單行道一律順著線的方向走；`oneway:bus` 或 `oneway:psv` 是 `no` 的（公車可以雙向）不寫。接線時單行道只接頭接尾，不會把兩段相反的接成一條。隧道本來就有 `brunnel=tunnel`，公車路網（`BusRoadNetwork`）現在讀它。osmtoday.com 2026-10-29 下載的台灣檔（OSM 資料到 2026-10-25）：1,050,430 筆圖形，接起來是 875,215 筆；海岸線 707 個島（1 段被切斷、不算）。353,695 塊圖磚、12,342 種不同的內容，檔案 53,567,155 位元組（多 81 KB），約 4 分鐘。

## 2026-11-29 的資料（換新的 OSM）

道路高度盤點（assets-2 `docs/audits/road-height-placement-2026-11-29/`）把水平偏移多半歸到程式規則與舊版底圖，所以把四張底圖都用 2026-11-29 的 OSM 重切、和遊戲裡的比（`compare_basemap.py`：沿 z14 的路每 3 m 標一格，新的格子周圍 3 × 3 格沒有舊的路算新增或移位超過約 3 m，反過來算消失）：

| 地圖 | 遊戲裡的 OSM | 新增 | 消失 | 合計占舊路 | 檔案大小 |
| --- | --- | ---: | ---: | ---: | --- |
| 台灣（App 內建） | 2026-10-25 | 221.9 km | 96.7 km | 0.25% | 51,448,490 → 51,494,596 B |
| 香港（下載包） | 2026-11-11 | 3.6 km | 10.5 km | 0.23%（消失的 6.7 km 快速道路在香港界外，整包檔的來源換了、界外切法不同；界內約 0.1%） | 7,072,817 → 7,254,916 B |
| 九州四包（下載包） | 2026-11-24 | 24.8 km | 5.3 km | 0.03% | 61,956,038 → 62,011,251 B（四包合計） |
| 羅瓦涅米（下載包） | 2026-11-14 | 0.2 km | 0.1 km | 0.01% | 5,476,664 → 5,346,008 B |

台灣舊路 128,615 km、新路 128,747 km；變最多的是彰化的台 76 線（芳苑草屯線，福興、埔鹽、新水交流道重畫，約 14 km）與臺中的東豐快速道路（石岡一帶，約 4 km）、臺南與高雄幾處重畫的街廓、約 600 km 的巷弄從 `minor` 改標 `service`（位置沒變）。海岸與水域在 z10 每塊圖磚的海面積差都不到 0.1%。鐵道與車站不在底圖裡（`tools/real-railways/`）；這段時間 OSM 的台灣鐵道有三批整條線改屬性（海岸線、淡水信義線、高鐵的營運者與速限等），線形沒變。作者 2026-11-29 決定四張都換（「全部換」），之後每月和 Overture 一起重切（`tools/overture-footprint-tiles/README.md` 的每月排程；2026-12-22 起是每月 28 日，並加入京阪神六包，做法在 `tools/kansai-map/README.md`「每月換新的 OSM」）。下載包照現行流程發：`pack.json` 的位元組已跟著改，玩家下次下載拿到新的。

這天 osmtoday.com 轉去的 geo2day.com 每個檔都是空的，Geofabrik 在雲端連不上，所以台灣從 OpenStreetMap US 的 SliceOSM 切（`taiwan_extract.py`，ODbL，資料到 2026-11-29T07:12:07Z）：要四個框（台灣與澎湖、烏坵、金門、馬祖），再照框裡的縣市界（加寬，金門只加 0.008°，廈門在 2 km 外）切掉大陸的海岸，和 osmtoday 的台灣檔一樣只有台灣。香港、九州、羅瓦涅米從 download.openstreetmap.fr 抓（香港的檔有一半在界外的 way 缺點，所以和 `guangdong` 併起來再照它的 `hong_kong.poly` 切）。

```sh
pip install osmium shapely
python3 -I tools/basemap/taiwan_extract.py slice /tmp/tw/slice.pbf        # 約 12 分鐘
python3 -I tools/basemap/taiwan_extract.py poly /tmp/tw/slice.pbf /tmp/tw/taiwan.poly
osmium extract -p /tmp/tw/taiwan.poly -s smart -o /tmp/tw/taiwan.pbf /tmp/tw/slice.pbf
python3 -I tools/basemap/build_basemap.py /tmp/tw/taiwan.pbf RailwayGameApp/Resources/BaseMap/taiwan.pmtiles   # 約 4 分鐘
python3 -I tools/basemap/compare_basemap.py <舊的.pmtiles> RailwayGameApp/Resources/BaseMap/taiwan.pmtiles
```

1,050,289 筆圖形，接起來是 876,167 筆；海岸線 668 圈（9 段是框裡大陸的海岸，切斷、不算）。353,695 塊圖磚、11,688 種不同的內容，瘦身後 51,494,596 位元組（多 46 KB），約 3.7 分鐘。`build_basemap.py` 用 `python3 -I` 跑時找不到旁邊的 `slim_tiles`，改成自己把資料夾加進路徑。

**限制**：整包檔只有台灣，所以金門、馬祖對岸（廈門、連江）的陸地畫成海，和水域格網（決策 105）一致；廈門的實景地圖用 OpenFreeMap 的圖磚（`BaseMapStyle.drawsTaiwan`）。
