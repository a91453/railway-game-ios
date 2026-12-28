# HSR-DEMO-BUYS-THE-LINE 交接（2026-12-29 台灣時間，雲端 session，第三手）

## 進度

- 做到哪：高鐵示範就是收購的高鐵（決策 2354），Swift、Kotlin 主程式與兩平台測試都改完，之前紅的 2 支測試修好了，一般遊戲收購高鐵的健檢也綠了。**剩量開場時間與記憶體、健檢取樣、看圖，以及寫決策檔。** 三手各壓縮滿 2 次（累計 6 次），照規定停手。
- 已驗證：GameCore 全部 346 類 2,864 支、Android 完整 JVM 5,546 支都是 0 失敗；細節見「跑過的檢查」。
- 下一步第一個指令：先看 PR 的 CI；綠的話照「還沒做」第 1 項量開場時間。

派工簡報 #353／#354／#355，決策 2354（#3733 已認領），分支 `claude/project-thread-yhou33`，取代 #4441（再之前是 #4440）。存檔版本 131、golden schema 79 與三個 fixture 目錄都沒動。

## 已經定案（總控 2026-12-28）

1. 示範的行車控制關、票價照官方票價表（決策 325）、沒有城市請願、免月費；其他規則跟收購一致，全開。
2. 三條路線併成一條「台灣高鐵」、三座真實機廠、40 組：核准。
3. 傍晚六班南港往左營的回送提前：核准；條件是一般遊戲收購的高鐵（行車控制開）健檢要綠，不放寬預算。**已經綠了。**
4. 停站車停在通過線：只對高鐵類的路線修；宜蘭線示範逐位元不變，Golden、Replay 與 Android 錄好的結果不變。**已照做。**

板橋 2 股改 4 股、一般遊戲收購的票價、收購線開行車控制變慢，都不在這張單。

## 找到的原因與修法（寫決策 2354 用）

1. **晚上南港塞車。** 南港只有 7 股月台加 10 股留置線，共 17 個位置；時刻資料的回送 22:53 以後才開始往南走，晚上最多有 22 組要停在南港，19:50 起車在站外排隊。`tools/real-timetables/extract_thsr_runs.py` 加了 `EVENING_RETURNS`（16:53、18:53、19:53、20:31、20:53、22:40）與上限 `MOST_AT_NANGANG = 16`，重產 `metro_runs.json`（只有這 6 班的時刻不同，載客車次不動）。Android 由 gradle 讀同一個檔。已經買下高鐵的存檔要按「更新至最新時刻表」才會換，小卡有寫。
2. **停站車停在中間的通過線**（決策 518 的規則失效）。`GameCore/Railway/RunSpacing.swift` 用「靠左行駛」的最短路去認通過線；高鐵的側線在正線左邊，認出來的反而是側線，停站車就從側線改去通過線。高鐵類的路線（`runsOnAHighSpeedLine`）改用不分左右的路去認（`throughPath`、`isPassingLoop`）。
3. **側線空出來了，車還是往通過線去。** 前車占著側線時先改派通過線，前車開走後沒有再看一次。`isKeptOffItsLoop` 讓高鐵的車在路上重新檢查，側線空了就回去。
4. **讓車讓太久。** 決策 228 會把前車留在這一站，讓後面比較快的車先過；但時刻表排的是在下一個停車站超車（例如 22 號車被留在新竹 3 分鐘等 24 號車，時刻表其實是在桃園超車）。`isPassedAtItsNextCall`：高鐵的車下一站停得進側線，而且在這裡等的損失比較大，就先走。這也是 `testWithCurveLimitsTheSetsKeepToTheRealDayAsWell` 紅的原因，那支測試沒有改。
5. **「逆著該走的軌道」18 次不是逆行。** 全部在左營站外的渡線（邊 1628）與左營機廠的聯絡線（邊 1459），是端點折返與進出機廠。`HighSpeedDemoDayTests` 的 `hasNoOtherWay` 只排除「除了這條沒有別的路可走」的情形，其他照舊要是 0。
6. 規則 2 到 4 只在高鐵類路線、行車控制關的時候起作用，一般遊戲（行車控制開）的行為不變。宜蘭線示範的待避線其實有同樣的認錯情形，照總控裁決留著不動。
7. 測試原本以為示範是舊的三條路線：找月台的輔助、曲線測試、結構比例、明信片、文湖線共站、台中截圖位置，都改成照收購的線，理由寫在各測試的註解。

**改過判定的一支測試，審的人請特別看：** `ThsrExpressThroughAndSpeedTests` 檢查「不停站的車不可以在站裡停下來」，現在不算時刻表的空車回送。21 號車（空車）在嘉義站外等 1 到 2 分鐘，因為前面 20 號車占著北上唯一的月台，而這些空車的時刻是我們排的，本來就趕不上。它仍然要走通過線，那一項檢查照樣包含空車；載客車的檢查沒有放寬。

