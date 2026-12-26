# NOBEOKA-STATION：延岡站＋encross 接入九州地圖（決策 2224）

派工簡報 #282。分支 `claude/project-thread-4mkuj7`，PR #4295（草稿）。實作的工作串上下文壓縮了 2 次，依規定停手，由新的工作串接著做完。

## 進度

- 做到哪：接入做完；總控核准方案 A（接續簡報 #295），Android 收購移植已在這張 PR 對齊成 Swift 的順序。由新的工作串接手完成。
- 已驗證什麼：見下面「驗證」。
- 下一步：等 CI 全綠，在討論議題完單回報（#282 與 #295 一起），交總控審合。

## Android 對齊（方案 A）

`RealLineAcquisitionEngineTest.swiftSource` 鎖住 `RealLineAcquisition.swift` 整個檔的 SHA-256，所以延岡的股道表一改就要一起更新。五股的位置與道岔層級兩邊本來就相同，只有排列順序不同；Kotlin 改成 Swift 的順序（東 11、西 5、東 17、23、29 m），拿掉 `NOBEOKA_BEFORE_2224`，第一組摘要由編譯過的 Swift 6.4.4 重算。細節在決策 2214 的「延岡站」一節。

`RealLineAcquisition.swift` 若又被別的 PR 改過，原始檔雜湊與第一組摘要都要重算，不可照抄 Kotlin 的輸出。

## 之後要注意

- 又有別的車站先合入時會在 `Map3DStationLandmarksTests` 的清單衝突：兩邊的條目都留，順序照 `Map3DLandmarkRegistryList.swift`。
- 素材那邊的配對 PR（只有文字）等這張合併之後再合。
- 和簡報不同的兩處：決策檔是 `docs/decisions/2224.md`，`doc_numbers.py` 在 `tools/golden-checks/`。

## 驗證

VERIFIED（雲端 Linux，Swift 6.4.4）：完整清單在決策 2224 §10 與 PR 說明。
- 併到 `12e5f61f`（含宜蘭站與 #4298）之後重編連測試零警告，重跑 `Map3DLandmarkRegistryTests` 8 項、`Map3DNobeokaStationTests` 3 項、`Map3DStationLandmarksTests` 的車站清單與延岡 2 項、`NippoLineTests` 4 項、`WhatsNewTests` 8 項：0 失敗。分支上的 `71f44d36`（總控帳號併入 `main` `0fb02eda`）和測過的版本只差 Android、文件與工具，`Sources/`、`Tests/` 相同。
- 併到 `36c80aa4`（川內站與奈良西大寺）之後重編連測試零警告，重跑同一批再加 `Map3DSendaiKyushuStationTests` 5 項、`testSendaiStandsOverTheKyushuShinkansen`：共 31 項，0 失敗；九州地標網格 50.04 MB，最滿的方格 30,695 面。
- 併到 `fab9f03a`（出水站）之後重編連測試零警告，重跑 `Map3DLandmarkRegistryTests`、`Map3DNobeokaStationTests`、`Map3DIzumiStationTests`、`WhatsNewTests`、`Map3DStationLandmarksTests` 的車站清單與延岡、出水、川內三項：共 27 項，0 失敗；九州地標網格 50.90 MB。
- 併到 `3aaaf2c5`（左營站）之後重編連測試零警告，重跑 `Map3DLandmarkRegistryTests`、`Map3DNobeokaStationTests`、`WhatsNewTests`、`NippoLineTests`、車站清單與延岡兩項：共 25 項，0 失敗；九州地標網格不變。再併 `8b0eae9e`（Android 海外目錄，沒有衝突）後重編零警告，`OverseasLineCatalogTests` 16 項 0 失敗。
- 併到 `49ebb8c8`（臺中站、C381、Android 地面引擎修正）之後重編連測試零警告，重跑 `Map3DLandmarkRegistryTests`、`Map3DNobeokaStationTests`、`WhatsNewTests`、車站清單與延岡兩項：共 21 項，0 失敗；九州地標網格不變。
- 併到 `5a940e16`（岡城跡等五座地標、東鐵綫列車、Android 列車引擎的鎖 #4324）之後重編連測試零警告，重跑同一批 21 項：0 失敗；九州地標網格 52.94 MB。
- Android 對齊：第一組摘要由接手的工作串用重編的 Swift 6.4.4 再算一次，3,411 列，和測試裡的值相同。前一條工作串在本機跑 `RealLine*`、`DataSourceCredits*` 等 131 項，全過。

UNVERIFIED：iOS 與 Android 建置、整套測試（看 CI）；完整的 Android 測試；iPhone 與 Android 實機畫面與幀數。

存檔版本（131）、golden schema（79）、三個 fixture 目錄、GameCore 都沒有動。
