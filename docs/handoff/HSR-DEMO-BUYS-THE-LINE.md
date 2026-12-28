# HSR-DEMO-BUYS-THE-LINE 交接（2026-12-29 台灣時間，雲端 session，第二手）

## 進度

- 做到哪：高鐵示範就是收購的高鐵（決策 2354），Swift、Kotlin 主程式、兩平台測試、更新小卡與三語文字都改了，晚上南港塞車修好了。**還有 2 支 Swift 測試紅**（`HighSpeedDemoDayTests`），其中一支的修法會動到別的地圖，等總控裁決。兩手各壓縮滿 2 次（累計 4 次），照規定停手。
- 已驗證：見「跑過的檢查」。
- 下一步第一個指令：`swift build --build-tests -Xswiftc -warnings-as-errors -j 3`，接著照「還紅的測試」往下。

派工簡報 #353／#354，決策 2354（#3733 已認領），分支 `claude/project-thread-i7wzji`，取代 #4440。存檔版本 131、golden schema 79 與三個 fixture 目錄都沒動。

## 已經定案（總控 2026-12-28）

1. 示範的行車控制關、票價照官方票價表（決策 325）、沒有城市請願、免月費；其他規則跟收購一致，全開。
2. 三條路線併成一條「台灣高鐵」、三座真實機廠、40 組：核准。
3. 傍晚六班南港往左營的回送提前：核准；條件是一般遊戲收購的高鐵（行車控制開）健檢要綠，**不可放寬預算**。

板橋 2 股改 4 股、一般遊戲收購的票價、收購線開行車控制變慢，都不在這張單。

## 找到的原因與修法（寫決策 2354 用）

1. **晚上南港塞車。** 南港只有 7 股月台加 10 股留置線，共 17 個位置；時刻資料的回送 22:53 以後才開始往南走，晚上最多有 22 組要停在南港，19:50 起車在站外排隊。`tools/real-timetables/extract_thsr_runs.py` 加了 `EVENING_RETURNS`（16:53、18:53、19:53、20:31、20:53、22:40）與上限 `MOST_AT_NANGANG = 16`，重產 `metro_runs.json`（只有這 6 班的時刻不同，載客車次不動）。Android 由 gradle 讀同一個檔。已經買下高鐵的存檔要按「更新至最新時刻表」才會換，小卡有寫。
2. **停站車停在中間的通過線**（決策 518 的規則失效）：**只找到原因，修法沒有提交。** `GameCore/Railway/RunSpacing.swift` 的 `freePlatformPath` 用「靠左行駛」的最短路去認通過線；高鐵的側線在正線左邊，認出來的反而是側線，車就從側線改去通過線。把那一行的 `keepingLeft: true` 改成 `false`（Kotlin `RunSpacingEngine.kt` 同一行）試過：
   - 示範停在通過線的停站從 230 次（約 547 次中）降到 32 次（541 次中），載客車最晚從 16 分變 14 分。
   - `GoldenScenarioTests` 24 支、`ReplayFixtureTests` 3 支（1 支跳過）、靠左、靠右、待避線與列車間隔的 GameCore 測試 72 支都通過。
   - 但**宜蘭線示範的世界變了**（一列車改走另一股），這張單要求它逐位元不變；Android `CurvesAndDepotsEnginesTest` 也有 2 支錄好的結果不同。所以退回，等總控決定：全面改、只在側線在正線左邊的車站改，或接受現況。
3. 測試原本以為示範是舊的三條路線：找月台的輔助、曲線測試（回送不載客，不和真實一天比）、結構比例、明信片、文湖線共站、台中截圖位置，都改成照收購的線，理由寫在各測試的註解。

示範的一天（seed 7，跑到隔天）：

| | 接手時 | 現在（改了回送） | 若再改認通過線（沒提交） |
| --- | ---: | ---: | ---: |
| 載客車最晚 | 116 分 | 16 分 | 14 分 |
| 晚 5 分以上 | 29 | 7 | 4 |
| 晚 30 分以上 | 15 | 0 | 0 |
| 列車重疊 | 3 對、共 56 分 | 0 | 0 |
| 停在通過線的停站 | 未量 | 230／約 547 | 32／541 |

