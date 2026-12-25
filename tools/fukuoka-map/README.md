# 福岡的地圖資料（決策 854）

日本的第一張地圖。開圖時只開福岡市一小區（北緯 33.52–33.72、東經 130.29–130.48，約 17.6 × 22.2 公里）；**2026-11-25 起地面往南、往東做到熊本**（北 33.72、西 130.29 不變，南 32.69、東 130.90，約 56.5 × 114.1 公里，KUMAMOTO-GROUND，決策 969「後來：地面到熊本」；見下面「到熊本」）。不匯入全日本；全國的 N02 只拿來挑這一區（評分在私有 `railway-assets-private-2` 的 `docs/priorities/JAPAN-MAP.md`）。做成自成一包的地圖包 `RailwayGameApp/Resources/MapPacks/fukuoka/`，檔名與格式和香港（`tools/hk-map/`）、羅瓦涅米（`tools/rovaniemi-map/`）一樣。

有鐵道（福岡市地鐵空港線 K、箱崎線 H、七隈線 N）、人口、底圖、建物、高度、水域、地形、機場與不蓋區（FUKUOKA-GROUND，決策 854「後來」）。FUKUOKA-OPEN（2026-11-19）打開了：`OverseasMaps.open` 有福岡，`RailwayGameApp/AssetPacks/fukuoka.json` 是它的地圖包清單（發版時上傳，App 只帶 `pack.json`，決策 858），福岡機場與桃園、高雄的航線開圖（決策 712）。

地面這幾步和羅瓦涅米共用 `tools/overseas-map/overseas_ground.py`（人口裁切、陡坡、寫 `water.json`／`heights.dat`／`terrain.pmtiles`、海岸線在切出範圍邊上補齊）與 `overseas_buildings.py`（羅瓦涅米的建物規則，決策 799），這裡只留福岡自己的：高度從哪來、檢查哪座山。

## 來源

| 檔案 | 從哪裡來 | 授權 |
|---|---|---|
| `N02-25_Station.geojson` | 国土数値情報 鉄道データ N02 2025 年版，`https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip`（14.2 MB，取 `UTF-8/N02-25_Station.geojson`） | CC BY 4.0；署名「『国土数値情報（鉄道データ）』（国土交通省）を加工して作成」 |
| e-Stat 統計 GIS 的 500 m 網格（決策 1000） | 令和 2 年國勢調查（住的人，`T001141`）與令和 3 年經濟普查‐活動調查（上班的人，`T001162`），地圖碰到的每個 1 次網格一個 zip（四縣 12 格、約 3.5 MB），`tools/census-grid/japan_census_grid.py fetch` 下載，讀了什麼寫在 `tools/census-grid/japan_sources.json` | 政府統計の総合窓口（e-Stat）利用規約（政府標準利用規約 2.0，與 CC BY 4.0 相容）；署名「『令和2年国勢調査』『令和3年経済センサス‐活動調査』（総務省統計局）（政府統計の総合窓口（e-Stat））を加工して作成」 |
| 國土地理院標高圖磚 | `https://cyberjapandata.gsi.go.jp/xyz/dem5a_png/15/…`（沒有就 dem5b、dem5c），另抓 `dem_png/14/…`（DEM10B） 補 5 m 沒有值的點；`fetch_gsi_dem.py` 一次六片地抓（三縣是 5 m 31,672 片、10 m 8,100 片；決策 997 的四縣是 5 m 39,376 片、10 m 10,044 片，約 2 小時，兩個程序從兩頭抓約 1 小時；中斷了再跑會接著抓） | 国土地理院コンテンツ利用規約（與 CC BY 4.0 相容），署名「国土地理院の標高タイルを加工して作成」 |
| `kyushu.pbf`、`chugoku.pbf`、`shikoku.pbf` | OpenStreetMap 九州、中國、四國地方，`https://osmtoday.com/asia/japan/kyushu.pbf`（約 354 MB，會轉到 geo2day.com）、`chugoku.pbf`（約 265 MB）與 `shikoku.pbf`（約 104 MB，決策 1115：地圖東南角碰到佐田岬半島）。九州的用 `osmium extract` 切成 `fukuoka.pbf`（約 30 MB，鐵道用）；三包 `osmium merge` 後切成 `six.pbf`（約 359 MB，地面用，決策 991：北邊到關門海峽對岸的下關；決策 997：西邊到平戶；決策 1115：北到萩、東到岩國） | ODbL 1.0，© OpenStreetMap 貢獻者 |

這兩個在雲端容器都連得到（2026-11-18）。每次讀了什麼寫在 `fukuoka_sources.json`。

- **車站與日文站名**：N02（月台那一段折線的中點）。站序是業者的站號（K01 姪浜…），工具核對 N02 的站和站號表一筆不差。
- **軌道、隧道、高架、路線色**：OSM（`railway=subway` 的正線，不含機廠、側線、渡線；`tunnel`、`bridge` 標籤）。
- **中文站名**：本專案的（N02 的站名換成正體字：姪浜 → 姪濱、恵 → 惠、県庁 → 縣廳、薬 → 藥、辺 → 邊、桜 → 櫻、呉 → 吳；福岡空港 → 福岡機場）。
- **英文站名**：本專案的（業者的羅馬字去掉長音符號），工具和 OSM 的 `name:en` 對照，不同的印出來（`福岡空港` OSM 寫 `Fukuokakūkō (Airport)`、`櫛田神社前` OSM 寫 `Kushida Shrine`）。國土地理院的多言語表記是實驗性資料，沒用（`docs/research/JAPAN_RAIL_DATA_2026-10-21.md` §4.F）。
- **班距**：福岡市地鐵**沒有公開的時刻表**（2026-11-18 查過，福岡市的開放資料只有渡船的 GTFS）。尖峰班距照福岡市的改點新聞稿（空港線中洲川端—福岡空港 3 分 20 秒，2026 年 3 月；七隈線平均 3 分 15 秒，2023 年 8 月），箱崎線與離峰班距、首末班、站間時間都是本專案的估計，`fksubway_times.json` 寫明是估計。

## 重做

