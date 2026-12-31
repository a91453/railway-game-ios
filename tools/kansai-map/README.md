# 京阪神的地圖資料（決策 1257、1262）

日本的第二張地圖 `jp-kansai`（決策 1245 的 `RegionID.jpKansai`）的資料管線，照 `tools/fukuoka-map/` 與 `tools/jp-gsi/` 的做法。決策 1257 做**首波五條線**的站線資料、門戶端點、府縣分包清單與它們的檢查（`docs/decisions/1257.md`）；決策 1262 把它們併成遊戲讀得懂的地圖包 `RailwayGameApp/Resources/MapPacks/kansai/`（鐵道的檔；地面的檔由 `build_kansai_ground.py` 產生），並在遊戲裡加上 `OverseasMap.kansai`。地圖在決策 1278 開放（`docs/decisions/1262.md`、`1278.md`，下面「可載入的地圖包」一節）。

首波五條線：

| 線 | 系統／線 | 站 | 量到的長度 | 真實長度 |
|---|---|---|---|---|
| 東海道・山陽新幹線（新神戶—新大阪—京都，暫存到米原） | `sanyoshinkansen` `SYK`、`tokaidoshinkansen` `TK` | 2 ＋ 3 | 32.61、106.96 km | 新神戶—新大阪 32.6、新大阪—京都 39.1 |
| JR 京都・神戶線（京都—神戶） | `jrwest` `A` | 33 | 75.80 km | 京都—大阪 42.8、大阪—三之宮 30.6 |
| JR 大阪環狀線 | `jrwest` `O` | 19 | 一圈 21.73 km | 21.7 |
| 大阪 Metro 御堂筋線（江坂—中百舌鳥） | `osakametro` `M` | 20 | 24.59 km | 24.5 |
| 阪急京都本線（大阪梅田—京都河原町） | `hankyu` `HK` | 28 | 47.59 km | 47.7 |

## 檔案

| 檔 | 內容 |
|---|---|
| `kansai_lines.json` | 規格：五條線的系統、線名、顏色、站（站號、N02 站名、日文、正體中文、英文）、軌距與最高速度、列車種別與停站、每小時班數與班距（每個數字附等級：`official` 業者的、`double` 兩個來源、`single` 一個來源、`estimate` 本專案估計）、車型與遊戲裡有沒有模型、來源網址 |
| `kansai_region.json` | 首期範圍（北 35.80、南 34.15、西 135.00、東 136.46）、三座門戶各接哪條線、決策 1245 §4 兩個邊界問題的定案、六個起點 |
| `kansai_packs.json` | 分包：大阪府是底包 `mappack-kansai`，京都、兵庫、奈良、滋賀、和歌山各一個按需下載包；每包在地圖裡的範圍、哪些檔照府縣切 |
| `staged/<系統>/` | `build_kansai_lines.py` 產生的五個檔，格式和九州的暫存線一樣：`<系統>.json`、`track_lines.geojson`、`track_stations.geojson`、`station_names.json`、`rail_structures.json`（隧道與高架） |
| `staged/portal_approaches.json` | 新幹線從端點站到門戶那一段軌道（新神戶—神戶隧道裡的 `portal-sanyo-kansai` 4.21 km；米原—縣界隧道裡的 `portal-tokaido-central` 14.32 km），和線本身分開放 |
| `staged/service_patterns.json` | 每個列車種別停哪些站（站號，照線的順序） |
| `staged/pack_header.json` | 將來 `pack.json` 的開頭幾欄：`id`、`system`、`extent`、`starts`、`parts`，加決策 1245 的 `borderPortals` 與 `connectedRegionIDs` |
| `kansai_sources.json` | 這一次讀了什麼（三個輸入檔的 sha256）、每條線量到什麼、對國土地理院中心線的量測、每個暫存檔的大小 |

