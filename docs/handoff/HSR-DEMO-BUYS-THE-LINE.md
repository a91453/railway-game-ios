# HSR-DEMO-BUYS-THE-LINE 交接（2026-12-28，雲端 session）

## 進度

- 做到哪：高鐵示範改成「全台灣新遊戲裡免費收購高鐵」，Swift 與 Kotlin 主程式都改完、編譯通過；測試只改了一部分，**還有紅的**。這個 session 壓縮滿 2 次，照規定停手，換人接。
- 已驗證：`swift build --build-tests -Xswiftc -warnings-as-errors` 0 警告；`:app:compileDebugKotlin` 通過；宜蘭線示範（中、英兩份世界）與改前逐位元相同；相關 Swift 測試跑過一輪，紅綠見下表。
- 下一步第一個指令：`swift build --build-tests -Xswiftc -warnings-as-errors`，再從 `HighSpeedDemoTests.Tracks.init`（第 74 行）修起，一處修好四支測試。

派工簡報 #353，決策 2354（#3733 已認領），分支 `claude/project-thread-yikaja`。存檔版本、golden schema 與三個 fixture 目錄都沒動。

## 已經定案（總控 2026-12-28）

1. 行車控制：示範維持關（第一天約 9 秒對 390 秒，沒發車都是 0，誤點 8 對 25）。
2. 票價：示範維持官方票價表（決策 325）；一般遊戲收購仍是里程票價。
3. 靠左行駛、彎道限速、真實車長、寫實營運、車門擁擠、車輛經濟、彈性派車、潮汐需求、閉塞區間：跟收購一致，全開。
4. 三條路線併成一條「台灣高鐵」、三座真實機廠、股道數、40 組、城市請願關、免月費：核准。

一般遊戲收購高鐵開行車控制變慢，由總控另外追蹤，不在這張單修。

## 做法

- `HighSpeedDemo.bought(in:railways:…)` 蓋午夜的世界：新遊戲（寫實規則）加上收購價，`RealLineAcquisition` 收購高鐵，付完剛好剩新遊戲的起始資金；`make` 再跑到 05:30 讀入地面人口、07:00 開場。
- `RealLineLaying.waivesMonthlyFee`（預設關）只給示範用。`gameSharesCorridors`、`gameDepotsOnRealTracks` 是一般遊戲與示範共用的預設值，兩邊不會走散。
- Kotlin 同一套：`HighSpeedDemoEngine.bought`／`make(host, source, eventSeed)`，`source` 的環境要包一層 `FreeOfMonthlyFee`。
- 刪掉的是只有舊高鐵示範用的常數、`spec`、`realDepots` 與苗栗的分支。通用引擎選項（`fares`、`depotLeads`、`outerIslandPlatforms`、`heightFit`、`RealDepot` 的 `sidings`／`lines`／`trackLength`）現在沒有示範在用，先留著，沒有刪共用原語。

## 還紅的測試（跑過一輪，都還沒修）

| 測試 | 現象 | 線索 |
| --- | --- | --- |
| `HighSpeedDemoTests.testEveryLegKeepsToItsWaysTrack`、`HighSpeedDemoDayTests.testCallingSetsStandOnTheLoops`、`ThsrExpressThroughAndSpeedTests.testHighSpeedDemoExpressPassesOnThroughTracks`、`DemoSightsAndTransfersTests.testTheHighSpeedDemoHasItsSightsAndTransfers` | 同一處：`HighSpeedDemoTests.swift:74` 找不到月台 | 測試輔助 `Tracks` 以為每段路的第一條邊就是起站月台，收購的線不是這樣 |
| `HighSpeedDemoIsTheBoughtLineTests.testItsStationsAndTracksAreTheBoughtLines` | 車站的 `transferPoints` 不同（南港 0 對 53），第一個差異就在這裡，後面還沒比 | 轉乘點可能是讀地面時才填，`bought` 是讀之前的世界；先確認開場後的示範有沒有值，沒有就是真的缺，不可以只把比對拿掉 |
| `HighSpeedDemoTests.testWithCurveLimitsTheSetsKeepToTheRealDayAsWell` | 27 號車 699 對上限 654 | 還沒查原因；不可放寬上限來過 |
| `NetworkPostcardTests`（三條路線並排、圖例） | 示範現在只有一條路線，之後索引超界讓整支測試中止 | 斷言假設舊的三條路線；路網明信片另有 PR #4435 在改，先對過再動 |

綠的：`HighSpeedDemoBatchTests`、`HighSpeedDemoDepotFitTests`、`TRADemoTests`（18）、`RealLineAcquisitionTests`（21）、`GameLauncher*Tests`（26）、`ThsrDemoPlatformsAndViaductDeckTests`、`Map3DHSRStudioStationTests`、`Map3DMiaoliHSRStationTests`、`SingleTrackLengthTests`、`RealWorldLoadingTests`、`RealLineRunningSideTests`。

`HighSpeedDemoLiujiaRiverTests` 刪了：示範不再有六家基地。

## 還留下什麼

1. 上表的紅測試；其他用到示範的 3D 與報告測試還沒跑（`Map3DStationExteriorsTests`、`Map3DInterchange*`、`Map3DTrench*`、`Map3DRoadBridge*`、`Map3DOpenEveryStartTests`、`RunTimeRealismReportTests`、`TrafficControlTimingReportTests` 等）。
2. Android 測試還沒改，現在**編不過**：`HighSpeedDemoAndJoiningEnginesTest`（原始碼雜湊、常數、`thsr` golden、缺資料）、`CatalogsAndRealLineDemoSpecTest`（`RealLineDemos.highSpeed`）、`RealLineAcquisitionEngineTest`（`RealLineAcquisition.swift` 雜湊）。要新增「示範＝收購」的 JVM 測試，寫法可沿用 `AndroidRealLineSourceTest.theHighSpeedRailIsBoughtOnTheWholeOfTaiwan`。之後跑完整 JVM 測試。
3. `HighSpeedDemoEngine.make` 目前沒有 App 畫面在呼叫（只有 `GameLauncherEngine.openHighSpeedDemo` 收一個 `make`），接手時確認 Android 入口要不要在這張單接上。
4. `StartView.swift` 的示範說明（約 245、560 行，不再提三種停站路線）三語與 Android、更新小卡、`tools/geojson-export`（`HighSpeedDemo.realDepots`）、`docs/OVERVIEW.md` §4、`docs/decisions/2354.md`（每項規則列兩邊的值）。
5. 苗栗、左營、臺中車站看圖；改後開局時間與記憶體單獨重量；雙平台抓蟲稽核。

## 量到的數字（雲端 Linux debug，seed 7）

| | 改前 | 改後 |
| --- | --- | --- |
| 開局 `make` | 19.9 s | 26.1 s（與別的工作同時跑，要重量） |
| 記憶體峰值 | 394 MB | 459 MB（同上） |
| 路線／編組／機廠／車站 | 3／35／4／16 | 1／40／3／15 |
| 軌道邊數 | 1,219 | 1,794 |
| 板橋／南港／左營月台 | 4／6／8 | 2／7／7 |

收購的高鐵板橋只有 2 股，實際是 4 股；一般遊戲本來就這樣，已請總控知悉，不在這張單修。

UNVERIFIED：全部 iOS 畫面、Xcode 編譯、Android 測試與畫面、完整測試套件。