示範的一天（seed 7，跑到隔天）：

| | 接手時 | 第二手（改了回送） | 現在 |
| --- | ---: | ---: | ---: |
| 載客車最晚 | 116 分 | 16 分 | 約 8 分（488 秒） |
| 晚 5 分以上 | 29 | 7 | 6 |
| 列車重疊 | 3 對、共 56 分 | 0 | 0 |
| 停在通過線的停站 | 未量 | 230／約 547 | 0／557 |

空車回送另外算：35 班裡 33 班晚 5 分以上，最晚 20 分鐘（空車的時刻排得比車跑得到的還緊）。

開場的示範：202 班、40 組 12 節、1,794 條邊、15 站（含三座機廠：南港留置線 10 股、烏日 10 股、左營 30 股）、66 筆票價。

一般遊戲收購高鐵的健檢（行車控制開、寫實規則、202 班）：沒發出的車 0；誤點 22（預算 32，最晚 11.7 分）；出庫晚 1（預算 2，6.7 分）；尖峰間隔多 1 分（預算 11）。預算沒有改。

## 跑過的檢查

**VERIFIED**（雲端 Linux，Swift 6.4.4，最後的程式）：

- `swift build --build-tests -Xswiftc -warnings-as-errors`：0 警告。
- GameCore 全部 346 類、2,864 支：0 失敗，包含 `GoldenScenarioTests` 24 支、`ReplayFixtureTests` 3 支（1 支跳過）。
- GamePresentation：示範、收購高鐵與台鐵示範相關的 12 類通過（`HighSpeedDemo*`、`Thsr*`、`TRADemo*`）；其餘的類交給 CI。
- 健檢：`TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_ONLY="thsr_sched:THSR realistic"`，類別是 `TimetableCheckupFullTests/testTaiwanMetroLines`（不是 branch lines 那支，那支什麼都不會跑），約 12 分鐘。
- 宜蘭線示範中、英兩份世界與改前逐位元相同。
- Android 完整 JVM 測試 5,546 支：0 失敗、0 跳過。新增的 `HighSpeedLoopParityTest` 用 Swift 倒出的 `high_speed_loops_ios.txt` 逐項對拍，結果相同。
- `check_terms.py --check`、`doc_numbers.py --check` 通過。

## 還沒做（全部 UNVERIFIED）

1. **開場時間與最高記憶體，改前改後各一次**，要在機器沒有別的工作時單獨跑、用 release 編譯。做法：在 `main` 與這個分支各開一個 worktree，暫時加一個只呼叫 `HighSpeedDemo.make` 並印出時間與最高記憶體的執行檔（不可以提交）。舊的數字是 19.9 秒、394 MB。
2. **健檢取樣改前改後**：`docs/research/health-185-2026-12-28/run.sh`。會受影響的是行車控制關的格子（`DEPOT_RETURN_SIMPLE=1`）：`testTheHighSpeedRail`、`testSanyoShinkansen`、`testFukuoka`。改前要用 `main` 的 `RunSpacing.swift` 編譯。
3. **看圖**：苗栗、左營、台中。用 `tools/map3d-preview`；`MAP3D_WORLD=xiaogang` 那一段示範了怎麼用 `HighSpeedDemoTests.opened`，再用 `MAP3D_FOCUS=緯度:經度` 換地點。
4. **`docs/decisions/2354.md`**：五個角度、上面的原因與修法、每項規則兩邊的值、雙平台五項稽核表（Y 軸正負、跨區夾限、空集合與單一元素、常數與尺寸、固定種子一致）、開場時間與記憶體、VERIFIED／UNVERIFIED。
5. **`docs/OVERVIEW.md` §4** 高鐵示範欄：車門擁擠、車輛經濟、彈性派車、觀光改成開；出處 `HighSpeedDemo.newWorld 與 :310` 改成 `HighSpeedDemo.newBuyersWorld`。
6. Xcode 編譯與 iOS 畫面，看 CI。
7. 都做完、CI 全綠後刪掉這個檔，回報總控。

雙平台稽核已知一處差異：沒有時刻資料時 Swift 的 `bought` 丟 `noTimetable`，Kotlin 回 `NO_HIGH_SPEED_RAIL`（它的銷售清單先濾掉了）；Android 目前沒有畫面呼叫 `HighSpeedDemoEngine.make`。

## 另外發現、不在這張單修

收購的高鐵，真實高架路段有 88%（3,806／4,316 個取樣點）在高架上。其餘約 23 km 變成隧道、7.5 km 變成路塹，多半是隧道之間的短橋，集中在里程 79–133 km（新竹到台中的丘陵）、24–34 km 與 176–188 km。一般遊戲收購也一樣。