```sh
mkdir -p /tmp/fk/n02 /tmp/fk/osm
curl -L -o /tmp/fk/n02/N02-25_GML.zip https://nlftp.mlit.go.jp/ksj/gml/data/N02/N02-25/N02-25_GML.zip
(cd /tmp/fk/n02 && unzip -o -q N02-25_GML.zip)
curl -L -o /tmp/fk/osm/kyushu.pbf https://osmtoday.com/asia/japan/kyushu.pbf
curl -L -o /tmp/fk/osm/chugoku.pbf https://osmtoday.com/asia/japan/chugoku.pbf
curl -L -o /tmp/fk/osm/shikoku.pbf https://osmtoday.com/asia/japan/shikoku.pbf
apt-get update && apt-get install -y osmium-tool    # 只用來切範圍（GPL-3.0，只執行、不抄程式）
osmium extract -b 130.25,33.49,130.52,33.75 -s smart -o /tmp/fk/osm/fukuoka.pbf /tmp/fk/osm/kyushu.pbf    # 鐵道（1、2）
osmium merge /tmp/fk/osm/kyushu.pbf /tmp/fk/osm/chugoku.pbf /tmp/fk/osm/shikoku.pbf -o /tmp/fk/osm/merged.pbf
osmium extract -b 129.30,30.94,132.29,34.74 -s smart -o /tmp/fk/osm/six.pbf /tmp/fk/osm/merged.pbf    # 地面（3、4），福岡、佐賀、熊本、長崎、鹿兒島、山口六縣（決策 1115）
pip install osmium

# 1. 鐵道與估計班距（約 50 秒）。
python3 -I tools/fukuoka-map/build_fukuoka_rail.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/fukuoka.pbf RailwayGameApp/Resources/MapPacks/fukuoka
# 2. 排班（`tools/real-timetables/extract_metro_runs.py`，和香港同一套）。
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka

# 3. 人口與上班人數（決策 1000，國勢調查＋經濟普查 500 m，tools/census-grid/README.md）、底圖、機場、不蓋區、
#    高度與水域（FUKUOKA-GROUND）。高度格的角落寫死在 build_fukuoka_ground.py 的 GRID_CORNER（以前的
#    WorldPop 30″ 格網），不跟著人口的 7.5″ 格走。
mkdir -p /tmp/fk/estat /tmp/fk/gsi
python3 -I tools/census-grid/japan_census_grid.py fetch RailwayGameApp/Resources/MapPacks/fukuoka /tmp/fk/estat
python3 -I tools/census-grid/japan_census_grid.py build /tmp/fk/estat RailwayGameApp/Resources/MapPacks/fukuoka
pip install imagecodecs numpy
python3 -I tools/fukuoka-map/build_fukuoka_ground.py basemap /tmp/fk/osm/six.pbf RailwayGameApp/Resources/MapPacks/fukuoka
# 建物（決策 1001）：先抓 Overture 的機器畫建物與 PLATEAU 的官方建物，再疊上 OSM。
pip install duckdb   # MIT，只有讀 Overture 用
python3 -I tools/overseas-map/overture_extra.py extract 2026-11-18.0 129.34,30.98,132.25,34.70 /tmp/fk/ov/japan.parquet   # 約 20 秒
python3 -I tools/fukuoka-map/plateau_buildings.py fetch /tmp/fk/plateau   # 四縣 23 個市町，約 40 分鐘，中斷了再跑會接著抓
python3 -I tools/fukuoka-map/build_fukuoka_ground.py buildings /tmp/fk/osm/six.pbf RailwayGameApp/Resources/MapPacks/fukuoka \
  /tmp/fk/ov/japan.parquet 2026-11-18.0 /tmp/fk/plateau   # 要先有人口；記憶體要 10 GB 以上，別和 swift build 同時跑
python3 -I tools/airfields/build_airfields.py /tmp/fk/osm/six.pbf RailwayGameApp/Resources/MapPacks/fukuoka/airfields.json
python3 -I tools/no-build-land/build_no_build.py /tmp/fk/osm/six.pbf RailwayGameApp/Resources/MapPacks/fukuoka/no_build.json
python3 -I tools/fukuoka-map/fetch_gsi_dem.py /tmp/fk/gsi 40   # 先抓 10 m 找出陸地，5 m 只抓陸地那幾片；第二個數字是同時幾個（預設 6）
python3 -I tools/fukuoka-map/build_fukuoka_ground.py grids /tmp/fk/gsi /tmp/fk/osm/six.pbf RailwayGameApp/Resources/MapPacks/fukuoka

# 4. 依縣界拆成四包（決策 991、997）：底圖與建築切給福岡、佐賀、熊本、長崎四個資料夾，pack.json 寫上各份、
#    範圍、開局點與舊存檔的範圍。上面幾步用 `write_manifest` 重寫 pack.json（整張、不分份，九州新幹線的
#    檔也在 `SOURCES` 裡），所以這一步讀的是整張；拆過的 pack.json 它會停下來。
pip install shapely   # BSD 3-Clause，只有拆分用
osmium tags-filter -o /tmp/fk/osm/admin4.pbf /tmp/fk/osm/merged.pbf r/admin_level=4   # 縣界（整個關係，不切；決策 1115 起含山口縣）
python3 -I tools/fukuoka-map/split_prefectures.py /tmp/fk/osm/admin4.pbf RailwayGameApp/Resources/MapPacks
# 只重做建物時：先 `git checkout -- RailwayGameApp/Resources/MapPacks/fukuoka/pack.json`（拆過的那份），
# 再只切建物，底圖不動：
python3 -I tools/fukuoka-map/split_prefectures.py /tmp/fk/osm/admin4.pbf RailwayGameApp/Resources/MapPacks buildings.pmtiles

swift build --build-tests -Xswiftc -warnings-as-errors
swift test --skip-build --filter FukuokaRailwaysTests
```

## 地面

- **高度用國土地理院的，不用 Copernicus**：Copernicus 是地表模型（樹頂、屋頂），羅瓦涅米的樹林與矮房可以用；福岡市中心高樓多，用它會把線鋪在樓頂上。國土地理院 5 m 是雷射測量的地面（沒有 5 m 的點用 10 m）。每格取格內像素的平均，海與離岸遠的水是 0，岸邊的水保留水面（和香港同一條規則）。
- **海岸**：九州的海岸線在切出的範圍四邊都被切開，`overseas_ground.coast_in_box` 把每段切到範圍裡、沿範圍的邊逆時針補到下一段（陸地在左，OSM 的畫法），能之島、志賀島是自己封閉的環。
- **檢查**：愛宕山（68 m）與熊本西邊的金峰山（665 m）附近最高格差 25 m 以內（格是約 50 m 見方的平均，小山頂會被拉低；5 m 像素量到 64 m）；高程模型 1 m 以上的格子，OSM 也要算陸地的至少 97 %。

## 到熊本（KUMAMOTO-GROUND，2026-11-25）

範圍寫在 `build_fukuoka_rail.py` 的 `EXTENT`（現在）與 `EARLIER`（以前的範圍，由舊到新），`pack.json` 的 `extent`、`earlier` 由它寫出（決策 969：有 `earlier` 的包，舊存檔開起來世界會長大、擁有原本那四塊，新局四塊起跳）。**西北角不動**，所以格網從同一個角數起，福岡原本那一塊的每一格都在原位。

| | 福岡（以前） | 到熊本 |
|---|--:|--:|
| 範圍 | 17.6 × 22.2 km | 56.5 × 114.1 km（地圖塊 4 × 7） |
| 人口（WorldPop，當時） | 約 170 萬 | 484 萬 |
| 高度格（1.875″） | 400 × 384 | 2000 × 1200 |
| 建物 | 28.5 萬棟 | 107.9 萬棟 |
| `basemap.pmtiles` | 3.1 MB | 23.7 MB |
| `buildings.pmtiles` | 4.5 MB | 16.5 MB |
| `heights.dat`＋`terrain.pmtiles`＋`water.json` | 0.2 MB | 3.9 MB |
| 整包（`pack.json` 的 `bytes`） | 8.6 MB | **45.1 MB** |

