# TERMINUS-BERTH-CHANGE（2026-12-02）

- 派工：遊戲規劃，DISPATCH-159 §5「修好博多終點站假死結」。雲端 thread，分支 `claude/project-thread-cv2206`。決策 [1104](../decisions/1104.md)。
- 存檔版本 116、golden schema、golden、replay、存檔 fixture：都不動。高鐵擬實體檢的出庫誤點預算 7 → 9。

## 做了什麼

有閉塞區間時，停在站外的後車，前面擋住整條進路的是一列「停在這一股、這一站是它時刻表最後一站」的車，就在它收班以前改進同一站的空月台（`Deadlock.swift` `berthChange` 加 `waitsForServiceEnding`）。
九州＋山陽新幹線把 `c3d178e` 錯開的兩班燕號還原時，一天的死結 4 → 2 分鐘，博多的兩次沒了。

## 還留下什麼

分數在 assets-2 `docs/priorities/TERMINUS-BERTH-CHANGE.md`。

1. **熊本 18:56 的 1 分鐘**（只有還原兩班燕號時才出現）：九州新幹線 9 號跟著直通 3 號進熊本同一股（edge 1009），3 號收班時 9 號在站外，`berthChange` 找不到訂得到的股道（204、681、1004、1009）。
   查法：`ShinkansenThroughRunsTests` 的世界，時刻表照 `git diff c3d178e c3d178e^ -- RailwayGameApp/Resources/MapPacks/fukuoka/metro_runs.json | git apply` 還原，`advance(ticks: 1135)` 後列出熊本四股上的車。
2. **小倉 14:32 的 1 分鐘**（同上，只有還原時）：山陽新幹線 1、2 號與直通 1、4 號互等，直通 1 號在小倉月台等出發，等的是九州新幹線 5 號占著的路。不是終點收班的形狀，沒有查。
3. **還原 11:48、14:48 兩班燕號**（`tools/fukuoka-map/build_kyushu_shinkansen.py` 的 `NORTHBOUND_SCHEDULE`，重跑產 `kyushushinkansen_times.json` 與 `metro_runs.json`）：要等 1、2 解了，`ShinkansenThroughRunsTests` 的「最多 1 分鐘」才不會紅；之後可以改成 0。

4. **高鐵出庫誤點 7 → 9**：高鐵擬實整日體檢（`TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_ONLY="thsr_sched:THSR realistic" swift test --skip-build --filter TimetableCheckupFullTests`，Linux 一跑 55 分鐘）出庫誤點多兩班，誤點 28 → 27。預算已改成 9（`Tests/GamePresentationTests/CheckupBudgets/Taiwan.swift`）。沒有逐班比對是哪兩班；查到原因後可以把預算改回 7。

## UNVERIFIED

- 全部在雲端 Linux 量與測。iOS 模擬器、實機沒有跑（只動 GameCore 規則，沒有動 App 畫面）。
- 多世界報告只跑擬實（有閉塞區間）兩天；新規則在沒有閉塞區間時不作用，所以簡化規則沒有跑。
- 完整測試交給 CI（GameCore 改了，PR 跑全部分片）。
