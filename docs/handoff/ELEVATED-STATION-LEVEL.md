# ELEVATED-STATION-LEVEL（專屬高架站站內軌道拉平）

## 進度

- 做了什麼：沒買的真實路線在專屬高架站內水平，兩側接坡道；iOS 已接上，Android 引擎同一套規則並上鎖。
- 已驗證：數字與測試清單在決策 2424 §2–§7。
- 下一步：PR #4526 的 CI 全綠後，由總控審合。

## 內容

- 派工：簡報 385，分支 `claude/project-thread-q287qs`，PR #4526，決策 2424。存檔 131、golden 79、GameCore 不動。這條工作串壓縮過 2 次，不再接新工作。
- 規則在 `Sources/GamePresentation/Map3DStationLevels.swift`，由 `realTracks` 套用；沒買線時的列車走 `realTracks` 鋪出的同一條軌道，不另外算高度。
- 改 `Map3DStationLevels.swift` 或 `Map3DRealTrains.swift` 時，Kotlin 的移植、兩邊的 24 組摘要、`Map3DStationLevelsEngineTest` 與 `Map3DStationsGroundTrainsEnginesTest` 的雜湊要一起改。

## 還留下什麼

- **已買的路線沒有改，等總控確認。** 月台段本來就會拉平；實測坡度造成的切除只有大阪 83 m²，其他站不到 1 m²。延長水平段會改到造價與行車時間，所以建議不動。
- Android App 還沒有把真實軌道引擎接進 3D 畫面。接的時候，`buildRealTrains` 的 `stationLandmarks` 要給該地圖的車站清單，預設是空的（不拉平）。
- 台鐵松竹有 72 m² 的橋面被切掉（0.19%），原因是一片長三角形擦到淨空底部，不是坡度。

## UNVERIFIED

iPhone 與 Android 手機上的畫面。總覽圖是 Linux 預覽工具畫的。
