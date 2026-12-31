# 實景鐵道以 OSM 為準

App 的實景鐵道（`RailwayGameApp/Resources/RealRailways/track_lines.geojson`、`track_stations.geojson`）的路線、站名、顏色、畫的順序是作者 `Railway/` 網站的原檔（交通部 TDX，私有參考 `581db83` 的 `Railway/site_archive_clean/data/`，自 `2db0c5a` 沒有改過），**線形以 OpenStreetMap 為準**（決策 151，2026-10-11 作者：「既然底圖都是了就線形以 OSM 為準」）：

- `match_osm.py`：讀和底圖、水域、分區同一份 osmtoday 整包檔（pyosmium），把每條線沿 OSM 的軌道重畫，車站移到線上；
- `osm_exceptions.json`：刻意保留 TDX 線形的路段，以及兩個原檔的 sha256。

```sh
pip install osmium
curl -LO https://osmtoday.com/asia/taiwan.pbf
python3 tools/real-railways/match_osm.py taiwan.pbf \
  <railway-reference-private>/Railway/site_archive_clean/data/track_lines.geojson \
  <railway-reference-private>/Railway/site_archive_clean/data/track_stations.geojson \
  tools/real-railways/osm_exceptions.json \
  RailwayGameApp/Resources/RealRailways/track_lines.geojson \
  RailwayGameApp/Resources/RealRailways/track_stations.geojson
```

## 怎麼對到 OSM

照參考庫 `Railway/rail-reference/regions/taiwan/source/rail-3d/physical/topology.js` 的原則：軌道靠共用的節點相接，不靠座標接近合併。

1. **軌道**：OSM 的 `railway=rail|subway|light_rail|monorail|tram|narrow_gauge`，不含側線、站場、支線、渡線（`service=siding|yard|spur|crossover`），也不含名字寫著已崩塌、已廢的線。每條軌道用參考的 `railwaySystem`（營運者、路網、名稱、軌距）判斷屬於哪個系統；沒有標的月台線（參考也說「月台線常省略 operator/gauge」）同種類的系統都能用。
2. **錨點**：沿原線每 2 km 一個，吸到 80 m 內的軌道上（軌道每 20 m 補一點，隧道裡 OSM 的節點常相隔一百多公尺）。
3. **兩個錨點之間**：在那個系統的軌道上找最便宜的路，每段的成本是長度 ×（1 +（離原線的距離 ÷ 15 m）²），所以會留在原線那一側的雙線、不會跑到別條線。每一段接在上一段的終點，雙線只走其中一條（渡線不算）。
4. **檢查**：一段離原線超過 100 m、長度差太多，或附近沒有軌道，就保留原線並列在輸出裡；沒有軌道的那一段會切成每 200 m 再試，只有真的沒有軌道的那一小截保留。結果用 Douglas–Peucker 1 m 簡化，小數 6 位（約 0.1 m）。原本首尾相接的線，新的也接在同一點。
5. **車站**：同一系統、同名的車站（一站多條線各有一筆）一起移到那個系統的新線上最近的一點，60 m 內才移，否則留在原處。

## 只重畫一條線（`--only`，決策 650）

在指令最後加 `--only <lineKey>`（例如 `--only 'tra_sched|縱貫線南段'`）只用這份整包檔重畫那一條線，其他線與車站照輸出檔原本的樣子（它們原本那份整包檔），不跟著別處 OSM 的小編輯一起漂；車站只有離這條線比離別條線近的才移。兩個 `osm` 欄位保留原本的日期，多一個 `redrawn` 列出哪條線用哪一天的資料重畫。

2026-11-08：台南地下化第一階段 2026-10-17 通車，OSM 把地面線改成 `railway=disused`、地下的正線是 `tunnel=yes`，所以用 osmtoday 2026-11-08 下載的整包檔（OSM 資料到 2026-11-06）只重畫縱貫線南段：只有大橋到保安之間（北緯 22.934–23.016）變了，最多 37 m；臺南站移 35.6 m 到地下站上（離 OSM 的站點 4.5 m），高雄站 5.1 m，保安、岡山各 0.2 m 內。整條重跑的話別的線也會動 5–19 m（台北、新竹、山線、海線、高鐵南港等，OSM 這一個月的編輯），而且 `track_lines` 一動，高鐵機廠、高鐵月台、站型這些工具都要重跑，所以這次沒有做（`docs/decisions/650.md`）。

## 2026-10-11 的結果

整包檔 osmtoday.com 2026-10-10 下載（OSM 資料到 2026-10-08；軌道最新的編輯 2026-10-03）：4,626 條軌道。79 條線中，原線離新線的中位數多半 0–5 m，最多的是高捷紅線 77 m（草衙–機場，原本手動修正的那段）、林鐵本線 76 m（獨立山一帶）、高捷橘線 42 m、北迴線 41 m、機捷 39 m。549 個站點移到線上，中位數 4 m、最多 57 m。

