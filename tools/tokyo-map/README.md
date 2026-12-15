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
