# 東京・首都圈 Wave 1＋2（決策 1425）

從 repo 根目錄執行，僅需 Python 3 標準函式庫，可離線驗證。

```sh
python3 -I tools/tokyo-map/tokyo_wave12_contracts.py
python3 -I tools/tokyo-map/tokyo_wave12_contracts.py --summary
python3 -m unittest discover -s tools/tokyo-map -p 'test_*.py'
```

成功回傳 0，失敗回傳 1 並列出第一個錯誤。修改線別或範圍時，同步檢查 JSON、驗證器的預期站序和測試。

- `lines` 列出 4＋7 條規劃路線。`stations` 以區分大小寫的站號索引，238 筆含同站不同線。山手線末站接回首站。丸之內線支線 m03–m06 在中野坂上接 M06。京急本線用 KK00 作泉岳寺的合約代碼，對應 A07。機場線由 KK11 分出，另列 KK12–KK17。
- `interchanges` 採 WGS84 概略站心，成員彼此及與中心距離均須在 100 m 內。東京與品川另比對 PLATEAU 的 GSI 座標。押上與羽田各收一個範圍內站號，羽田以 KK17 為樞紐，KK16 第 3 航廈另列。
- `throughNodes` 雙向記錄泉岳寺、押上、澀谷與橫濱的直通。京成押上線 KS45、副都心線 F16、港未來線 MM01 僅代表邊界節點。
- `rollingStock` 和 `service` 為模擬規劃值。車種最高速度 60–130 km/h，編組依線別限制，1.5 分鐘 ≤ 尖峰班距 ≤ 離峰班距 ≤ 30 分鐘。實際班表、各區段限速與月台位置仍待查核。
- `plateau_stations` 保留[名古屋合約](../nagoya-map/nagoya_wave1_spec.json)的三站完整物件與出典。兩份資料的 `game.tokyo_pack_in_game` 均為 false。新橫濱僅列庫存。

## 就緒檢查（決策 1477）

```sh
python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py            # 一行摘要
python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --ledger   # 日文語音待錄清冊
python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --matrix   # 軌距、供電與直通相容矩陣
python3 -I -B tools/tokyo-map/tokyo_wave12_readiness.py --pending  # 大站、羽田與站點座標待定清單（JSON）
```

先跑上面的合約檢查，再讀 [tokyo_wave12_readiness.json](tokyo_wave12_readiness.json)、名古屋與京阪神 spec 的站名讀音，以及遊戲的 `TrackGauge.swift`、`CabAnnouncerPronunciation.swift`、`AirportCatalog.swift`（只讀）。任一項不合就回傳 1。解析 Swift 的兩個函式和[名古屋就緒檢查](../nagoya-map/nagoya_wave1_readiness.py)共用一份。

- `voice.readings` 是 187 個日文站名的平假名讀音。spec 沒有讀音欄，所以放在這裡；加站時要同時補讀音，否則報錯。`high`、`medium` 列出要特別小心的站和原因；町、ケ和讀音相套的站由規則找出。
- 同音不同字的站要列 high。別張地圖寫法相同、讀法不同的站也要列 high（目前是三田）。播報讀音表全遊戲共用一張，撞到時會報錯。
- 軌距與供電分三類，JSON 和程式各存一份。直通對象京成、副都心線、港未來線也登錄，四組直通的軌距和供電都要一致，兩邊的車都要能開進對方的線。
- `--pending` 只列 spec 沒定的欄位，不補任何座標或標高。

## 地圖包：範圍、四包與工具（決策 1839）

東京圈 1.1 的離線地圖包設定與建置工具。這裡只有設定、程式與測試，還沒有做出任何地圖檔。

範圍 [tokyo_region.json](tokyo_region.json)：北 36.10、南 35.05、西 138.95、東 140.45（南北約 117 公里、東西約 136 公里）。

| 包（`assetPackID`） | 框內的土地 | 放什麼 |
|---|---|---|
| 底包 `mappack-tokyo` | 東京都本土（23 區＋多摩） | 自己的三個檔＋全圖共用檔 `sharedFiles` |
| `mappack-tokyo-kanagawa` | 神奈川縣、靜岡縣（熱海、御殿場與箱根西側）、山梨縣（上野原、道志） | `basemap.pmtiles`、`buildings.pmtiles`、`road_levels.dat` |
| `mappack-tokyo-saitama` | 埼玉縣、群馬縣（西北角約 100 公尺寬的一小塊） | 同上 |
| `mappack-tokyo-chiba` | 千葉縣（東經 140.45 以西）、茨城縣（北緯 36.10 以南，取手、土浦） | 同上 |

- 歸屬寫在 [tokyo_packs.json](tokyo_packs.json) 的 `prefectures`。[tokyo_prefecture_cells.json](tokyo_prefecture_cells.json) 是用 OpenStreetMap 縣界量出的 0.01° 格子（105 × 150 格，© OpenStreetMap contributors，ODbL 1.0），每一格都屬於某一包；切瓦片時不在任何縣界內的歸最近的包。
- **每包上限 110 MB＝110,000,000 bytes**（十進位，算資料夾裡所有檔案在磁碟上的大小）。110 MiB 是 115,343,360 bytes，這裡用較嚴格的前者。`maxPackBytes` 可以寫得更小，寫得更大會報錯。

```sh
python3 -I tools/tokyo-map/validate_tokyo_packs.py                         # 只檢查設定
python3 -I tools/tokyo-map/validate_tokyo_packs.py <MapPacks>/tokyo        # 連同做好的四包（--ground：鐵道的檔可以還沒有）
python3 -I tools/tokyo-map/build_tokyo_ground.py all <WORK> --dry-run      # 會抓什麼、跑什麼、寫什麼
python3 -I tools/tokyo-map/build_tokyo_ground.py all <WORK> [<PACK>]
python3 -I tools/tokyo-map/build_tokyo_road_levels.py fetch <WORK>/gsi --urban-1m [--dry-run]
python3 -I tools/tokyo-map/build_tokyo_road_levels.py build <WORK>/gsi [--dry-run]
python3 -I tools/tokyo-map/measure_tokyo_prefectures.py <WORK>/admin4.pbf  # 縣界、每包的框和檔案一致嗎
```

- 有問題時驗證器回傳 1，逐條列出：超過上限、缺檔、空檔、放錯包、重複列名、地點出框或落在別的包、有縣沒人管。`build_tokyo_ground.py` 的最後一步 `check` 跑同一套檢查，超標就停。
- 建置步驟與[京阪神](../kansai-map/README.md)相同，邏輯在 [tools/map_pack_common/](../map_pack_common/README.md)。`WORK` 請放在倉庫外：關東與中部兩個抽取檔共約 1.2 GB。
- 單元測試不連網。CI 沒有裝 `numpy`、`osmium`、`shapely` 等套件，會略過其中 5 項（合成縣界切包、合成街道建置、切回京阪神）；裝了就會跑。