| 工具 | 做什麼 | 需要 |
|---|---|---|
| `kansai_geometry.py` | 長度、方位、線上的位置、範圍 | 只用標準庫 |
| `kansai_contracts.py` | 所有檢查：規格三個檔彼此、對 GameCore 的 `RegionID` 與 `BorderPortalCatalog`（直接讀 `MultiRegionContracts.swift`）、對九州分包的檔案清單、暫存線對規格、門戶端點、停站、來源紀錄 | 只用標準庫 |
| `build_kansai_lines.py` | 從 N02 與 OpenStreetMap 產生 `staged/` 與 `kansai_sources.json` | pyosmium |
| `snap_kansai_to_gsi.py` | 量暫存線離國土地理院軌道中心線（`RailCL`）多遠；量測乾淨的系統移到中心線上 | 只用標準庫（讀 `tools/jp-gsi`） |
| `measure_kansai_prefectures.py` | 從 OpenStreetMap 的府縣界量每個分包的範圍與府縣廳所在市的位置，和兩個 JSON 對照；`--regions` 量遊戲判斷要不要下載分包的方框（`OverseasStartLand.partRegions`，決策 1266），和 Swift 檔對照 | pyosmium |

## 來源

| 檔案 | 從哪裡來 | 授權 |
|---|---|---|
| `N02-25_Station.geojson` | 国土数値情報 鉄道データ N02 2025 年版，`https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip`（取 `UTF-8/N02-25_Station.geojson`） | CC BY 4.0；署名「『国土数値情報（鉄道データ）』（国土交通省）を加工して作成」 |
| `kansai.pbf`、`chubu.pbf` | OpenStreetMap 近畿、中部地方，`https://osmtoday.com/asia/japan/kansai.pbf`（約 398 MB）與 `chubu.pbf`（約 584 MB；滋賀、岐阜縣界以東那一小段在中部），整包讀、不切 | ODbL 1.0，© OpenStreetMap 貢獻者 |
| 國土地理院最適化向量圖磚 | `https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles`，用 HTTP range 讀、存在 `--cache`；只有 `snap_kansai_to_gsi.py` 讀 | 国土地理院コンテンツ利用規約；署名「出典：国土地理院最適化ベクトルタイル」 |

- **車站與日文站名**：N02（月台那一段折線的中點），照業者與線名挑；每一站都要在 N02 找得到，找不到就停。
- **軌道、隧道、高架**：OpenStreetMap。新幹線讀線本身的關聯（不含側線與機廠）；JR、地鐵、阪急讀列車的關聯（列車實際走的那股軌道）。JR 京都・神戶線接兩個關聯（京都→大阪的普通、大阪→姬路的快速），因為普通電車在大阪以西的關聯在大阪沒有接上。站放在離 N02 的站 150 m 內的軌道節點上，取讓全線最短的那一個（`build_fukuoka_rail.py` 的規則）。
- **停站**：規格裡列的，或 OpenStreetMap 列車關聯的停車點（離站 400 m 內）；兩邊都有而不一樣就停下來。
- **正體中文站名**：本專案的（N02 站名換成正體字：神戸 → 神戶、桜 → 櫻、芦 → 蘆、摂 → 攝、総 → 總…）。
- **英文站名**：業者的羅馬字去掉長音符號；105 站都和 OpenStreetMap 的 `name:en` 對過，只有一處不同（新今宮，OSM 打成 `Shin-Imaimiya`）。
- **站號**：業者的（JR-A31…、JR-O01…、M11…、HK-01…）。新幹線沒有站號，山陽接著九州圖從博多數起（`SY18` 新神戶、`SY19` 新大阪），東海道從東京數起（`TK15` 米原、`TK16` 京都、`TK17` 新大阪）。
- **班距與首末班**：業者沒有開放的時刻表；每個數字的來源與等級寫在 `kansai_lines.json`，查不到的寫在該線的 `gaps`。站間秒數是從距離算的（`build_sanyo_shinkansen.py` 的算法），不是業者的時刻。

## 重做

```sh
mkdir -p /tmp/kansai-data/n02 && cd /tmp/kansai-data
curl -L -o N02.zip https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip && (cd n02 && unzip -o -q ../N02.zip)
curl -L -o kansai.pbf https://osmtoday.com/asia/japan/kansai.pbf
curl -L -o chubu.pbf https://osmtoday.com/asia/japan/chubu.pbf
pip install osmium

# 1. 站線、門戶端點、停站、分包開頭（約 30 秒）。檔名寫進 kansai_sources.json，所以在資料夾裡跑。
python3 -I <repo>/tools/kansai-map/build_kansai_lines.py n02/N02-25_GML/UTF-8/N02-25_Station.geojson kansai.pbf chubu.pbf
# 2. 分包範圍與起點是不是還和府縣界一樣（不一樣會印出來並回 1）。
python3 -I <repo>/tools/kansai-map/measure_kansai_prefectures.py kansai.pbf
python3 -I <repo>/tools/kansai-map/measure_kansai_prefectures.py kansai.pbf --regions   # 決策 1266，約 15 秒
# 3. 對國土地理院中心線：只量（什麼都不改；第一次要連線，約 4 分鐘）。
python3 -I <repo>/tools/kansai-map/snap_kansai_to_gsi.py --cache /tmp/optbv-cache --report-json /tmp/kansai-snap.json
# 4. 量測乾淨的系統移到中心線上，並把結果記進 kansai_sources.json（`--offline` 只讀快取）。
python3 -I <repo>/tools/kansai-map/snap_kansai_to_gsi.py --cache /tmp/optbv-cache --offline --apply
```

