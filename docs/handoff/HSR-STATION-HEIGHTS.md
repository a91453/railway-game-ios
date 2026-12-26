# HSR-STATION-HEIGHTS：台灣高鐵高架車站照實地高度（派工簡報 #303，決策 2254）

## 進度

- **做到哪**：程式、Android 對拍、測試、決策與更新小卡都寫完，和主線 `5a940e16`合在一起重編過。
- **已驗證什麼**：決策 2254 §9。
- **下一步的第一個指令**：看這張 PR 目前 head 的 CI；紅了先修。

分支 `claude/project-thread-tsp0it`。存檔版本 131、golden schema 79 不動，`GameCore` 沒有改。這條線的對話壓縮過 2 次，依規則停手，剩下的由新的工作串或總控接。

## 還留下什麼

1. **CI 與合併**：等 CI 全綠後，由總控審查合併。
2. **放置檢查的基準**：和簡報 #304（決策 2255，路基）都可能動到；後合的那張要重算。這張量到的是不變（決策 2254 §9）。
3. **新竹（軌面離地 10.8 m）與雲林（12.0 m）是估計值**。補測到之後改 `HighSpeedStationHeights.stations`，同時改 Kotlin 的同一張表並更新雜湊。
4. **彰化、嘉義的現有模型**照離地 10 m 的橋面做，軌道變高後屋頂被切掉一部分（決策 2254 §4），等兩站的新模型接進來。
5. （已修，決策 2275）**沒買高鐵時，新竹、苗栗、彰化、雲林、臺南、桃園附近查不到列車走的線**（以車站為中心、半徑 700 m 的場景量到的；軌道與高架另外畫，不受影響）。`Map3DRealTrains.stretches` 只補了跨兩個以上 4 km 視窗的直線（決策 2244 §3），線形點落在相鄰視窗、又都離場景超過 400 m 時仍會漏。原本就有，這張 PR 沒有改。
6. **高鐵臺南站的新模型**（決策 2249）還沒接。接的時候軌面離地 12.5 m，照模型的實際高度再核對一次。

## 改表時要一起動的地方

- `Sources/GamePresentation/RealWorldDemoGround.swift` ↔ `Android/…/RealWorldDemoGroundEngine.kt`
- `Sources/GamePresentation/Map3DRealTrains.swift` ↔ `Android/…/Map3DRealTrainsEngine.kt`
- 雜湊：`DepotTracesGroundAndTokyoEnginesTest.kt`、`Map3DStationsGroundTrainsEnginesTest.kt`

## UNVERIFIED

iPhone 與 Android 實機畫面、iOS 建置。
