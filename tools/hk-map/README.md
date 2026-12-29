# 香港港鐵的地圖資料（決策 697）

把香港港鐵十條鐵路綫（機場快綫、東涌綫、屯馬綫、東鐵綫、荃灣綫、港島綫、觀塘綫、將軍澳綫、南港島綫、迪士尼綫；輕鐵不在內）做成一個自成一包的地圖包 `RailwayGameApp/Resources/MapPacks/hongkong/`：檔名與格式和台灣的真實鐵道一樣，`pack.json` 列出每個檔的大小與每一部分的來源。研究、來源與授權在 `docs/research/HK_MAP_2026-11-12.md`。

遊戲會讀這一包（`OverseasMaps.open` 有香港，決策 712 第三個 PR 起）；玩家要先開航（一座飛香港的機場一天有 500 人搭自己的列車）才能在選地圖畫面開這張地圖。

## 來源

| 檔案 | 從哪裡來 | 授權 |
|---|---|---|
| `hong_kong.pbf` | OpenStreetMap 香港整包，`https://osmtoday.com/asia/china/hong_kong.pbf`（約 44 MB） | ODbL 1.0，© OpenStreetMap 貢獻者 |
| `mtr_lines_and_stations.csv` | 港鐵開放資料「港鐵路綫及車站」，`https://opendata.mtr.com.hk/data/mtr_lines_and_stations.csv` | 「資料一線通」使用條款及條件；知識產權屬香港鐵路有限公司 |
| 下一班列車 | 港鐵開放資料「下一班列車」，`https://rt.data.gov.hk/v1/transport/mtr/getSchedule.php?line=<綫>&sta=<站>` | 同上 |

| `hkg_pop_2025_CN_1km_R2025A_UA_v1.tif` | WorldPop，香港 2025，constrained，30 角秒（約 1 公里）一格，R2025A v1（和台灣的 `taiwan_population.json` 同一個系列），`https://data.worldpop.org/GIS/Population/Global_2015_2030/R2025A/2025/HKG/v1/1km_ua/constrained/hkg_pop_2025_CN_1km_R2025A_UA_v1.tif`（12 KB） | CC BY 4.0，WorldPop |
| `Building_Outline_Public_v20261119_Building_converted.geojson` | 地政總署 Building（建物外形、`BaseHeight`／`TopHeight`），經 CSDI 提供，資料集 `landsd_rcd_1637211194312_35158`；下載的 zip `https://static.csdi.gov.hk/csdi-webpage/download/common/9152204b4c8736668f976ce622dae6278201d2ff7c495bc731d99dfbcdf9add9`（74,346,366 B，SHA-256 `54dc8013…5443`，資料版本 v20261119，2026-11-29 下載；之前是 v20261020，2026-11-13 下載；網址是內容雜湊，資料更新後要從 metadata 重新取） | CSDI 使用條款及免責聲明；知識產權屬香港特別行政區政府與地政總署（決策 729） |
| 土地利用網格（`build_hk_landcover.py`） | 規劃署「2025 年土地利用網格」（10 m，EPSG:2326），CSDI 資料集 `pland_rcd_1754559265139_25057`，經地圖服務 `https://portal.csdi.gov.hk/server/rest/services/common/pland_rcd_1754559265139_25057/MapServer` 取（2026-11-17）；四張圖的 SHA-256 與灰階對代碼的表在 `hk_sources.json` | DATA.GOV.HK 使用條款及條件；香港特別行政區政府規劃署（決策 835） |
| `Digital Terrain Model.tif` | 地政總署數碼地形模型（5 m，HK1980 方格網 EPSG:2326），經空間數據共享平台（CSDI）提供，資料集 `landsd_rcd_1638158088368_93806`；下載的 zip `https://static.csdi.gov.hk/csdi-webpage/download/common/e9a836d098a3a9ccf55a7f61f69a93e71923c722fb94ddf7b36be83a67b99140`（24,206,651 B，SHA-256 `6dbcdfb5…1af`，2026-11-13 下載；網址是內容雜湊，資料更新後要從 metadata 重新取） | CSDI 使用條款及免責聲明；知識產權屬香港特別行政區政府與地政總署（決策 726） |
| 行人天橋與高架行人道（`build_hk_footbridges.py`） | 地政總署「三維行人道路網」（3D Pedestrian Network，HK1980 方格網 EPSG:2326，每個頂點有主水平基準以上的實測高度），CSDI 資料集 `landsd_rcd_1637222018065_52265`，經 FeatureServer `https://portal.csdi.gov.hk/server/rest/services/common/landsd_rcd_1637222018065_52265/FeatureServer/0` 分頁取（和第 11 步同一個圖層）；DATA.GOV.HK 也有登錄 | CSDI 使用條款及免責聲明；知識產權屬香港特別行政區政府與地政總署（決策 1459） |
| 人造斜坡與擋土牆（`build_hk_slopes.py`） | 土木工程拓展署土力工程處「已登記的人造斜坡」（Registered Man-made Slopes，斜坡名冊，多邊形，EPSG:2326，沒有高程），CSDI 資料集 `cedd_rcd_1636517655915_91216`，經 FeatureServer `https://portal.csdi.gov.hk/server/rest/services/common/cedd_rcd_1636517655915_91216/FeatureServer/0` 分頁取；DATA.GOV.HK 的 `hk-cedd-csu-cedd-man-made-slopes` | 土力工程處資料使用條款（Terms and Conditions of Use of GEO Data）與 DATA.GOV.HK 使用條款及條件；知識產權屬香港特別行政區政府；只散布工具算出的簡化面，不散布原始記錄（決策 1459） |