`kansai.pbf` 與 `chubu.pbf` 每天更新，重做出來的軌道節點可能差幾公分到幾公尺；這一次用的三個檔的 sha256 與 OSM 軌道最新一筆編輯的時間寫在 `kansai_sources.json`。同一份輸入重做兩次，產物逐位元組相同。

## 檢查

```sh
python3 -I tools/kansai-map/kansai_contracts.py          # 所有檔彼此一致；有問題每行一句、回 1
python3 -B -m unittest discover -s tools/kansai-map       # 離線測試，不連線
```

CI：`.github/workflows/kansai-map-tools.yml`，改到這個資料夾、`MultiRegionContracts.swift`、九州的 `pack.json` 或這裡讀的別的工具時跑。測試只讀這個 repo 的檔；`test_build_kansai_lines.py` 與 `test_measure_kansai_prefectures.py` 要 pyosmium，沒裝就跳過。`test_extract_kansai_runs.py` 從 `staged/` 重做包裡的鐵道檔，和遊戲包逐位元組比對；`test_build_kansai_ground.py` 只測步驟的安排與 `plan`，不跑下載（決策 1266）。

檢查的重點：

- **門戶連續**：每座首波門戶的那段軌道，端點離決策 1245 的座標 15 m 內（實測 0.0 與 4.0 m）、在門戶那裡的走向和門戶的方向角差 10° 內（79.5° 對 80°、95.0° 對 95°）、那裡是隧道、限速等於門戶的交接限速（275、285 km/h），另一頭正好接在線的端點站上。`BorderPortalCatalog` 的座標要是改了，這裡會紅。
- **範圍**：三座門戶都在範圍內至少 0.04°（約 3.6 公里以上），所有站與線都在範圍內。
- **分包**：照府縣切的檔和九州的分包一樣（`basemap.pmtiles`、`buildings.pmtiles`、`road_levels.dat`，決策 1229；`basemap.pmtiles` 第 0–8 級全在底包，決策 2186），資產包名 `mappack-<資料夾>`，每包一個自己的起點且起點在該府縣的範圍裡。
- **長度**：量到的長度和線自己的長度差 3% 內（實測都在 0.6% 內）。
- **環狀線**：站各列一次、線形頭尾同一點、`loop`／`loopLen`（高雄環狀輕軌的格式）；相鄰兩站至少 200 m。

## 對國土地理院中心線

`snap_kansai_to_gsi.py` 用 `tools/jp-gsi/snap_fukuoka_to_gsi.py` 的 `calibrate_system`。國土地理院把新幹線也標成 `JR`（`vt_rtcode`），地鐵是 `地下鉄`，阪急是 `JR以外`。

`--apply` 只移**量測乾淨**的系統：每個探測點都對得到中心線、移過去之後全線離中心線不超過 2 m、任何一點轉角不超過 15°、而且不是環狀線。這一次：

| 線 | 移之前（中位數／95%／最大） | 移之後 | 結果 |
|---|---|---|---|
| `SYK` | 2.24／4.47／17.1 m | 0.09／0.52／0.92 m | **已移** |
| `TK` | 2.19／8.54／27.0 m | 0.10／0.54／1.07 m | **已移**，另補 34 座 OSM 沒標的橋 |
| `A` | 5.84／13.7／24.3 m | 0.04／0.33／22.9 m，一處轉 63° | 留在 OSM：2,758 個探測點有 4 個對不到；在加島、尼崎附近會在並行的幾股軌道之間跳 |
| `O` | 2.92／13.7／30.2 m | 0.04／0.35／0.50 m | 留在 OSM：環狀線，移的時候最後一站（新今宮）會被放到起點（天王寺）上 |
| `M` | 2.62／6.27／112 m | 0.03／0.22／112 m，一處轉 34° | 留在 OSM：4 個探測點對不到，有一段中心線缺了 |
| `HK` | 1.81／6.11／52.3 m | 0.06／0.34／52.3 m，一處轉 18° | 留在 OSM：2 個探測點對不到 |