- **舊邊界沒有階差**：福岡原本那一塊 153,600 格裡，高度只有 1 格差 1 m（四捨五入的邊界），水域差 6 格（OSM 比 11-19 新），陡坡差 50 格（都在舊的南緣、東緣那一排：以前邊界外沒有鄰格可比）。跨舊南緣（33.52N）相鄰兩格的高差平均 6.4 m、最大 34 m，跨舊東緣（130.48E）平均 2.1 m、最大 27 m，和往裡 200 格、往外 200 格的同樣量法是同一個量級（油山、三郡山的山坡），不是牆。`FukuokaGroundTests.testTheOldEdgesHaveNoStep` 釘住。
- **新範圍裡有什麼**：筑紫平野（鳥栖、久留米、佐賀東半、大牟田）、有明海、熊本平野與熊本市、阿蘇熊本機場（台地上約 190 m）、佐賀機場；西南角是島原半島東半，最高格 1,457 m 是雲仙的平成新山（1,483 m）。高度 −2 到 1,457 m；陸地 5,607.5 km²（沒有高度的 0.1 km²）、水 1,097.7 km²、陡坡 761.6 km²。有人住的格裡陡坡 0.74 %。
- **機場**：`airfields.json` 現在有三座（福岡 FUK、佐賀 HSG、熊本 KMJ），只是 3D 地圖上畫出來；航線還是只有福岡。
- **記憶體**：整張 5 m 像素約 4.5 億點，一次放不進雲端容器的記憶體，`mean_heights` 改成每 8 排圖磚算一次、把每格的總和與點數累加。
- **鐵道檔**：`track_lines.geojson` 等檔有福岡地鐵三條線與九州新幹線（SHINKANSEN-SALE，決策 975，見下面「九州新幹線」）。
- **還沒做的**：地圖包的名字與資料來源畫面仍寫「福岡」，KUMAMOTO-OPEN 再決定要不要改。

## 到長崎（決策 997，2026-11-26）

西緣從 129.73 移到 **129.34**（平戶島西南角），長崎縣是第四包 `fukuoka-nagasaki`。地面照上面的步驟整個重做（`four.pbf`）：
高度格 3,744 × 3,840，陸地 22,070.2 km²、水 18,162.0 km²、陡坡 5,580.0 km²，人口 935 萬，建物 196.7 萬棟；
整包 117.7 MB（福岡 52.4、佐賀 20.3、熊本 29.4、長崎 15.6 MB）。決策 991 範圍裡的高度只有 27 格差 1 m。
細節在 `docs/decisions/997.md` §3、§4。

## 到鹿兒島（決策 1070，2026-11-30）

南緣從 32.09 移到 **30.98**（佐多岬），鹿兒島縣本土是第五包 `fukuoka-kagoshima`。地面照上面的步驟整個重做（`five.pbf`）：
高度格 5,872 × 3,840，陸地 30,835.2 km²、水 32,653.8 km²、陡坡 7,143.9 km²，人口 1,124 萬、就業 528 萬，建物 444.9 萬棟；
整包 157.9 MB（福岡 65.1、佐賀 19.5、熊本 29.7、長崎 17.5、鹿兒島 26.1 MB）。決策 997 範圍內重疊的 1,437.7 萬格高度 0 格差異。
細節在 `docs/decisions/1070.md` §3、§4。

## 到山口（決策 1115，2026-12-03）

北緣從 34.03 移到 **34.70**（阿武、萩），東緣從 131.33 移到 **132.25**（岩國），山口縣是第六包 `fukuoka-yamaguchi`。
範圍碰到四國佐田岬半島的尖端，所以 OSM 改成九州、中國、四國三包合併。地面照上面的步驟整個重做（`six.pbf`）：
高度格 7,152 × 5,616，陸地 46,274.8 km²、水 66,390.6 km²、陡坡 12,163.2 km²，人口 1,398 萬、就業 656 萬，建物 550.1 萬棟；
整包 207.8 MB（福岡 74.2、佐賀 19.5、熊本 40.5、長崎 18.5、鹿兒島 27.6、山口 27.6 MB）。決策 1070 範圍內重疊的 2,254.8 萬格高度有 1,291 格差 1–4 m。
`buildings` 這步這次 15 GB 記憶體不夠（被 OOM 停掉），加了 16 GB 置換檔才跑完。
細節在 `docs/decisions/1115.md` §3、§4。

## 大分、宮崎（決策 1128，2026-12-04）

範圍不動（兩縣早在決策 1070、1115 的範圍裡），地面一步都不重跑：`split_prefectures.py --recut` 把切好的六包拼回整張、
照八縣縣界重切，大分是第七包 `fukuoka-oita`、宮崎是第八包 `fukuoka-miyazaki`，`pack.json` 的 `starts` 多大分、宮崎。

```sh
curl -L -o /tmp/fk/osm/kyushu.pbf https://osmtoday.com/asia/japan/kyushu.pbf
curl -L -o /tmp/fk/osm/chugoku.pbf https://osmtoday.com/asia/japan/chugoku.pbf
osmium merge /tmp/fk/osm/kyushu.pbf /tmp/fk/osm/chugoku.pbf -o /tmp/fk/osm/merged.pbf
osmium tags-filter -o /tmp/fk/osm/admin4.pbf /tmp/fk/osm/merged.pbf r/admin_level=4
python3 -I tools/fukuoka-map/split_prefectures.py /tmp/fk/osm/admin4.pbf RailwayGameApp/Resources/MapPacks --recut   # 約 20 秒
```

整包 209.6 MB 不變（福岡 71.9、佐賀 19.5、熊本 24.3、長崎 18.5、鹿兒島 21.8、山口 23.4、大分 15.9、宮崎 14.4 MB）；佐賀、長崎兩包一個位元組都沒變，
其他四包只把大分、宮崎的圖磚交出去。細節在 `docs/decisions/1128.md` §2。

## 遠看用的底圖放進基礎包（決策 2186，2026-12-26）

`basemap.pmtiles` 第 0–8 級的圖磚一律放城市自己那一包（`fukuoka`、`kansai`），第 9 級起照縣界分；每塊圖磚仍然只在一包裡，建物不變。
上面的切法與 `--recut` 都已經這樣做。在那之前切好的包用這一行搬，只讀現有的包，不用 extract；再跑一次不會有變化：

```sh
python3 -I tools/fukuoka-map/split_prefectures.py --promote-overview 8 RailwayGameApp/Resources/MapPacks kansai fukuoka   # 約 6 秒
python3 -B -m unittest discover -s tools/kansai-map -p test_split_overview.py
```

## 建物補齊（決策 1001，2026-11-26）

OSM 在北九州（八幡、戶畑、門司、若松）、飯塚、直方、田川、宗像、古賀一帶建物很少，空地多到看得出來。
照作者「官方資料優先、最後才 Overture」的順序疊四層，前一層有的，後一層就不放：

1. **OpenStreetMap**：外形、用途、標了的樓層（同之前）。
2. **PLATEAU**（國土交通省的 3D 都市模型，四縣 23 個市町）：OSM 沒有的建物整棟加進來，帶實測的高度與用途；
   OSM 有但沒標樓層的，照中心點落在哪個 OSM 外形，用 PLATEAU 量的高度。
3. **Overture 的 East Asian buildings**（Shi 等人，CC BY 4.0）。
4. **Overture 的 Microsoft ML Buildings**（ODbL）。

疊的規則：已經放的建物蓋住新的一棟 10% 以上、或新的一棟蓋住已經放的一棟 50% 以上，新的就不放。實測高度
換成樓層：PLATEAU 有樓層數、而且每層 2–7 m 的照它，否則用高度換（同 Overture 的高度）。樓層來源記成
`cityMap`（實測），也進四分位數表，所以沒量到的建物用的估計會參考量到的。

PLATEAU 用 CityGML（`api.plateau.reearth.io/datacatalog/citygml/<市町代碼>`，每個市町最新的年度），
`plateau_buildings.py` 讀 `lod0FootPrint`、`lod0RoofEdge`，沒有就用 `lod1Solid` 的底面。授權是國交省的
利用規約（相容 CC BY 4.0），要寫「3D都市モデル（Project PLATEAU）（国土交通省）を加工して作成」。

## 三條線

| 線 | 站數 | 長度（量的） | 官方 | 一天的班次（估計） |
|---|--:|--:|--:|--:|
| `K` 空港線 姪濱—福岡機場 | 13 | 12.94 km | 13.1 km | 512 |
| `H` 箱崎線 中洲川端—貝塚 | 7 | 4.73 km | 4.7 km | 326 |
| `N` 七隈線 橋本—博多 | 18 | 13.54 km | 13.6 km | 514 |

