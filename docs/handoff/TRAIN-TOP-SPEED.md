# TRAIN-TOP-SPEED：照時刻表跑的列車在開闊路段跑到最高時速

工作登記 #2878 的名字是 TOP-SPEED-APPROACH（同一件）。決策號 **1061** 已預留，存檔版本、golden schema 不動。
2026-11-29，規劃4 工作串「讓高鐵直線段跑到最高時速」起頭；雲端額度不夠，做到一半交給本機（Antigravity desktop）接手。

## 進度

- 做到哪：GameCore 的改法寫完、單元測試過；整日體檢只量了一部分就停。**程式還沒開 PR**，在分支 `claude/project-thread-1bxo7q` 最上面一個 commit（「WIP TRAIN-TOP-SPEED」）。
- 已驗證（Linux，Swift 6.4.0，debug，`main` `9e1b108`）：`ApproachRunTests` 6 個、`RunningCurveTests`、`ServiceRunTests`、`CurveSpeedRunTests` 11、`RealisticOperationTests` 12 全過；`GoldenScenarioTests` 24、`SavedGameTests` 38、`ReplayFixtureTests` 3（1 略過）**原值全過，沒有一個值動**。體檢部分結果見「量到的」。
- 下一步的第一個指令：`git fetch origin claude/project-thread-1bxo7q && git checkout claude/project-thread-1bxo7q && swift build --build-tests -Xswiftc -warnings-as-errors`，然後跑「還沒做的」第 1 項。

## 原因（作者的問題：高鐵直線只跑 249 km/h）

不是限速。`RunningCurve`（從舊版 `buildProfile` 原樣搬來）的算法是「這一段在時刻表給的時間內剛好到站」，解出**一個**巡航速度。
真實時刻表每段都有幾分鐘餘裕，所以解出來低於最高速：

| 區間 | 時刻表 | 巡航（改前） | 比全速多的時間 |
| --- | --- | --- | --- |
| 台中→板橋 152.6 km | 41 分 | 246 | 約 7 分 |
| 板橋→台中 | 39 分 | 262 | 約 5 分 |
| 左營→台中 179.5 km | 42 分 | 287 | 約 2.7 分 |
| 台中→嘉義 85.9 km | 25 分 | 242 | 約 4.4 分 |
| 新竹↔台中 | 24 分 | 287 | 約 1.9 分 |
| 嘉義→台南、新竹→苗栗 | | 300 | 幾乎沒有 |

（用 `thsr-schedule.json` 與里程算的；遊戲裡的長度略長，所以實機看到 249。）

誰會低於最高速：真實時刻表的線，以及寫實規則的自建線（`plannedSeconds` 多留 4%）。新局規則的自建線照 `leastSeconds` 跑，本來就到最高速。
光靠滑行吃不掉餘裕：台中→板橋從 300 一路滑到停還差 3 分鐘。

## 選定的做法（作者 2026-11-29：「都行你覺得對遊戲最好的方法」）

**開闊路段跑最高速，多出來的時間花在進站前：到站時間一秒不變。** 另外兩個沒選的：全程最快早到在站內等（月台被提早佔住）、維持現狀。

寫法（`Sources/GameCore/Railway/LimitedRunningCurve.swift` 的 `RunCurve.approach`）：

- `RunCurve.init` 建曲線時，若這一段有餘裕，就在最後一段加一個「進站限速區」，交給既有的 `LimitedRunningCurve`（決策 217 的限速曲線）去解。不存進 `ServiceRun.limits`，所以**存檔格式不變**、`diverted` 也不用改；`ScheduledTraffic` 的待避計畫用同一個 `RunCurve`，自動一致。
- 進站速度 = 最高速的 45%（`approachSpeedPercent`；舊版高鐵滑行到巡航速度的 45% 才煞車，沿用這個比例：300 → 135）。
- 限速區長度用二分找「剛好準點」的最長值，最多整段的 1/4（`approachShare`）。餘裕多到 1/4 也吃不完時，巡航速度才往下降。
- 三種情況不加、和改前逐位元相同：(a) 餘裕不到 1 秒（照最短時間跑的班次，所以新局規則的線、golden、replay 都不動）；(b) 全程用進站速度也跑得完（例如板橋→台北 7.2 km 給 8 分鐘）；(c) 一般加減速建不出曲線。
- `ServiceRun.solved` 改存 `RunCurve`（原本只存限速曲線），`solveRuns` 對每一段都先解好，因為現在多數有餘裕的段都是限速曲線、建一次比較貴。