留在 OSM 的四條線離中心線的中位數是 2 到 6 公尺，遊戲裡看不出來；要移得先處理上面寫的原因（`docs/decisions/1257.md` §7）。移過的系統，站間秒數照新的距離重算，門戶那一段的站端接到移過的站上，其餘仍是 OSM 的軌道。

## 可載入的地圖包（決策 1262）

```sh
python3 -I tools/kansai-map/extract_kansai_runs.py RailwayGameApp/Resources/MapPacks/kansai   # 鐵道的檔與 pack.json
python3 -I tools/kansai-map/build_kansai_ground.py all /tmp/kansai-data                        # 地面的檔（下載多、時間長）
python3 -I tools/kansai-map/kansai_contracts.py                                                # 規格、暫存線、地圖包一起檢查
```

`build_kansai_ground.py`、`build_kansai_road_levels.py`、`measure_kansai_prefectures.py` 與分包檢查的共用邏輯在 [tools/map_pack_common/](../map_pack_common/README.md)（決策 1839），東京圈用同一套。

| 工具 | 做什麼 | 需要 |
|---|---|---|
| `extract_kansai_runs.py` | 把 `staged/` 五個系統併成一個地圖包：各系統的 `<系統>.json` 原樣，`track_lines.geojson`、`track_stations.geojson`、`station_names.json`、`rail_structures.json` 照 `kansai_lines.json` 的順序接起來；每條線一天的班次 `<系統>_times.json`；收購用的 `metro_runs.json`（共用 `tools/real-timetables/extract_metro_runs.py`）；`pack.json` | 只用標準庫 |
| `build_kansai_ground.py` | 地面：底圖、建物、人口、水域、地形、高度、不可建地、機場（關西、伊丹、神戶；八尾無 IATA 碼僅入不可建地），照 `kansai_packs.json` 切成大阪府的底包與五個府縣包。共用 `tools/overseas-map/`、`tools/census-grid/`、`tools/fukuoka-map/` 的工具；`plan` 先印出要讀、要抓、要寫什麼。地名（`place_names.json`）與街道高度（`road_levels.dat`，`build_kansai_road_levels.py`，決策 1280）是另外的工具。**決策 1271 已首次完整實跑九步並交付 6 個府縣包** | `osmium`、`numpy`、`pillow`、`imagecodecs`、`shapely`、`osmium-tool`（`osmium` 指令） |
| `hanwa_overtake_diagram.py` | 試排（決策 2416）：阪和線與遙在天王寺—日根野共用一對軌道時，把超車排進時刻表的一天班次，並用另一套算法檢查。只寫 `hanwa_overtake_plan.json`，不寫地圖包，遊戲不讀 | 無 |

### 每月換新的 OSM（每月 28 日）

```sh
W=/tmp/kansai-$(date +%Y%m)     # 每月一個新資料夾；沿用舊的會讀到上個月的檔
pip install osmium numpy pillow imagecodecs shapely    # 另要 osmium-tool
python3 -I tools/kansai-map/build_kansai_ground.py refresh "$W"
python3 -I tools/asset-packs/verify_manifests.py       # 決策 1792：pack.json 要和磁碟一致
python3 -B -m unittest discover -s tools/kansai-map
```

- `refresh` 依序重做 `extract`、`basemap`、`buildings`、`land`、`split`、`check`。`all` 不能用在已經交付的包：它看到檔案都在，就全部略過。
- 不重做人口、高度、水域與街道高度：來源沒有每月更新，水岸的變動不到 0.1%。街道高度等道路大改時再做。
- osmtoday.com 給空檔時，把 `kansai.pbf`、`chubu.pbf` 自己放進 `$W`，加 `--osm-from "<來源網址>"`，出處才會記對。
- 中途失敗時，底包已經是整張地圖的檔：先 `git checkout -- 'RailwayGameApp/Resources/MapPacks/kansai*'` 再重跑。
- 一包長超過 10%，或檔案多超過 50 MB，先問作者。
- 建物只有 OSM，沒有 Overture 與 PLATEAU，所以 Overture 換版和這張地圖無關。