四個來源這個環境都連得到，不用改網路設定（地形的 DTM 與 2026-11-13 的整包例外，見第 8 步）。OSM 用整包加 pyosmium（`pip install osmium`，BSD 2-Clause，決策 93），不問 Overpass。

每次建出來讀了什麼（檔案的 SHA-256、取樣的時段、每條綫用的 OSM 路線關係與公里數）寫在 `hk_sources.json`。

## 重做

```sh
mkdir -p /tmp/hk/osm /tmp/hk/mtr /tmp/hk/nexttrain
curl -L -o /tmp/hk/osm/hong_kong.pbf https://osmtoday.com/asia/china/hong_kong.pbf
curl -L -o /tmp/hk/mtr/mtr_lines_and_stations.csv https://opendata.mtr.com.hk/data/mtr_lines_and_stations.csv
pip install osmium

# 1. 取樣「下一班列車」：每 300 秒把每條綫每一站問一輪。
#    要涵蓋香港的尖峰（07:30–09:30 或 17:30–19:30）和離峰各至少一小時。
python3 -I tools/hk-map/sample_next_train.py /tmp/hk/mtr/mtr_lines_and_stations.csv /tmp/hk/nexttrain 48 300

# 2. 從取樣算出每條綫的站間行車時間、尖峰與離峰班距、頭班車。
python3 -I tools/hk-map/next_train_service.py /tmp/hk/osm/hong_kong.pbf \
  /tmp/hk/mtr/mtr_lines_and_stations.csv /tmp/hk/nexttrain tools/hk-map/service.json

# 3. 建地圖檔與時刻。
python3 -I tools/hk-map/build_hk_mtr.py /tmp/hk/osm/hong_kong.pbf \
  /tmp/hk/mtr/mtr_lines_and_stations.csv tools/hk-map/service.json RailwayGameApp/Resources/MapPacks/hongkong

#    機場快綫和東涌綫過青衣後共用一對軌道，第 3 步會把機場快綫放在東涌綫右邊那一股（決策 2406）。
#    只要在已經建好的地圖包上重做這件事（做過就不會再動）：
#      python3 -B tools/hk-map/hk_shared_corridor.py RailwayGameApp/Resources/MapPacks/hongkong
#    檢查：python3 -B -m unittest discover -s tools/hk-map

# 4. 把每條綫一天的車排成車組的班次（買下之後照這個跑）。
python3 -I tools/hk-map/extract_hk_runs.py RailwayGameApp/Resources/MapPacks/hongkong

# 5. 香港的人口（決策 712），並把地圖的範圍寫進 pack.json。
pip install tifffile imagecodecs numpy
mkdir -p /tmp/hk/pop
curl -L -o /tmp/hk/pop/hkg.tif https://data.worldpop.org/GIS/Population/Global_2015_2030/R2025A/2025/HKG/v1/1km_ua/constrained/hkg_pop_2025_CN_1km_R2025A_UA_v1.tif
python3 -I tools/hk-map/build_hk_ground.py /tmp/hk/pop/hkg.tif RailwayGameApp/Resources/MapPacks/hongkong

# 6. 香港的底圖（決策 712 續三），並更新 pack.json。
python3 -I tools/hk-map/build_hk_basemap.py /tmp/hk/osm/hong_kong.pbf RailwayGameApp/Resources/MapPacks/hongkong/basemap.pmtiles

swift build --build-tests -Xswiftc -warnings-as-errors
swift test --skip-build --filter "HongKongRailwaysTests|HongKongMapTests|HongKongBaseMapTests"

# 7. 香港的建物（決策 712 續四、決策 729），並更新 pack.json。
#    外形與高度：地政總署 Building 的 GeoJSON zip（約 74 MB，解開約 550 MB，只用 *_Building_converted.geojson）；
#    用途：osmtoday 的 asia/china/hong_kong.pbf（約 44 MB），pip install osmium。
#    雲端容器連 static.csdi.gov.hk 會 403，在作者的 Mac 上下載。
#    新版的網址從 metadata 取：curl -s https://portal.csdi.gov.hk/geoportal/rest/metadata/item/landsd_rcd_1637211194312_35158/xml，
#    GEOJSON 那一個 download/common/<雜湊>（2026-11-29 起雲端也連得到 static.csdi.gov.hk）。
curl -L -o /tmp/hk/hk_buildings.zip https://static.csdi.gov.hk/csdi-webpage/download/common/9152204b4c8736668f976ce622dae6278201d2ff7c495bc731d99dfbcdf9add9
unzip -d /tmp/hk/buildings /tmp/hk/hk_buildings.zip
python3 -I tools/hk-map/build_hk_buildings.py /tmp/hk/buildings/Building_Outline_Public_*_Building_converted.geojson \
  /tmp/hk/osm/hong_kong.pbf RailwayGameApp/Resources/MapPacks/hongkong

# 8. 香港的地形與水域（決策 726）：heights.dat、water.json、terrain.pmtiles，並更新 pack.json 與 hk_sources.json。
#    2026-11-13 雲端連 static.csdi.gov.hk 與 osmtoday.com 都 403，這兩個檔是在作者的 Mac 下載的。
pip install osmium tifffile imagecodecs numpy
curl -L -o /tmp/hk/hk_dtm.zip https://static.csdi.gov.hk/csdi-webpage/download/common/e9a836d098a3a9ccf55a7f61f69a93e71923c722fb94ddf7b36be83a67b99140
(cd /tmp/hk && unzip -o hk_dtm.zip)    # "Digital Terrain Model.tif"，解開 498 MB
python3 -I tools/hk-map/build_hk_ground_grids.py "/tmp/hk/Digital Terrain Model.tif" /tmp/hk/osm/hong_kong.pbf RailwayGameApp/Resources/MapPacks/hongkong
swift test --skip-build --filter "HongKongGroundTests|HongKongMapTests|HongKongRailwaysTests"

# 9. 香港機場的場面與不蓋區（決策 733）：airfields.json、no_build.json（台灣那兩支工具），並更新 pack.json。
python3 -I tools/airfields/build_airfields.py /tmp/hk/osm/hong_kong.pbf RailwayGameApp/Resources/MapPacks/hongkong/airfields.json
python3 -I tools/no-build-land/build_no_build.py /tmp/hk/osm/hong_kong.pbf RailwayGameApp/Resources/MapPacks/hongkong/no_build.json
swift test --skip-build --filter "HongKongAirportTests|HongKongRailwaysTests"

# 10. 香港的地表覆蓋（決策 835）：landcover.dat，並更新 pack.json 與 hk_sources.json。
#     規劃署 2025 年土地利用網格；下載連結在雲端 403，改從同一資料集的地圖服務取 10 m 的圖（約 1 分鐘）。
pip install numpy pillow osmium
python3 -I tools/hk-map/build_hk_landcover.py fetch /tmp/hk/landuse
python3 -I tools/hk-map/build_hk_landcover.py build /tmp/hk/landuse RailwayGameApp/Resources/MapPacks/hongkong
swift test --skip-build --filter "HongKongLandCoverTests|HongKongRailwaysTests"

# 11. 香港街道的實測高度（決策 1176、1218）：road_levels.dat，並更新 pack.json（build_hk_mtr.py 的 SOURCES 有它的來源）。
#     地政總署「三維行人道路網」（CSDI landsd_rcd_1637222018065_52265，經 FeatureServer 分頁取，約 100 MB）與第 8 步的 5 m DTM（補齊未涵蓋巷道）。
pip install numpy scipy mapbox-vector-tile tifffile imagecodecs
python3 -I tools/hk-map/build_hk_road_levels.py fetch /tmp/hk/ped
python3 -I tools/hk-map/build_hk_road_levels.py build /tmp/hk/ped --dtm "/tmp/hk/Digital Terrain Model.tif"
swift test --skip-build --filter "StreetLevelGridTests|HongKongRailwaysTests"

# 12. 香港的行人天橋、高架行人道與落地樓梯（決策 1459，Phase B4）：footbridges.dat 與統計。
#     地政總署「三維行人道路網」，只取天橋、室外行人路、樓梯／斜道／扶手電梯／升降機與路面設施（約 40 萬段，十來分鐘）；
#     只標準函式庫。決策 1463 起遊戲讀這個檔：輸出複製到 RailwayGameApp/Resources/MapPacks/hongkong/，
#     pack.json 的大小與來源照 build_hk_mtr.py 的 SOURCES 更新（第 13 步的 slopes.dat 也一樣）。
python3 -I tools/hk-map/build_hk_footbridges.py --fetch --save-geojson /tmp/hk/footbridges/ped.geojson \
  --out /tmp/hk/footbridges/footbridges.dat --json-report /tmp/hk/footbridges/report.json --check-hk
#     之後重做（或只做一區）讀存下來的 GeoJSON，不再連網：
python3 -I tools/hk-map/build_hk_footbridges.py --in-geojson /tmp/hk/footbridges/ped.geojson \
  --out /tmp/hk/footbridges/central.dat --bounds 833574,814654,836620,816652 --json-report /tmp/hk/footbridges/central.json

# 13. 香港的人造斜坡與擋土牆（決策 1459，Phase B5）：slopes.dat 與統計。
#     土力工程處斜坡名冊（約 61,500 筆，約 21 頁）；不抓地點、維修責任方、後果類別。
python3 -I tools/hk-map/build_hk_slopes.py --fetch --save-geojson /tmp/hk/slopes/slopes.geojson \
  --out /tmp/hk/slopes/slopes.dat --json-report /tmp/hk/slopes/report.json

# 兩支工具的離線測試（合成資料，不連網、不用 numpy）：
python3 -B -m unittest discover -s tools/hk-map -v
```