- 三條線各跑自己的區間：箱崎線直通空港線到姪濱、空港線直通 JR 筑肥線的車沒有做（FUKUOKA-THROUGH）。
- 博多（空港線、七隈線）與中洲川端（空港線、箱崎線）兩站共站。照「共站的線綁在一起賣」，開圖時三條線會是一組。
- 隧道約 30 km、高架約 0.6 km（姪濱一帶），其餘是地面。
- 七隈線尖峰用平均 3 分 15 秒，不用最短的 3 分：3 分時，尖峰轉離峰多出來的車，兩端各要 6 股，沒有機廠的線遊戲只鋪 5 股。真實的機廠在橋本，決策 898 起收購時一起蓋（`RealLineDepotSite.hashimoto`，位置與為什麼不在真實的位置見 `tools/rail-depots/README.md`）。
- **七隈線整天從橋本端排車**（決策 898，`SERVICE["N"]["depotEnd"]`、`FAR_TURN`）：博多的每一班都是橋本開來的車到站 4 分鐘後折返（決策 1157 以前 6 分鐘；同一決策起七隈線的站間時間含遊戲的最短停站 36 秒，`gameDwell`、`GAME_CALL`），夜裡 23 組車都在橋本（4 組在站、19 組在機廠），博多不留夜車。博多離機廠 13.5 km，留在那裡的車夜裡會被收回機廠、清晨再空車開回去，擋住博多的頭幾班。只重排時刻不重讀 OSM：`python3 -I tools/fukuoka-map/build_fukuoka_rail.py times RailwayGameApp/Resources/MapPacks/fukuoka`，再跑 `extract_fukuoka_runs.py`。車組數照遊戲的最短停站 36 秒算（時刻表每站 25 秒），橋本再留 3 分鐘讓晚到的車追回來（`extract_branch_runs.RECOVERY`），所以是 23 組不是 20 組。
- **建物**：OSM 的外形與用途，樓層或高度有標的照標（福岡約九成有標，是圖友匯入的福岡市 3D 模型），沒標的照羅瓦涅米的規則估（同類、同人口密度、同面積的四分位數）。約 28.5 萬棟、4.5 MB，最高 48 層；統計在 `fukuoka_buildings.json`。決策 1001 起再疊上 PLATEAU 與 Overture，見下一節。

## 九州新幹線（博多—熊本，KYUSHU-SHINKANSEN-DATA）

九州新幹線博多到熊本的資料（KYUSHU-SHINKANSEN-DATA，#2667）做好後放在 `tools/fukuoka-map/kyushu-shinkansen/`，**SHINKANSEN-SALE（決策 975）已併進地圖包 `MapPacks/fukuoka/`，遊戲會讀**：日本地圖的第二個系統 `kyushushinkansen`（`OverseasMap.systems`），在收購清單單獨賣。格式與福岡地鐵的檔一樣，工具用 `build_fukuoka_rail.py` 的同一套讀法。

三個步驟，都在 repo 根目錄跑，輸出逐位元可重現（`build_kyushu_shinkansen.py` 一開頭就 import osmium，先 `pip install osmium`）：

```sh
# 1. 只重排一天的班次（改了班距、折返時間時；不讀 N02 與 OSM）。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py times tools/fukuoka-map/kyushu-shinkansen RailwayGameApp/Resources/MapPacks/fukuoka
# 2. 併進地圖包：線、站、站名、橋隧併進地鐵的四個檔，複製 kyushushinkansen.json 與 _times.json，改 pack.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/kyushu-shinkansen RailwayGameApp/Resources/MapPacks/fukuoka
# 3. 排進 metro_runs.json（地鐵三條線與新幹線一起）。
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

`build_fukuoka_rail.py` 重寫地鐵的鐵道檔之後，要再跑第 2、3 步。**不要為了新幹線重生地面檔**（高度、水、陡坡、建物；每重做一次 git 多 45 MB）。

從 N02 與 OSM 重做暫存資料夾（線形或車站變了才需要）：

```sh
# N02 與 kyushu.pbf 同上；這裡讀整包九州，不用先切（約 15 秒）。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/kyushu-shinkansen
```

| 檔案 | 內容 |
|---|---|
| `kyushushinkansen.json` | 一條線 `KS`：7 站（博多、新鳥栖、久留米、筑後船小屋、新大牟田、新玉名、熊本）、線形、站間估計時間、估計班距 |
| `kyushushinkansen_times.json` | 照估計班距排的一天班次（`estimated: true`） |
| `track_lines.geojson`、`track_stations.geojson`、`station_names.json` | 線、站（代碼 `KS01`–`KS07` 是本專案的，JR 九州的新幹線沒有站號）、日文與英文站名 |
| `rail_structures.json` | 高架橋與隧道，一個 OSM way 一筆（66 筆） |
| `depot.json` | 熊本総合車両所（富合）：入出庫線離開正線的點、入出庫線、留置線 |

每次讀了什麼、量到多少寫在 `kyushu_shinkansen_sources.json`。

- **線形**：OSM 的 `railway=rail`、`highspeed=yes`、名字有「九州新幹線」的正線（博多站與最前面約 8 km 和博多南線共用，OSM 的名字兩個都寫）。量到 **98.15 km**，新幹線自己的長度是 98.2 km（工具差超過 2 % 就停）。隧道 37.0 km（筑紫隧道等）、高架與橋 56.4 km、地面 4.7 km。
- **車站與日文站名**：N02（九州旅客鉄道的九州新幹線，取博多到熊本 7 站）。中文站名七個都和日文同字；英文是 JR 九州的羅馬字去掉長音（OSM 把新大牟田、新玉名寫成 `New Omuta`、`New Tamana`，沒用）。
- **班距是估計**：JR 九州沒有公開可再利用的時刻表（沒有 GTFS，官網時刻表不可轉載）。離峰 30 分一班，依據是 2023 年 3 月改點後平日下午博多每小時 01 分、36 分各一班往熊本的「櫻」或「燕」（<https://www.tetsudo.com/news/629/> 的報導）；尖峰 15 分一班、熊本首班 6:00、博多末班 23:10 是本專案的估計。**每一班都各站停**（「燕」的停法），一天 86 班（單向 43）；通過中間站的「瑞穗」「櫻」與直通鹿兒島中央、新大阪的車沒有做（KYUSHU-SHINKANSEN-EXPRESS，之後）。
- **站間時間是估計**：照距離、最高速 260 km/h、加減速 0.45 m/s² 算，再加一成餘裕；博多到熊本含停站 48 分 20 秒（真實的「燕」約 50 分）。每站停 60 秒，博多折返 8 分（`FAR_TURN = 480`）。
- **博多 2 股、折返 8 分**（決策 975）：第一版博多 1 股、折返 12 分，一天晚點 22–24 班：尖峰 15 分一班，下一班在新鳥栖（約 10.5 分前）就要訂博多的進路，前一班還在，遊戲把等著的車趕回熊本的機廠。`extract_fukuoka_runs.py` 用 `TRACKS_AT_LEAST = {"kyushushinkansen:KS": {"博多": 2}}`（`extract_metro_runs.py` 的新參數：某站至少幾股）給博多兩股（真實是 4 面 8 線）。改後 0 班晚點（`CheckupBudgets/Fukuoka.swift`）。
- **機廠在熊本那一端**：`depotEnd` 是熊本，整天從熊本排車（決策 898 的排法），博多不留夜車。**遊戲裡的機廠鋪在熊本站南邊**（`RealLineDepotSite.kumamoto`，「熊本車輛基地」8 股）：待售的線只到熊本站，真實的分岔點在更南 8.45 km；下面的真實位置只是紀錄，線往南開時再用。熊本総合車両所在熊本站南邊：入出庫線在熊本站過去 8.45 km 的 (32.716903, 130.673816) 離開正線，再 1.47 km 到留置線；OSM 畫了 13 股各 288 m。機廠最南到約 32.701N，在新範圍（南緣 32.69N）裡。熊本站到分岔點那 8.45 km 的正線也寫在 `depot.json`（`mainLine`），待售的線只到熊本站。
- **軌距與限界**：線與機廠都寫了 `gaugeMm: 1435`、`loadingGauge: "shinkansen"`、`electrification`、`maxSpeedKmh: 260`，給之後的 TRACK-ELECTRIFICATION 讀；軌距遊戲照系統名鋪（`TrackGauge.ofRealLine`，決策 970、975：1,435 mm 新幹線級），不讀這幾個欄位。
- **節數**：8 節（N700 系「瑞穗」「櫻」的編組，`DemoRealLines.cars(ofSystem:)`），月台 200 m。
- **顏色** `#C8102E` 是本專案選的（JR 九州的紅，比旁邊空港線的橘紅深）；OSM 的路線關係沒有顏色。