**保留原線的地方**（輸出會列出）：

- 林鐵本線的多林一帶（約 49.5–50.5 km）：`osm_exceptions.json` 的 `afr-main-duolin`。OSM 在這裡只有「阿里山森林鐵路登山本線 (已崩塌舊線)」的多林隧道（way 340255673），離現行線最多 90 m；TDX 的才是現行路線。作者決定只保留這一段。
- 高鐵南港端約 1.4 km、左營端約 1 km：TDX 的線畫進車輛基地，OSM 那裡只有站場的股道（`service=yard`）。
- 林鐵嘉義站的頭 200 m：OSM 站內的林鐵軌道沒有標，離原線 120 m 以上。
- 板南線一段 12 m 的短線（太短，不對）。
- 不在線上 60 m 內、留在原處的車站：台鐵車埕、高鐵板橋、機捷機場第一航廈。

原本 `osm_patches.json` 手動修正的三段（高捷紅線草衙–機場、高捷橘線鹽埕埔、林鐵祝山線的髮夾彎）由這次的比對自動涵蓋：三段修正點到新線的距離都在 2.5 m 以內，所以修正檔與 `apply_osm_patches.py` 退休。

## 新增一段例外

只有 OSM 確定過時或標錯（在衛星影像上確認過），才在 `osm_exceptions.json` 加一段：`from` 與 `to` 是原線上的兩點，之間保留 TDX 的線形；`middle` 是中間的一個原線頂點，`RealRailwaysTests` 檢查打包的線經過它。其他時候改 OSM 本身，再重新產生。

## 橋與隧道（決策 279）

`extract_structures.py` 從參考庫已經判好的結構抽出台鐵、高鐵、林鐵與捷運、輕軌營運線在橋梁、高架與隧道上的路段，寫成 `RailwayGameApp/Resources/RealRailways/rail_structures.json`（每段標系統）。示範地圖的軌道與沿真實鐵路描的軌道照它決定每段離地多高（`TrackRise` 的 `carried`）。

```sh
R=<railway-reference-private>/Railway/rail-reference/regions/taiwan/source/rail-3d/physical
python3 tools/real-railways/extract_structures.py "$R/network.json" "$R/metro-network.json" "$R/level-profiles.json" \
  RailwayGameApp/Resources/RealRailways/rail_structures.json
```

讀的是參考庫的新版 `Railway/rail-reference/regions/taiwan/`（2026-10-18 以 `taiwan-rail-reference-clean/` 加入，11-16 併入 `rail-reference/`；第一次是讀舊的 `Railway/site_archive_clean/`，產生 `tra_structures.json`，只有台鐵）。

- 輸入：`network.json`、`metro-network.json`（參考網站的 OSM 軌道與捷運軌道）與 `level-profiles.json`（每條軌道的結構：OSM 的 bridge／tunnel，沒有標的地方用內政部國土測繪中心「臺灣鐵路」「高速鐵路」「捷運」補上）。工具先確認兩個網路檔的 sha256 就是 `level-profiles.json` 當初用的那兩份。
- 輸出：`system` 是 `tra_sched`、`thsr_sched`、`afr_sched`，或捷運與輕軌的 `mrt`（台北捷運，含環狀線）、`tymc`（桃園機捷）、`ntdlrt`（淡海輕軌）、`ntalrt`（安坑輕軌）、`sanying`（三鶯線）、`krtc`（高雄捷運與環狀輕軌）、`tmrt`（台中捷運），沒有 `service` 標籤、結構是 bridge 或 tunnel 的軌道，各一段折線（小數 6 位）。2026-10-18（參考 `058f833` 的 `rail-reference/regions/taiwan`）：1,925 段；台鐵橋 1,040、隧道 242，高鐵橋 431、隧道 147，林鐵橋 28、隧道 37。2026-10-21 加上捷運與輕軌（同一份參考），共 2,430 段：北捷橋 157、隧道 187，機捷 52、20，淡海 4、0，安坑 38、8，三鶯 5、0，高捷 12、6，中捷 16、0；前 1,925 段和之前逐位元相同。
- 快照之後 OpenStreetMap 才更正的地方寫在 `osm_corrections.py`，`extract_structures.py` 與 `extract_tracks.py` 寫檔前都會套用；對現有的兩個檔單獨跑一次：`python3 -I tools/real-railways/osm_corrections.py RailwayGameApp/Resources/RealRailways`（重跑不會再改），用 `--check` 可只檢查不寫檔（決策 2460）。決策 2298：臺中捷運綠線在北屯總站前的最後 576 m 不再是高架（中捷橋 16 → 15，共 2,429 段）。決策 2398 只動 `rail_tracks.json` 的高度，不增減頂點（`rail_dispatch.json` 用頂點編號指軌道）：環狀線中原—橋和—中和的上下兩層，與 5 條短隧道的洞口。整條離地 3 m 以上的 `t` 是山岳隧道（平坦地圖沒有山），不是高架，不要改成 `b`。
- 授權：OSM 的部分依 ODbL 1.0，國土測繪中心的部分（「臺灣鐵路」73220、「高速鐵路」73221、「捷運」73222）依政府資料開放授權第 1 版；遊戲的資料來源畫面都有標示（`DataSourceCredits` 的 `openStreetMap`、`nlsc`）。