取樣的原始回應（幾十 MB）不進 repo；進 repo 的是算出來的 `service.json`。

## 每支工具做什麼

- `build_hk_buildings.py`（決策 729）：地政總署 Building 的建物外形與高度寫成 `buildings.pmtiles`（台灣 `footprints/2` 的格式）：Tower、Podium 全收，臨時與開放式構築物只收 30 m² 以上；樓層是 `TopHeight` 減底（自己的 `BaseHeight`，站在平台上的大樓取平台的底）÷ 3.2 m，`Storeys` 欄只拿來核對。用途取同一位置的 OpenStreetMap 建物；沒有高度的照有實測的建物分布估（構築物一層）。`LANDMARKS` 是之後由地標模型畫、這裡不畫的建物清單（現在是空的）。統計寫在 `hk_buildings.json`。

- **`build_hk_mtr.py`**：每條綫在 OSM 找一條路線關係（`route=subway|train`），它停的站要和港鐵 CSV 的站序（上行方向 `UT`；落馬洲與康城兩條支綫各自成一條，從上水、將軍澳起）一站一站相同；沿它的軌道從第一站走到最後一站，得到綫形、站位、每站的里程、橋與隧道。中英文站名取 OSM 的，逐站和 CSV 核對，對不上就停，不猜；只有「茘景」「茘枝角」照港鐵的寫法（`MTR_SPELLING`）。車站代號取 CSV。路綫色是 OSM 關係的 `colour`，和港鐵的標準色相同。時刻由 `service.json` 的班距與行車時間排出一整天雙向的車（`estimated: true`）：不是港鐵公布的時刻表（港鐵沒有公開）。
  寫出 `hkmtr.json`（營運資料）、`hkmtr_times.json`（時刻）、`track_lines.geojson`、`track_stations.geojson`、`station_names.json`、`rail_structures.json`、`pack.json`。