## 海鷗接力號（博多—武雄溫泉，決策 1028）

特急リレーかもめ的在來線資料放在 `tools/fukuoka-map/relay-kamome/`，已併進地圖包：日本地圖的第三個系統 `jrkyushu`（線 `RK`），
1,067 mm 窄軌，在收購清單單獨賣。讀法與九州新幹線一樣，指令都在 repo 根目錄跑：

```sh
# 從 N02 與 OSM 重做暫存資料夾（最後一個參數是地圖包：班次要讀裡面西九州新幹線的時刻）。
python3 -I tools/fukuoka-map/build_relay_kamome.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/relay-kamome RailwayGameApp/Resources/MapPacks/fukuoka
# 只重排一天的班次（西九州新幹線的時刻改了時）。
python3 -I tools/fukuoka-map/build_relay_kamome.py times tools/fukuoka-map/relay-kamome RailwayGameApp/Resources/MapPacks/fukuoka
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/relay-kamome RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

每次讀了什麼、量到多少寫在 `relay_kamome_sources.json`。

- **線形**：OSM 鹿兒島本線、JR長崎本線、JR佐世保線三個 infrastructure relation 的 `railway=rail` 正線。量到 81.85 km（真實 81.9 km），高架與橋 6.4 km。
  江北（肥前山口）佐世保線從一條正線分出、從另一條進來，所以渡線不略掉（不然多繞 1.4 km）。
- **車站**：N02 的博多、鳥栖、新鳥栖、佐賀、江北、武雄溫泉（代碼 `RK01`–`RK06` 是本專案的）。武雄溫泉的站點改放在 10、11 號線島式月台中心
  （OSM way 846511481），N02 的點在月台東北約 90 m；10 號線（way 458032623）在 OSM 是 `service=siding`，特地收進來，佐世保線穿站的正線不收。
- **博多的高架**：真實的在來線月台在博多站 2 樓，OSM 沒有標成橋；工具在博多站北 230 m 到南 215 m 寫一段高架（`HAKATA_VIADUCT`，`note` 寫明）。
- **班次是估計**：照地圖包裡西九州新幹線的估計一天，每班かもめ從武雄溫泉開前 3 分鐘有一班到、每班かもめ到後 3 分鐘有一班開（同月台對面轉乘），
  一天 42 班、各站停，站間照距離與 130 km/h 算，博多到武雄溫泉 57 分 30 秒。
- **顏色** `#FAAF18`：OSM 長崎本線 route_master 11823798 的色。
- **節數**：6 節（885 系），沒有機廠，晚上博多 4 組、武雄溫泉 1 組。

## 豐肥本線（熊本—大分，決策 1144）

豊肥本線放在 `tools/fukuoka-map/hohi-line/`，已併進地圖包：`jrkyushu` 系統的第二條線（`HH`），1,067 mm 窄軌、單線，在收購清單單獨賣。
讀法與海鷗接力號一樣，指令都在 repo 根目錄跑：

```sh
# 從 N02 與 OSM 重做暫存資料夾。
python3 -I tools/fukuoka-map/build_hohi_line.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/hohi-line
# 只重排一天的班次（改了 TRIPS 時）。
python3 -I tools/fukuoka-map/build_hohi_line.py times tools/fukuoka-map/hohi-line
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/hohi-line RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

每次讀了什麼、量到多少寫在 `hohi_line_sources.json`。

- **線形**：OSM JR豊肥本線 infrastructure relation 10105833 的 `railway=rail` 正線。量到 147.57 km（營業キロ 148.0 km；立野照 OSM 的 Z 字，進出立野站各算一次），隧道 9.0 km、高架與橋 5.6 km。
  三重町西邊的正線（way 24461012）在 OSM 標成 `service=siding`，特地收進來（`SIDINGS_KEPT`），不然中間斷 718 m。
- **範圍**：用地圖現在的範圍（`fk.EXTENT`，東到 132.25°）；九州新幹線那份舊範圍東界 131.33°，豐後竹田、大分在外面。
  決策 1115 以前開的日本地圖存檔不賣這條線（`HohiLineTests.testAnOldMapIsNotOfferedTheLine`）。
- **車站**：N02 的 13 站，代碼 `HH01`–`HH13` 是本專案的；另有立野上方的折返線一個停點（`SWITCHBACK`，代碼 `HH05S`，名字是本專案取的，不是車站）。
  - 特急停的 11 站：熊本、新水前寺、肥後大津、立野、阿蘇、宮地、豊後荻、豊後竹田、緒方、三重町、大分。
  - 特急交會的待避站瀬田、波野（`PASSED`）。
- **立野的之字形折返**（決策 1161，取代決策 1144 的兩個迴圈）：線形照 OSM，在立野站與西邊約 925 m 的折返線各折返一次（`REVERSAL`，工具會檢查正好兩處）。
  折返線是線上的一個停點「立野折返線」，遊戲收購時做成號誌站（決策 1153，`RealBranchLine.zigzags`）；每班車在那裡停 30 秒換向（`REVERSE_STOP`）。
  上行從立野開車時刻加站間運轉時間推，下行從阿蘇開車時刻推（早到立野等交會）。
- **班次**：2026-03-14 改正的平日特急，照 Duet 的時刻研究（素材庫 -2 `duet-ultra-1129/results/HOHI-NIPPO-TIMETABLE-2026-12.md`）到分：
  - 九州横断特急每向 3 班熊本—大分，ASO BOY! 每向 2 班熊本—宮地（`TRIPS`）。
  - 瀬田、波野是通過的待避站；ASO BOY! 1、橫斷 3、橫斷 6 在那裡運轉停車等對向車（決策 1144）。
  - 普通車（決策 1164，`LOCAL_TRIPS`）：只排宮地以東，交會站都是遊戲的站的那段：宮地—豊後竹田每向 4 班、大分 13:46 與三重町 17:00 開往宮地各 1 班，Yahoo!路線情報 2026-12-08 平日各車次頁的時刻，每站停。宮地鋪 3 股（實站 2 面 3 線），普通車在那裡等下一班時特急還能交會。宮地以西、大分側的區間車要先加赤水、中判田等交會站才排得上。
  - 哪班畫成哪款車：宮地—豊後竹田キハ220（1 節）、大分與三重町來的キハ200（2 節），`Map3DRealTrains.hohiKiha220Runs`、`hohiKiha200Runs`。
- **顏色** `#9C5B34`：本專案的（阿蘇火山土的褐色），OSM 沒有線色。
- **架空線**：只有熊本—肥後大津（`Map3DScene.hohiWiresEnd`），其餘是柴油車。
- **節數**：4 節（ASO BOY! 的編組，`DemoRealLines.cars(ofLine:system:)`），車畫成 ASO BOY!；九州横断特急的キハ185 做好再換。

