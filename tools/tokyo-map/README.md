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