- **`sample_next_train.py`**：把每條綫每一站的「下一班列車」問一輪，原樣存成一輪一個 JSON。
- **`next_train_service.py`**：同一班車在相鄰兩站的預計到站時間相減，是那一段的行車加停站時間；取每一段所有樣本的中位數。只配開往兩站都列得出的目的地的車（終點站不列到站的車）；只收「A 站看得到的每一班車在 B 站都對得上」的差（15 秒內、至少兩班），幾個都對得上時取配到最多班的、再取最短而列車跑得到的（130 km/h）：開放資料只給整分鐘，班距平均時晚一個班距的差也對得上。班距是同一站開往終點的相鄰兩班的間隔，尖峰（07:30–09:30、17:30–19:30）與其餘時段各取中位數。頭班車取樣本裡 04:00 之後最早的一班；末班車樣本沒有涵蓋，寫 00:30（估計，檔案裡註明）。哪一段可用的樣本不到 5 個、或中位數不是列車的速度（低於 20 km/h 或高於 130），用這條綫的中位速度（整條綫都沒有時用全部綫的）除距離補，並在 `service.json` 寫 `runSamples: 0`。
- **`build_hk_ground.py`**（決策 712；決策 1008 起改用 `tools/census-grid/hongkong_census_grid.py` 的 2021 人口普查＋各區上班人數，這支留作備用）：把 WorldPop 的香港人口格網寫成 `population.json`，格式和台灣的 `taiwan_population.json` 一樣（`PopulationGrid` 讀），合計 7,396,724 人、277 段、12 KB；檢查每一格有人的地方都在地圖範圍內。地圖範圍是 `build_hk_mtr.py` 的 `EXTENT`（WorldPop 香港格網的外框，北 22.5584、南 22.15、西 113.8333、東 114.4417，約 62.6 × 45.5 公里），寫進 `pack.json` 的 `extent`；遊戲照它開香港的世界（`MapPack.extent()`、`OverseasGround`），不再是 16 公里見方。
- **`build_hk_basemap.py`**（決策 712 續三）：用台灣底圖的工具（`tools/basemap/build_basemap.py`，同樣的圖層與 zoom）把整包檔切成 `basemap.pmtiles`，2D 與 3D 地圖、土地的真實道路都讀它。香港的新界與九龍連著大陸，整包檔把大陸的海岸切斷：開口的海岸線頭尾相接、從北邊繞回去閉合，大陸那一側算陸地（檔頭有說明）。2026-11-13 下載的整包檔（SHA-256 `20b9e1fc…1e3310`，OSM 資料到 2026-11-11）：152,099 筆圖形，海岸線 911 圈（其中 2 條開口的線接成 1 圈）；45,296 塊圖磚、786 種不同的內容，7,072,817 位元組，約 30 秒；同一份輸入每次建出來逐位元相同。這一份整包檔比建港鐵那幾個檔時（`hk_sources.json`）新，那幾個檔沒有重建。決策 1252（2026-12-09）：打包的檔用 `tools/basemap/mend_tiles.py` 就地修（`polygons`，再 `islands` 配 osmtoday 2026-12-09 下載的整包檔，SHA-256 `f55767fd…739eaa8`，只取島名）：3,850 個有洞貼著圖磚邊的多邊形改成合法的多邊形（維多利亞港上的方塊海），310 個島與小島各一個名字（香港島原本 39 個）；45,296 → 43,541 塊圖磚（少的是面積為零的海，本來就畫不出東西），7,254,916 → 7,212,062 位元組。之後用這支工具重切就直接是修好的。
- **`build_hk_ground_grids.py`**（決策 726）：香港的地形與水域，格式和台灣的 `taiwan_heights.dat`、`taiwan_water.json`、`taiwan_terrain.pmtiles` 一樣（`HeightGrid`、`WaterGrid`、2D 地圖的山影讀）。格網是台灣那一種（1.875″，從 WorldPop 30″ 格的角起算（決策 1008 起寫死在 `WORLDPOP_GRID`，人口檔已改成 7.5″），蓋滿 `pack.json` 的範圍，816 × 1,200 格）。水域照 `build_water_grid.py` 的規則，海岸線照底圖那樣把大陸被切開的海岸繞北方閉合（深圳是陸地）。高度是地政總署 DTM 每格範圍內 5 m 樣本的平均：格子中心從 WGS 84 用地政總署的簡化位移（緯度 +5.5″、經度 −8.8″）轉 HK80，再用國際 1924 橢球的橫麥卡托轉成方格網，都自己寫（標準函式庫加 numpy）；水邊照決策 132 取水面，外海 0；DTM 沒有涵蓋的陸地（深圳）是 0。陡坡照決策 115 的規則。核對：大帽山附近最高 953 m（官方 957 m）；DTM 高於 1 m 的格子有 98.03% 在 OSM 的陸上（位移正負號反過來是 89%，不加位移 93%），低於 97% 就停。
- **`build_hk_landcover.py`**（決策 835）：規劃署「2025 年土地利用網格」（10 m）摺成決策 811 的八類（林地→森林、灌叢、草地、農地、魚塘與紅樹林→濕地、荒地與施工中→裸地、水塘與河溪→水、其餘建成用途→建成區），放在 `water.json` 的格子上（每格 6 × 6 點取最多、再 3 × 3 多數），寫成 `landcover.dat`（台灣 `taiwan_landcover.dat` 的格式）。下載連結 403，所以從資料集的地圖服務照 10 m 取圖，再用服務的 `identify` 把每種灰對回代碼；代碼 0、1、2 畫成同一個黑，從圖邊連得到的算海、其餘算住宅。代碼表與理由在檔頭與決策 835。
- **`build_hk_footbridges.py`**（決策 1459，Phase B4）：三維行人道路網裡的行人天橋（`FeatureType` 2）當骨幹；室外行人路（`FeatureType` 1）高於地面 4.5 m 以上、一端接上骨幹的當高架行人道收進來（最多擴 10 輪，不爬進整片平台）；端點相接（3D 0.5 m 內）的段合成一座橋，整座短於 12 m 或橋面比地面高不到 4.5 m 的丟掉。地面高度取附近過路處、交通島、`RunIn`、服務道的實測高度（60 m 內中位數），不用 DTM。有蓋（`WeatherProof` 1 占多數長度）、室內（`Location` 2、沒有 `FloorID`：商場之間的封閉連廊，多半有冷氣；`--outdoor-only` 不收）、其餘露天三類；圖層沒有冷氣、頂棚、結構、寬度欄位，寬度一律 3.0 m（`--width`）。樓梯、斜道、扶手電梯、升降機一端接橋、另一端貼地（1.5 m 內）的寫成落地點（位置、上下高度、方向）。每座橋按 `CORRIDORS`（中環至半山自動扶梯、干諾道中、金鐘、銅鑼灣、尖沙咀、旺角、荃灣、沙田、將軍澳；本專案自訂的方框）標上所在的天橋網。輸入可為 EPSG:2326 或 WGS 84 的 GeoJSON／Esri JSON（WGS 84 照 `build_hk_road_levels.py` 的常數轉 HK1980）；同一份資料不論順序、線的方向，寫出的位元組都相同。`footbridges.dat`（魔數 `HKFB`、版本 1，座標為 HK1980 公分）的格式在檔頭，`read_footbridges` 讀回。
- **`build_hk_slopes.py`**（決策 1459，Phase B5）：斜坡名冊的類別從 `SLOPE_NO` 斜線後的代碼取（C 削坡、CR 削坡連擋土牆、F 填土坡、FR 填土坡連擋土牆、R 擋土牆）；ND、NS（天然山坡工程）與 DT 只計數不收，其他代碼就停下來（新類別要加進表，不猜）。高度取 `OVERALL_HT`，空的取各段最高；角度取 `OVERALL_AN`，空的取各段最陡。坡面種類是遊戲的規則（資料沒有表面欄位）：R 與牆高 1.5 m 以上的 CR／FR 是牆；45° 以上的 C／CR 是硬面（噴漿）；35° 以下與所有 F／FR 是植生；其餘硬面。面積不到 20 m²、沒有高度、不成面的丟掉；外環以 1 m 容差簡化、轉逆時針、從最小的角起算（洞不留）。每個 R 另給一條牆線（最小外接矩形的長軸，帶牆高），短於 3 m 的不給。`slopes.dat`（魔數 `HKSL`、版本 1，座標為 HK1980 公寸）的格式在檔頭，`read_slopes` 讀回。土力工程處條款寫「以原來格式」散布，所以只放工具算出的簡化面、類別、高度、角度，不放斜坡編號、地點、維修責任方。
- **全港實跑（決策 1463，進了地圖包）**：
  - `build_hk_footbridges.py --fetch --check-hk`：讀 419,320 筆（天橋 9,200、高架室外行人路 3,506、地面路網 50,967；419,291 段），寫出 1,436 座橋（有蓋 951、室內 63、露天 422），總長 159,381.5 m、25,199 個頂點，399 座離地高度不明；1,216 個落地點（樓梯 808、斜道 241、扶手電梯 142、升降機 25）；423,940 位元組（SHA-256 `39086547…0c95`）。天橋網：干諾道中 25 座 3,938.7 m、中環至半山自動扶梯 7 座 556.6 m、金鐘 7 座 1,236.5 m、銅鑼灣 9 座 698.4 m、尖沙咀 13 座 2,019.9 m、旺角 11 座 1,763.1 m、荃灣 37 座 6,859.3 m、沙田 32 座 2,426.6 m、將軍澳 38 座 3,366.0 m、其餘 1,257 座 136,515.9 m。丟掉：不成線 29、太短 943、太低 400、落地點沒有地面 500、落地點腳離地太高 811。`--check-hk` 通過。
  - `build_hk_slopes.py --fetch`：讀 61,525 筆（C 28,401、CR 6,984、F 8,810、FR 4,731、R 11,392、ND 891、NS 316），寫出 49,476 個面、41,258,856.5 m²、522,979 個角（C 27,744、CR 6,709、F 8,794、FR 4,666、R 1,563），植生 12,826（25.9%）、硬面 25,547（51.6%）、牆 11,103（22.4%）；1,563 條牆線共 116,284.1 m；2,809,850 位元組（SHA-256 `ad304315…27b7`）。丟掉：天然山坡或擾動 1,207、太小 10,835、沒有高度 4、不成面 3。三種面的比例平均，45°／35° 的門檻不改。