結果：台中→板橋巡航 300（原 246），最後約 27 km 以 135 進站；寫實規則 30 km 的自強號段巡航到 130。

## 量到的（整日體檢，第二天整天，debug；`base` = 沒改的 `main` 9e1b108，同一台機器）

只跑完寫實規則的台灣捷運一部分與香港單線；**高鐵、文湖線、機捷、新局規則全部、`TimetableCheckupAllBoughtTests`（福岡、新幹線、熊本、山陽）都還沒量到**。

| 世界（寫實） | base：沒發／誤點／出庫誤點／尖峰班距 | 改後 |
| --- | --- | --- |
| hk TCL | 0／11／1／+6 | 0／**20**／1／**+10** |
| hk EAL_LMC | 0／24／0／+7 | 0／25／0／+6 |
| hk SIL | 0／129／0／+7 | 一樣 |
| hk AEL、DRL、TKL_LHP、krtc:C、ntalrt:K、ntdlrt:V、VB、sanying:LB、kumamotocity:A（19／5／+8）、B | | 全部一樣 |
| hk TCL+AEL+DRL | 0／15／3／+10 | 沒量到 |

- **東涌綫變差（11 → 20、+6 → +10），這是要先解決的事。** 推測：進站前那一段車待得比較久，後車被擋，尖峰連鎖。還沒驗證。
- `base` 自己就有幾格超過預算（SIL 129 > 68、EAL_LMC 24 > 15、TCL+AEL+DRL 15 > 11、`kumamotocity:A` 單買沒有預算），和這張無關，DEBUG-155 在查，不要重複查。

## 還沒做的（照順序）

1. 量完整張體檢，兩邊各跑一次（沒改的 `main` 另開一個 worktree 建）：
   ```sh
   T=.build/debug/GamePresentationTests-test-runner
   TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_ONLY="thsr_sched:THSR realistic" $T GamePresentationTests.TimetableCheckupFullTests/testTaiwanMetroLines
   TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_RULES=realistic $T GamePresentationTests.TimetableCheckupFullTests/testTaiwanMetroLines   # simple 也跑
   TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_RULES=realistic $T GamePresentationTests.TimetableCheckupFullTests/testHongKongLines     # simple 也跑
   TIMETABLE_CHECKUP=1 $T GamePresentationTests.TimetableCheckupAllBoughtTests
   ```
   高鐵單格跑了 10 分鐘以上還沒完（改前是否也這麼久沒對照到），要留意建曲線變貴有沒有拖慢模擬。
2. 東涌綫的退步：先試調兩個常數（進站速度比例調高到 60–70%、上限 1/4 調小），看 TCL 回不回得去、高鐵是否仍到 300。調不回來就考慮只對長區間套用（例如限速區解得出、巡航真的到最高速時才加），班距密的短區間維持改前。
3. 整包 `GameCoreTests`、`GamePresentationTests` 還沒跑（只跑了上面列的類別）；`.github/scripts/swift-shards.sh run <shard>`。
4. 駕駛畫面（`Map3DDriverHUD`）的「前方限速」讀 `run.limits`，不會顯示進站限速區；要不要顯示還沒決定（目前不顯示，車速自己降）。
5. 寫 `docs/decisions/1061.md`（五個角度各一行、量到的每一格）、`Sources/GamePresentation/WhatsNewNext/new/<日期>-top-speed-on-open-line.txt`、體檢預算有動的逐格調整並在 PR 說明。
6. 舊存檔：途中的列車讀檔後曲線會換成新的形狀（`ServiceRun` 只存長度、秒數、限速）。位移是用曲線的差分算的，預期只是後半段速度分配不同、到站時間不變，但**沒有用舊存檔實測**；`SavedGameTests` 有過。
7. 開 PR（GameCore，全套 CI）、在 #2878 更新登記；合併前把體檢改前改後的表給規劃看（作者要看）。

## 另一件（作者同一串問的，沒動手）

「整體可收購路線的準點率能不能提升」：可以，但要一條一條修，這張幫不上（不改到站時間）。照 `Tests/GamePresentationTests/CheckupBudgets/` 的誤點排：文湖線（新局 179＋沒發 6、寫實 149，共 532 班）、南港島綫、機捷新局規則（92＋13）、東涌綫新局（67）、高鐵寫實（38/202）。原因多在兩端折返與機廠出庫。建議等 DEBUG-155 查完最近的退步再各開一張單，先量誤點卡在哪。

## UNVERIFIED

- iOS、實機、3D 畫面：都沒看。
- 高鐵與所有新局規則的體檢：沒量到。
- 模擬速度有沒有變慢：沒量。