## 同一股軌道畫了兩次（決策 2417、2443）

`duplicate_ways.py` 分辨「同一股畫了兩次」和「真的雙線，只是畫得太近」。`extract_tracks.py` 寫檔前會套用；也可以對現有的檔單獨跑：

```sh
T="python3 -I tools/real-railways/duplicate_ways.py"
$T --report RailwayGameApp/Resources/RealRailways   # 列出每一對與留下的理由、同深度的隧道交叉
$T --check  RailwayGameApp/Resources/RealRailways   # 有重複、或多了沒登記的隧道交叉就失敗（CI 會跑）
$T --write  RailwayGameApp/Resources/RealRailways   # 拿掉重複的，班次改走留下的那條；沒有就不寫檔
```

- 先找同系統、2 m 內連續 200 m 以上的兩條 way。這只是候選：OSM 常把雙線畫成相距 2–3 m，疊式的捷運隧道更是上下重疊。
- 每一段都是另一條的同一段（點對點相同）的 way，不論多短也是候選（決策 2443：三貂嶺 144 m、二水 38 m 就是這樣，已拿掉）。
- 整條都貼著、同類、同高、沒有接到自己的軌道、不是會車線、兩條上的車不是一來一往、班次也搬得過去，**全部成立**才刪。
- `rail_dispatch.json` 用 way 編號加點的序號記班次，刪 way 時一起改；`rail_structures.json` 的同一條也拿掉。重抽 `rail_structures.json` 之後要再跑一次 `--write`。
- 一長串接續的 way 整段被重畫時不會自動刪（和雙線的接法一樣），要看 `--report` 判斷。
- 測試：`python3 -I -B -m unittest discover -s tools/real-railways -p 'test_*.py'`。

## 授權

線形與車站位置來自 OpenStreetMap：© OpenStreetMap 貢獻者，依 ODbL 1.0 使用。遊戲的資料來源畫面（`DataSourceCredits`）已經標示，產生的 `track_lines.geojson`、`track_stations.geojson` 依同一授權在本 repo 提供。

---

以下是 2026-10-05 第一次比對的紀錄（那時以網站原檔為準，只修正三段）。

## 2026-10-05 的比對

方法：從 Overpass API（maps.mail.ru 鏡像）下載台灣所有 `railway=rail|subway|light_rail|tram|monorail|narrow_gauge` 的 way（OSM 資料時間 2026-10-05 11:32–11:42 UTC），沿 App 每條線每 25 m 取一點，量到最近一條同類軌道的距離（台鐵對一般鐵路、高鐵對 `highspeed=yes`、林鐵對 762 mm 軌距、捷運與輕軌對都市軌道）。

| 系統 | 中位數 | 最大 | 結果 |
| --- | --- | --- | --- |
| 台鐵 16 條 | 0 m | 29 m | 網站本來就取自 OSM，一致 |
| 北捷 9 條 | 0–5 m | 28 m | 一致 |
| 機捷、淡海、安坑、三鶯、台中綠線、高雄環狀輕軌 | 1–2 m | 5–25 m | 一致 |
| 高鐵 | 1.5 m | 24 m | 一致；左營附近一段 OSM 沒有標 `highspeed=yes`，改量到最近的軌道 |
| 高捷紅線 | 3 m | 78 m | **修正**：草衙–高雄國際機場 |
| 高捷橘線 | 3 m | 43 m | **修正**：鹽埕埔 |
| 林鐵祝山線 | 1 m | 55 m | **修正**：祝山下方的髮夾彎 |
| 林鐵本線 | 2 m | 約 120 m | 不修正，見下面 |

三段修正都先在 Esri World Imagery 衛星影像上疊圖確認：高捷兩段的 OSM 隧道沿著街道到車站，網站的線形抄了近路；祝山線的 OSM 沿著影像上看得到的路基。修正的點取自同一條相連的 OSM 軌道（雙線的捷運取其中一條，離中心線幾公尺），兩端接在原線離 OSM 不到 2 m 的地方。