- **`test_hk_phaseb4_b5.py`**：上面兩支的離線測試（HK1980 與 WGS 84 的合成資料、有蓋／室內分類、最小長度與面積、順序與方向不影響輸出、二進位寫讀來回、命令列端對端與 `--help`）。
- **`extract_hk_runs.py`**：用 `tools/real-timetables/extract_metro_runs.py` 同一套排法（一列車到終點後折返接下一班，夜裡停在哪就從哪出車），把 `hkmtr_times.json` 排成 `metro_runs.json`，並更新 `pack.json`。終點站停不下那麼多車的綫會被留在外面並列出來：那條綫就還不能買。

## 哪些來自哪一邊

`build_hk_mtr.py` 的 `SOURCES` 是唯一的一張表，寫進 `pack.json`：綫形、站位、里程、橋隧、綫色、站名來自 OpenStreetMap；車站與路綫代號、兩個「茘」字、班距與行車時間（以及由它們排出來的時刻與班次）來自港鐵開放資料。要抽掉港鐵那一邊：拿掉 `code` 與 `MTR_SPELLING`，班距與行車時間另找來源寫成同格式的 `service.json`，重跑第 3、4 步；綫、站、站名、橋隧不變。

## 沒有的

港鐵沒有公開：正式時刻表、各站進出人次（只有全綫月總數）、車廠的位置與軌道配置、列車的編組資料。清單與之後可以怎麼補在 `docs/research/HK_MAP_2026-11-12.md` §3.5。

參考庫 `Railway/rail-reference/regions/world/` 沒有香港；這裡移植的是它的做法（`source/tools/build_singapore.mjs` 用營運者的站序定範圍、OSM 路線關係給綫形；`headway2sched.mjs` 用班距排出一天的車），沒有複製它的資料。