開場的示範：202 班、40 組 12 節、1,794 條邊、15 站（含三座機廠：南港留置線 10 股、烏日 10 股、左營 30 股）、66 筆票價。

## 還紅的測試

| 測試 | 現象 | 線索 |
| --- | --- | --- |
| `HighSpeedDemoDayTests.testCallingSetsStandOnTheLoops` | 停站車停在通過線，旁邊的側線空著 | 就是上面第 2 點。改了認通過線之後還剩 16 個（多數是新竹北上每小時 23 分那班），原因還沒查 |
| `HighSpeedDemoDayTests.testItsSetsKeepToTheRealDay` | 約 20 次「逆著該走的軌道」（例如 482 分的 31 號車） | 已排除在中間站 1.5 km 內折返的車，剩下的還沒逐次查：可能是南北兩端折返或進出機廠，也可能真的逆行。沒查清楚前不可以放寬。同一天的重疊、過夜與誤點檢查都過 |

## 跑過的檢查

**VERIFIED**（雲端 Linux，Swift 6.4.4，最後的程式）：

- `swift build --build-tests -Xswiftc -warnings-as-errors`：0 警告。
- 通過的類：`HighSpeedDemoTests`（25）、`HighSpeedDemoIsTheBoughtLineTests`（6）、`Map3DPlatformClearanceTests`（3）、`Map3DStationExteriorsTests`（18）、`WenhuLineTests`（10）、`NetworkPostcardTests`（17）、`TRADemoTests`（18）、`RealLineAcquisitionTests`（21）、`WhatsNewTests`（9）。
- 稍早的編譯上，另外 24 個用到示範的類（3D 車站、壕溝、機廠、共用軌道等）也通過。
- 宜蘭線示範中、英兩份世界與改前逐位元相同。
- Android 完整 JVM 測試 5,530 支，1 支失敗：`RealLineDepot.swift` 的雜湊（只有註解變了）；更新雜湊後單獨重跑那一類通過。
- `check_terms.py --check`、`doc_numbers.py --check` 通過。

## 還沒做（全部 UNVERIFIED）

1. 上面兩支紅測試；總控對「認通過線」的裁決。
2. 一般遊戲收購高鐵的健檢（行車控制開，`ThsrSaleTests` 裡跳過的報告、預算在 `CheckupBudgets/Taiwan.swift`），約 40 分鐘。回送六班的核准以它要綠為條件。
3. `docs/decisions/2354.md`（五個角度、每項規則兩邊的值、雙平台稽核、開局時間與記憶體）、`docs/OVERVIEW.md` §4 高鐵示範欄（車門擁擠、車輛經濟、彈性派車、觀光改開）與出處（`HighSpeedDemo.newBuyersWorld`）。
4. 開局時間與記憶體單獨量一次。改前 19.9 秒、394 MB；改後只在機器忙的時候量過（26.1 秒、459 MB；另一次 35 秒、433 MB），不能當結論。
5. 雙平台五項抓蟲稽核（Y 軸正負、跨區夾限、空集合與單一元素、常數與尺寸、固定種子一致）還沒寫成表。
6. 苗栗、左營、台中看圖；Xcode 編譯與 iOS 畫面。
7. 都做完、CI 全綠後刪掉這個檔，回報總控。

雙平台稽核已知一處差異：沒有時刻資料時 Swift 的 `bought` 丟 `noTimetable`，Kotlin 回 `NO_HIGH_SPEED_RAIL`（它的銷售清單先濾掉了）；Android 目前沒有畫面呼叫 `HighSpeedDemoEngine.make`。

## 另外發現、不在這張單修

收購的高鐵，真實高架路段有 88%（3,806／4,316 個取樣點）在高架上。其餘約 23 km 變成隧道、7.5 km 變成路塹，多半是隧道之間的短橋，集中在里程 79–133 km（新竹到台中的丘陵）、24–34 km 與 176–188 km。一般遊戲收購也一樣。