## 日豐本線（小倉—大分—宮崎機場，決策 1147）

日豊本線放在 `tools/fukuoka-map/nippo-line/`，已併進地圖包：`jrkyushu` 系統的兩條線，1,067 mm 窄軌、全線電化，在收購清單一起賣：

- `NP` 小倉—大分，複線，12 站，量到 131.90 km（營業キロ 132.9 km）。真實的立石—中山香、杵築—日出兩段單線也鋪成複線。
- `NS` 大分—宮崎機場（經日南線南宮崎—田吉、宮崎空港線），單線，18 個特急停車站加 12 個交會用的待避站，量到 213.20 km（營業キロ 213.0 km）。

指令都在 repo 根目錄跑：

```sh
# 從 jr-group.jp 的兩張時刻表（原樣存下的 HTML）讀一天的特急。
python3 -I tools/fukuoka-map/build_nippo_line.py trips sonic.html nichirin.html
# 從 N02 與 OSM 重做暫存資料夾（交會與運轉停車也在這裡算）。
python3 -I tools/fukuoka-map/build_nippo_line.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/nippo-line
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/nippo-line RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

每次讀了什麼、量到多少、哪班在哪裡等，寫在 `nippo_line_sources.json`。

- **線形**：OSM 日豊本線、日南線、宮崎空港線的 infrastructure relation（1867554、1867645、6106353）的正線，加上 relation 漏掉、名字是「JR日豊線」的幾段。
- **班次**：2026-03-14 改正的平日特急，照 jr-group.jp 的表到分（`nippo_trips.json`，和 Duet 研究 711 筆逐筆對過）：北段音速號等 68 班、南段日輪號、日向號等 35 班；直通車在大分拆兩班；♦ 臨時停車當通過；普通車不開。
- **交會**：南段每兩班對向車要在兩班都停的同一站交會，各自在對向開車前 30 秒以上已經進站（遊戲照時刻把每站的進站排在開車前一分鐘）。沒有的，在交會點附近能交會的站，通過的那班停下、先到的那班等對向進站（`meetings`），只要照線的跑行時間晚不到 90 秒就趕得上下一站；一天 56 次停在待避站、39 次在特急停車站停久一點，多半一分鐘，最長 5.5 分。4 對（在起點開車的車遇上要進同一站的對向車）找不到這樣的站，由遊戲讓起點那班等對向進站。
- **股數**：南段每站 2 股、大分 3 股（`extract_fukuoka_runs.py`）；延岡 6 股，站表寫在 `RealBranchLine.realLoops`。佐伯、延岡等線中間有車收班過夜的站，收班的車停另一向或外側的月台（`RealLineLaying.standingAlternates`）。
- **顏色**：北段 `#2E6DB4`、南段 `#D9381E`，本專案的。
- **節數**：北段 6 節（885 系、單號車 787 系），南段 4 節（787 系）；883 系做好再換。

## 山陽新幹線（博多—新岩國，決策 1029、1120）

JR 西日本的山陽新幹線資料放在 `tools/fukuoka-map/sanyo-shinkansen/`，已併進地圖包：日本地圖的第四個系統 `sanyoshinkansen`（線 `SY`），
新幹線軌距，在收購清單單獨賣。決策 1029 是博多—小倉，決策 1120 延伸到山口縣的新岩國。指令都在 repo 根目錄跑：

```sh
# 從 N02 與 OSM 重做暫存資料夾（九州、中國兩包都要）。
python3 -I tools/fukuoka-map/build_sanyo_shinkansen.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  tools/fukuoka-map/sanyo-shinkansen /tmp/fk/osm/kyushu.pbf /tmp/fk/osm/chugoku.pbf
# 只重排一天的班次（改了 KINDS、FIRST_HOUR、LAST_HOUR 時）。
python3 -I tools/fukuoka-map/build_sanyo_shinkansen.py times tools/fukuoka-map/sanyo-shinkansen
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/sanyo-shinkansen RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

每次讀了什麼、量到多少寫在 `sanyo_shinkansen_sources.json`。

- **線形**：OSM 的 `railway=rail`、`highspeed=yes`、名字有「山陽新幹線」的正線（relation 1837932）。博多—新岩國 203.47 km，
  其中博多—小倉 55.96 km（實キロ 55.9 km，`REAL_KM` 檢查這段），隧道 105.3 km、高架與橋 54.6 km。
  新岩國的三股月台 OSM 標成 `service=siding`，`PLATFORM_SIDINGS` 收進來。
- **車站**：N02 的博多、小倉、新下関、厚狭、新山口、徳山、新岩国，中文名新下關、厚狹、新山口、德山、新岩國；站點是月台線的中點。
- **班次是估計**（JR 西日本的時刻表不准轉載）：每小時三班，博多 :05 小玉（每站停）、:25 停新山口與德山、:45 停新山口，
  新岩國 :10、:30、:50；博多 6:05 起、新岩國 6:10 起，最後約 22 時。一天 98 班，不用回送、小倉不停過夜車（決策 1120 §3）。
- **舊地圖**：決策 1115 之前的地圖收不到新岩國，賣 `sanyoshinkansen:SY to 小倉`，就是決策 1029 的 138 班
  （`sanyo-shinkansen/runs_before_1120.json`，`extract_fukuoka_runs.py` 照原樣附在 `metro_runs.json` 後面）。
- **只在寫實規則賣**：簡單規則沒有閉塞區間（決策 1029 §2）。
- **顏色** `#0072BC`：JR 西日本的藍，本專案選的（OSM 沒有色）。
- **節數**：16 節（N700S，隔一組 700 系），沒有機廠，晚上博多 3、新岩國 5 組；新岩國鋪 5 股（決策 1120 §4）。

## 北九州單軌電車（小倉—企救丘，決策 1259；還沒併進地圖包）

北九州高速鐵道小倉線（北九州モノレール）的資料放在 `tools/fukuoka-map/kitakyushu-monorail/`，**只暫存、沒有併進地圖包**，
遊戲還讀不到（Stage 2 才併、才賣）。系統 `kitakyushumonorail`、線 `KM`，跨座式單軌，全線高架。指令都在 repo 根目錄跑：

```sh
# 從 N02 與 OSM 重做暫存資料夾（九州一包，約 15 秒）。
python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/kitakyushu-monorail
# 對國土地理院 RailCL 量線形精度（要連網；結果寫進來源紀錄）。
python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py gsi tools/fukuoka-map/kitakyushu-monorail /tmp/fk/gsi
# 小倉駅單軌門洞對位（傳入決策 1200 對應之小倉駅源 GLB 檔）。
python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py portal \
  <path/to/jp-station-kokura.glb> \
  tools/fukuoka-map/kitakyushu-monorail RailwayGameApp/Resources/MapPacks/fukuoka/track_lines.geojson
# 只重排班次與票價。
python3 -I tools/fukuoka-map/build_kitakyushu_monorail.py times tools/fukuoka-map/kitakyushu-monorail
# 離線測試（不連網、不用 pyosmium）。
python3 -B -m unittest discover -s tools/fukuoka-map -p 'test_kitakyushu_monorail.py'
```