兩件和決策 1257 不同的事：

- **山陽新幹線這一段的線碼是 `SYK`，不是 `SY`。** `sanyoshinkansen` 這個系統在九州的地圖包裡已經有一條 `SY`（博多—新岩國）。兩張地圖同時讀進來時是同一個系統的兩條線，線碼要分開；遊戲把兩包的 `sanyoshinkansen.json` 與班次檔接成一份（`RealRailways.joinedLines`）。
- **JR 京都・神戶線畫成 `#2D9CDB`。** 業者給這兩條線的顏色就是 JR 西日本的藍 `#0072BC`，和山陽新幹線一樣，新大阪到神戶兩條線並排時分不出來。改用同一個藍色系裡較淺的一色（本專案自己定的，不是業者的顏色），和東海道新幹線的 `#0F4C9C` 也分得開。

第一版的班次（`extract_kansai_runs.py` 的 `SERVICE`）：

| 線 | 首末班 | 班距（尖峰／離峰） | 一天幾班 | 列車 |
|---|---|---|---|---|
| `SYK` 山陽新幹線 | 6:00–23:30 | 450／450 秒 | 282 | 4（暫不賣） |
| `TK` 東海道新幹線 | 6:00–23:30 | 327／327 秒 | 386 | 9（暫不賣） |
| `A` JR 京都・神戶線 | 5:00–24:00 | 450／450 秒 | 306 | 24 |
| `O` 大阪環狀線 | 5:00–24:00 | 225／300 秒 | 498 | （不在 `metro_runs.json`） |
| `M` 御堂筋線 | 5:00–24:00 | 270／480 秒 | 346 | 20 |
| `HK` 阪急京都本線 | 5:00–24:00 | 400／400 秒 | 344 | 22 |

- **每班車都是各站停車。** 新快速、快速、阪急特急在真實的複複線與待避線上超車；遊戲鋪的是複線，要先排出含待避的時刻表才能加。它們停哪些站留在 `staged/service_patterns.json`。
- **新幹線**：東海道的「希望號」只跑新大阪—京都、在京都折返（不停米原），「光號」「回聲號」一小時四班跑到米原。全天都是離峰數到的每小時 11 班（327 秒一班）；尖峰的 17 班要京都站真實的四股才折返得過來，遊戲現在給中間站最多三股，等這條線有自己的站股數表再加。山陽這一段跑新神戶—新大阪，和東海道在新大阪各自折返，直通留到之後。
- **大阪環狀線**在包裡（軌道、車站、一天的班次），但不在 `metro_runs.json`、也不賣：環狀線要和它旁邊的機廠一起買，森之宮的機廠在遊戲裡還沒有位置。
- 沒有任何一家業者公開時刻表，所以每個數字都是照 `kansai_lines.json` 記的班距估的，檔裡寫明 `estimated`。

**賣哪些線**：`metro_runs.json` 裡有排班的線才賣。現在是 JR 京都・神戶線、御堂筋線與阪急京都本線三條（`kansai_contracts.ON_SALE`，CI 檢查交進來的包就是這三條；御堂筋線是決策 1273 加的，新大阪照真實分成三層、梅田三個站不再併在一起之後）。兩條新幹線在包裡但先不賣：它們的車在新大阪直通，分開賣會變成兩條各自折返的線，要等能直通時一起上架（`extract_kansai_runs.HELD_BACK`）。

兩條新幹線的排班另外寫在 `held_runs.json`（不在地圖包裡，遊戲不讀）。`KansaiShinOsakaTests` 從這個檔把它們和賣的線一起買，檢查新大阪四條線三層都鋪得起來；`extract_kansai_runs.py` 每次都會重寫它，CI 檢查它和重做出來的一樣。

要自己試某個購買順序（含新幹線）：

```sh
KANSAI_ORDERS="sanyoshinkansen:SYK,jrwest:A;jrwest:A,osakametro:M" swift test --skip-build --filter KansaiRailwaysTests/testTheOrdersAsked
KANSAI_FLAT=1 KANSAI_ORDERS="hankyu:HK,osakametro:M" swift test --skip-build --filter KansaiRailwaysTests/testTheOrdersAsked   # 平地
```