**不修正的：**

- 林鐵本線多林一帶：OSM 在那裡只有「阿里山森林鐵路登山本線 (已崩塌舊線)」的多林隧道（仍標為 `railway=narrow_gauge`），網站（交通部 TDX）的線是現行路線，OSM 反而過時。
- 林鐵本線獨立山一帶 40–100 m 的幾處小偏差：沒有逐段用影像確認，保留原檔。
- OSM 有、App 沒有畫的：糖業鐵路、舊山線、花蓮臨港線與臺中港線（貨運）、北迴線的新永春隧道（OSM 的新舊兩座都標成正線，原檔走永春隧道）、機場航廈電車、義大單軌、草衙道電車，以及萬大線的施工路段與各系統機廠、尾軌的短線。都不是一般客運路線，或是同一條線的另一條軌道。


## 離官方的鐵路多遠（2026-10-21）

`measure_osm_offset.py` 量 App 打包的 `track_lines.geojson`（沿 OSM 重畫的）離內政部國土測繪中心「臺灣鐵路」（data.gov.tw 73220）與「捷運」（73222）多遠：每條線每 20 m 一點，量到同一種鐵路的官方線段，逐線列中位數、90%、95%、99%、3 m 內與超過 10 m 的比例、平均位移，以及連續 200 m 以上超過 10 m 的路段。只用 Python 標準庫；讀 shapefile 與 TM2 反投影照參考庫的 `scripts/build_rail_structures_official.mjs`。

```sh
curl -sSL -o rail.zip 'https://opdadm.moi.gov.tw/api/v1/no-auth/resource/api/dataset/299841E1-714A-40BA-AF4B-D6527EEA2A41/resource/801DECA5-E75E-40A4-816C-1BD6A1F322C9/download'
curl -sSL -o mrt.zip 'https://opdadm.moi.gov.tw/api/v1/no-auth/resource/api/dataset/159E4D93-A053-4382-A6BD-9DE6B5C4E19F/resource/9D9CF5D4-EEA3-4E1C-ACB0-ECDBBA27C713/download'
unzip -q rail.zip -d rail && unzip -q mrt.zip -d mrt
python3 -I tools/real-railways/measure_osm_offset.py RailwayGameApp/Resources/RealRailways/track_lines.geojson \
  rail/RAIL_*.shp mrt/MRT_*.shp report.json
```

「高速鐵路」（73221）放在 tgos.tw，台灣以外連不上（403）；在台灣下載 `HSRAIL_*.zip` 後，把 `HSRAIL_*.shp` 加在後面就會一起量。官方的檔與 `report.json` 不進 repository。結果與建議在 `docs/research/OSM_OFFSET_2026-10-21.md`（2026-10-21：`RAIL_1150409`、`MRT_1150409`，1,319 km，中位數 2.2 m，95% 在 8.9 m 內，超過 10 m 的 3.8%）。

## 城市線每站股道斷面（TRACKCOUNT-STUDY，2026-11-05）

`urban_tracks_extract.py` 從同一份整包檔取台北、新北、桃園一帶的軌道（含側線、渡線、站場）、月台與道岔節點，`urban_track_sections.py` 在 8 條可收購城市線的每一站（先移到 600 m 內同名的 OSM 車站點）沿線前後 ±150 m 每 10 m 切一刀 120 m 寬的橫斷面，數這條線自己的股道與月台，並把附近的側線、渡線、道岔歸到最近的站。結果寫在 `docs/research/URBAN_TRACK_LAYOUT_2026-11-05.md`。只給研究用，App 不讀。

```sh
python3 -I tools/real-railways/urban_tracks_extract.py taiwan.pbf north.pkl
python3 -I tools/real-railways/urban_track_sections.py north.pkl [tymc:A]
```

## 可收購路線的高度（HEIGHT-STUDY，2026-11-05）

`line_heights_osm.py` 從同一份整包檔取全台正線 way（不含 `service=siding|yard|spur|crossover`）的 `bridge`／`tunnel`／`layer`／`level` 與車站點；`line_heights_summary.py` 讀 `LineHeightReportTests`（`LINE_HEIGHT_REPORT=1`）印出的 `HEIGHT_*` 行，逐條線列出遊戲的型式與離地高度對 `rail_tracks.json`、`rail_structures.json`、OSM 標籤的差異。結果寫在 `docs/research/LINE_HEIGHTS_2026-11-05.md`。只給研究用，App 不讀。

```sh
LINE_HEIGHT_REPORT=1 swift test --skip-build --filter LineHeightReportTests > report.log 2>&1
python3 -I tools/real-railways/line_heights_osm.py taiwan.pbf osm_heights.pkl
python3 -I tools/real-railways/line_heights_summary.py report.log osm_heights.pkl
```