每次讀了什麼、量到多少寫在 `kitakyushu_monorail_sources.json`。

- **線形**：OSM `railway=monorail`、名字是「北九州高速鉄道小倉線」的路（志井—企救丘那兩條標成 `service=siding`，也是正線）。
  小倉—企救丘量到 8.84 km（官方營業キロ 8.8 km），每站和官方一位小數的キロ差 0.12 km 以內。全線高架：OSM 沒標 `bridge` 的 1 條也寫成 `bridge`
  （`forcedBridgeWays`）。小倉站點放在 OSM 的停車位置（`KOKURA_STOPS`，月台中段），不是 `line_of` 為了線最短挑的站外節點。
- **車站**：N02 的 13 站；站號 `KM01`–`KM13` 是本專案的（業者只用 01–13）。中文名：德力公團前、德力嵐山口、守恆，其餘同日文。
- **班次是估計**（沒有 GTFS／ODPT，官網時刻表沒標授權）：照官網的首末班、班距、每日班數（平日每向 106、土日祝 101）與全程 19 分排，
  `kitakyushumonorail_times.json` 寫明是估計；尖峰 8 組在線（在籍 9 組）。
- **票價**：2026-04-01 起五區 200／230／290／340／380 円（兒童半價），`kitakyushumonorail_fares.json`。
- **機廠**：企救丘總合基地（OSM 區域 687710735）在企救丘站東北 272 m；入出庫線從企救丘月台過去、繞螺旋下到地面約 1.33 km，`depot.json`。
- **小倉門洞**：`kokura_portal.json`，對接參數在決策 1259 §4。
- **顏色** `#3333FF`：OSM 路線關係的。

## 九州新幹線熊本—新水俣（決策 1030）

九州新幹線熊本以南的資料放在 `tools/fukuoka-map/kyushu-shinkansen-south/`，已併進地圖包：九州新幹線系統的第三條線 `KS2`，
新局和博多—熊本（`KS`）在收購清單一起賣，已買博多—熊本的存檔只賣這段。指令都在 repo 根目錄跑：

```sh
# 從 N02 與 OSM 重做暫存資料夾（熊本的點讀 kyushu-shinkansen/ 裡博多—熊本的）。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen_south.py /tmp/fk/n02/N02-25_GML/UTF-8/N02-25_Station.geojson \
  /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/kyushu-shinkansen-south
# 只重排一天的班次（改了 SERVICE、FAR_TURN 時）。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen_south.py times tools/fukuoka-map/kyushu-shinkansen-south
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/kyushu-shinkansen-south RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

每次讀了什麼、量到多少寫在 `kyushu_shinkansen_south_sources.json`。

- **線形**：OSM 名字有「九州新幹線」、不含「西九州新幹線」的高速正線（relation 1565609），74.88 km（實キロ 74.6 km），隧道 35.4 km、高架與橋 38.2 km。
- **車站**：N02 的熊本、新八代、新水俣（代碼 `KS07`–`KS09`）。熊本從博多—熊本的熊本點起，兩條線的月台才會並排，不會頭尾相接（決策 1030 §1）。
- **班次是估計**：熊本 6:00 起，白天每小時、尖峰每 30 分，新水俣末班 23:00，每向 21 班，各站停，26 分 53 秒；新水俣折返 18 分（決策 1030 §1）。
- **機廠**：真的熊本總合車輛所（富合，`depot.json`），接點離熊本 8.45 km，遊戲鋪 3 股，收熊本晚上的 3 組（`RealLineDepotSite.tomiai`）。
- **新水俣**：3 股（`extract_fukuoka_runs.py` 的 `TRACKS_AT_LEAST`），照真實 2 面 3 線（JR 九州構內圖，Duet 研究）。

## 熊本市電 A、B 系統（決策 1041）


**早上往健軍町的出庫班**（決策 1158，`extract_fukuoka_runs.OUT_OF_DEPOT_IN_SERVICE`）：A 系統 09:00 以前從交通局前到健軍町、健軍交番前、神水交差點的 13 班回送，在 `metro_runs.json` 裡是這條線的班次（`出庫1`–`出庫13`），從味噌天神前發車、逐站停；其餘回送照舊由遊戲自己的空車出入庫。

熊本市電的資料放在 `tools/fukuoka-map/kumamoto-tram/`，已併進地圖包：日本地圖的系統 `kumamotocity`（線 `A`、`B`），標準軌、
路面電車，在收購清單一起賣（A 先鋪，B 從辛島町鋪到上熊本）。指令都在 repo 根目錄跑：

```sh
# GTFS（熊本市交通局，CC BY 2.1 JP）：
#   https://api.gtfs-data.jp/v2/organizations/kumamoto-shiden/feeds/kumamotoshiden/files/feed.zip?rid=current，解到 <gtfs>
# 從 GTFS 與 OSM 重做暫存資料夾（kyushu.pbf 整份，不裁）。
python3 -I tools/fukuoka-map/build_kumamoto_tram.py <gtfs> /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/kumamoto-tram
# 只重排一天的班次（新的 GTFS、改了 RUN_ON 時；不讀 OSM）。
python3 -I tools/fukuoka-map/build_kumamoto_tram.py times <gtfs> tools/fukuoka-map/kumamoto-tram
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/kumamoto-tram RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

輸入的雜湊記在 `kumamoto_tram_sources.json`（2026-11-27 的 GTFS 與 kyushu.pbf sha256 `b44db297…42c9`）。

- **站、站名、每一班**：GTFS（A 26 站、B 28 站；平日、土曜、日祝三種，國定假日跑日祝）。每站取兩個月台（`<n>_1`、`<n>_2`）的中點。
- **軌道**：OSM 的 `railway=tram`（`BOX` 裡的熊本市內）。
- **熊本站前折返的班次延到田崎橋**（`RUN_ON`）：平日 18 班、日祝 2 班，原因見決策 1041 §3。
- **過夜**：`extract_fukuoka_runs.py` 的 `STABLED_AT`，A 22 組在交通局前（大江車庫）、B 9 組在上熊本（上熊本車庫）。
- **軌距、電、速度**：1,435 mm、DC 600 V 架空線、40 km/h，寫在線上當記錄。

## 長崎電氣軌道 1、3 號系統（決策 1102；5 號系統在包裡、先不賣）

長崎路面電車的資料放在 `tools/fukuoka-map/nagasaki-tram/`，已併進地圖包：日本地圖的系統 `nagasakitram`（線 `1`、`3`、`5`），標準軌、
路面電車，1、3 在收購清單一起賣（1 先鋪，3 從長崎站前鋪到螢茶屋）；5（`5 after 3`，從市役所到石橋）在包裡、畫在地圖上，
但還不賣：它中途走 1 的軌道、在平面穿過 1，遊戲還鋪不出來（決策 1102 §2）。營運者沒有公開 GTFS，資料讀營運者的路線頁與 PDF 表。指令都在 repo 根目錄跑：

```sh
# 從 OSM 重做暫存資料夾（kyushu.pbf 整份，不裁）；站序、站間分鐘、首末班與班距寫在工具裡（營運者 2026-02 的表）。
python3 -I tools/fukuoka-map/build_nagasaki_tram.py /tmp/fk/osm/kyushu.pbf tools/fukuoka-map/nagasaki-tram
# 只重排一天的班次（改了首末班或班距時；不讀 OSM）。
python3 -I tools/fukuoka-map/build_nagasaki_tram.py times tools/fukuoka-map/nagasaki-tram
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/nagasaki-tram RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

網址與 kyushu.pbf 的 sha256 記在 `nagasaki_tram_sources.json`。

- **站序、站間距離與分鐘**：營運者的路線頁、電停間距離表與所要分表（2026-02-18 改版；4 號系統停駛、2 號系統是表外的末班，都不鋪）。
- **站的位置**：OSM `railway=tram_stop` 的 `ref`（營運者的電停編號），兩向電停取中點；線的點每 5 m 補一點，電停吸到最近的線上（偏差 ≤ 8 m）。
  市役所 38 號（5 系統）與 45 號（3 系統）合成一個站名，各線站在自己的點上。
- **軌道**：OSM 的 `railway=tram`（`BOX` 裡的長崎市內）。
- **一天的班次是估計的**（`nagasakitram_times.json` 的 `estimated: true`）：照營運者公布的首末班與早、日中、晚的班距排，每天一樣。
- **過夜**：`extract_fukuoka_runs.py` 的 `STABLED_AT`，1 的 14 組在浦上車庫（浦上車庫）、3 的 6 組在螢茶屋（螢茶屋車庫）；5 沒有自己的車庫，晚上停市役所與石橋。
- **軌距、電、速度**：1,435 mm、DC 600 V 架空線、40 km/h，寫在線上當記錄。

## 鹿兒島市電 1、2 系統（決策 1119）

鹿兒島市電的資料放在 `tools/fukuoka-map/kagoshima-tram/`，已併進地圖包：日本地圖的系統 `kagoshimatram`（線 `1`、`2`），標準軌、
路面電車，1、2 在收購清單一起賣（1 先鋪，2 從高見馬場鋪到郡元，兩頭都是 1 的站）。營運者沒有公開 GTFS（gtfs-data.jp 只有它的公車），
資料讀營運者的路線圖 PDF 與各電停的時刻表頁。指令都在 repo 根目錄跑：

```sh
# 抓營運者的各電停時刻表頁（兩條線、三種日子），存進快取資料夾。
python3 -I tools/fukuoka-map/build_kagoshima_tram.py fetch /tmp/fk/kgs
# 從 OSM 重做暫存資料夾（kyushu.pbf 整份，不裁）；站序、站名與時刻表從快取讀。
python3 -I tools/fukuoka-map/build_kagoshima_tram.py /tmp/fk/osm/kyushu.pbf /tmp/fk/kgs tools/fukuoka-map/kagoshima-tram
# 只重排一天的班次（不讀 OSM）。
python3 -I tools/fukuoka-map/build_kagoshima_tram.py times /tmp/fk/kgs tools/fukuoka-map/kagoshima-tram
# 併進地圖包，再排進 metro_runs.json。
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/kagoshima-tram RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

網址、讀的日期與 kyushu.pbf 的 sha256 記在 `kagoshima_tram_sources.json`。

- **站序、站名**：營運者的路線圖（2026-08）。1 系統鹿兒島站前—谷山 25 站，2 系統鹿兒島站前—郡元 20 站（天文館通以北、郡元和 1 共站）。
  中文站名是本專案的（日文寫繁體、駅前寫站前）；顏色照路線圖：1 藍 #0888C4、2 紅 #E04C2A。
- **站的位置**：OSM `railway=tram_stop` 的 `ref`（營運者的電停編號，`;` 分開的兩個都算），兩向電停取中點，吸到最近的線上。
- **時刻表是真的**（`estimated: false`）：營運者每個電停的時刻表只寫到分。工具把各站的發車接成一班一班（站間取中位數、
  前後 −2／+3 分的窗、先到先配），終點到站時間是最後一站發車加反方向的平均站間；路線圖上有時間的站之間，時間照距離（加 200 m）攤開。
  平日、土曜、日祝三套（1：287、255、250 班；2：290、269、265 班）。
- **2 的郡元往回縮 200 m**（`END_BACK`）：OSM 的唐湊線在郡元勾上 1 的軌道，照畫的鋪，2 的郡元會橫過 1 的正線；
  縮到唐湊線上、離 1 的軌道約 180 m 的地方，遊戲在那裡給 2 自己的月台，站名仍是郡元，和 1 共站（`sharedEnds`）。
  試過 40 m、80 m、120 m，都還會壓到 1 的軌道（終點過去的延伸線）。
- **站間至少 30 秒**（`SHORTEST`）：只寫到分的時刻表會有前後兩站同一分發車，接成班時站間是 0 秒，遊戲的回送會倒退。
- **不鋪的**：郡元南側—中郡的連絡線（路線圖的 1860），真的 1 系統的出入庫與直通車走它，遊戲沒有這段軌道。
- **中途消失的班接到神田**（`ENDS_BETWEEN`）：平日 4 班 2 系統往南的車過了加治屋町就不在下一站的表上，接到神田（交通局前）結束；
  遊戲在路上沒有渡線讓它折返，停在線上會擋住後面整串。
- **出庫的班從中洲通發**（`STARTS_PAST`）：表上平日 14 班從市立病院前往北發（出庫的車），遊戲的機廠接在中洲通與市立病院前之間，
  從市立病院前發要先在路上折返，就改從中洲通發。
- **過夜**：`extract_fukuoka_runs.py` 的 `STABLED_AT`，1 的 28 組在谷山（谷山車庫，遊戲自己的）、2 的組在神田（交通局前）（交通局車庫）：
  接在 1 之後 13 組，整條 2（沒有 1 的遊戲）21 組。
- **1 在鹿兒島站前多出來的車一沒用就回谷山**（`BACK_EARLY`，`extract_metro_runs.sent_back_early`，決策 1119「後來」）：表上 1 的車到鹿兒島站前後真的改跑 2 或回庫，
  平日 08 時起多 8–11 輛；回谷山的空車改成在那輛車之後再也不會被用到的那一刻就開（平日 07:55–08:39 七班、19:12、20:38），不等收班。
- **軌距、電、速度**：1,435 mm、DC 600 V 架空線、40 km/h，寫在線上當記錄。

## 街道高度（`road_levels.dat`，決策 1223）

九州八縣的實測街道高度各自切成與決策 991 相同的 8 份地圖包資料夾（`fukuoka/road_levels.dat` 與 7 份 `fukuoka-<縣>/road_levels.dat`，各 11.5–25.9 MB，合計 118,527,606 個 `STRL` v2 格網），執行時由 `StreetLevelGrid.load` 依邊界無縫拼接（跨越縣界仍維持連續 5×5 混合與雙線性權重）：

```sh
python3 -I tools/fukuoka-map/build_fukuoka_road_levels.py build /tmp/kyushu-road-dem \
  --pack RailwayGameApp/Resources/MapPacks/fukuoka --qa-dir /tmp/jp-road-qa
```

- **資料階層**：優先取國土地理院 `dem1a_png`（z17 1 m LiDAR，博多／天神／熊本／鹿兒島等都會區），再補 `dem5a/b/c_png`（z15 5 m 裸地 DEM），無 5 m 處補 `dem_png`（z14 10 m DEM）；共覆蓋 `973,658` 條地面道路、`225,325.93 km`（DEM 命中率 `99.995%`）。
- **共用分段光柵化器**：由 [tools/real-world-population/road_levels_grid.py](../real-world-population/road_levels_grid.py) 以分帶（`BandedRoadRasterizer`）與稀疏 RLE 直接編碼，免除 17 GB 密集陣列記憶體配置並維持與 `build_slope_grid` 位元組完全一致。
