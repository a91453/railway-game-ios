# DEBUG-154（2026-11-28）

## 進度

- 完成：154 範圍的程式檢查、DEBUG-153 沒收的三項、main 推送檢查兩次紅的原因、每晚那輪跳過時刻表體檢的修正（這個 PR）。
- 還在等：`main` 5f2ffb4 的 full lane（run 46168070425，例行檢查串開的）。結果記在這串的回覆與 assets-2 `docs/memory/post-release-log-2.md`。
- 交出去的：selected-3 逾時由 CI 串的 CIOPT-19（branch `claude/project-thread-ld3y4y`）修。

---

- 派工：協調者（154 發版後例行的除錯）。雲端 Linux，分支 `claude/project-thread-sarypn`。
- 範圍：153→154（`66497db25..1f5ef1a1`，first-parent 24 個合併；`Sources/` 與 `RailwayGameApp/` +11,868／−238 行，大多是熊本市電、山頂纜車、日本地面站與橋上站、通車典禮）。
- GameCore、存檔版本、golden schema、決策號都不動（決策 413 加一段「後來」）。**沒有找到當機。**

## DEBUG-153 沒收的三項：都綠了

11-28 的每晚 full lane（run 46093046766，`main` 025b147）：

| 項目 | 結果 |
|---|---|
| second job `RealWorldMapUITests`（:788） | 14 支全過（#2836 已改「地點清單別點到搜尋欄」）。 |
| lessons job `Feature284To286UITests`（:177） | 5 支全過。 |
| iPad `testLargeTextTutorialNavigation`（:674） | 過（37.6 秒）。#2833 之後沒有再紅。 |

那晚 iPad job 唯一紅的是 `TutorialJourneyUITests.testTheWholeTutorialOnAnIPad`：第 15 步「等第一筆車資」收起的教學卡片蓋住現金（兩次都是）。#2844（`da0531b`）修了，手動跑這一支綠（run 46112789174）。iPhone 三個 job 全綠；build job 裡唯一的紅是「Prove a missing toolbar button fails the smoke test」故意弄紅的那支。

## main 推送檢查兩次紅：一個分片超過 30 分（交給 CIOPT-19）

- `fdfdb369`（#2847，run 46130008042）與 `1f5ef1a1`（#2849，也就是 154 發的那個 commit，run 46145441361）的 push run 紅，兩次都是 presentation tier 的 `selected-3` 到了 job 的 30 分被取消，不是測試失敗。
- 原因：`SharedStationLayoutTests` 在 `CLASS_WEIGHTS` 是 281 s（CIOPT-11，11-21 量的），九州的共站測試加進來後實際 600–817 s（熊本到新水俁 93、接力海鷗 88、山陽 120……）。分配照權重，所以 selected-3 拿到 1,184–1,517 s 的測試，其他七個 510–1,000 s。`2d0c4db` 那輪 1,517 s 剛好沒超過。
- 我先改了權重（拿四輪的最慢時間重分，最慢的一份從 1,706 s 降到 1,185 s），但 CI 串同時在改同一段（拆 `SharedStationLayoutTests`、`RealLineBoughtAgainTests`，GamePresentation 分片 8→10），為了不撞，這個 PR 不改權重表；量到的數字已經交給那串。
- 154 發的 commit 自己的 push run 是紅的（逾時，不是測試錯）。決策 413 的「發版要一輪完整綠的 `ci.yml`」：154 範圍最後一輪完整的是 `025b147` 的 push run 46071649004（每個分片都綠）；之後的 #2841～#2849 都是 presentation 以下的 tier。

## 每晚那輪跳過了時刻表體檢（這個 PR 修）

- 11-28 的每晚 `ci.yml`（run 46089136674，`025b147`）38 秒就結束：`head_full_run` 看到 #2840 的 push run 46071649004 跑過每個分片，就整晚跳過。但時刻表體檢（決策 844，五個 `timetable-checkup` job）只在每晚與手動那輪跑，push run 沒有，所以也一起沒跑。上一次完整體檢是 11-27 的 `1ed26fd`（153 之前），**154 沒有一輪完整的時刻表體檢**。
- 改：`head_full_run` 只算「`rest`（或 `rest-1`）分片成功**而且**有時刻表體檢 job 成功」的 run，也就是手動或前一晚同一個 commit 的；push run 不再算。selftest 多一格。決策 413 的「後來」寫了代價。
- 今晚（11-28 17:37 UTC，台灣 01:37）那輪的 `main` 5f2ffb4 是 presentation tier 的 push，本來就會完整跑，包括體檢：它就是 154 內容（加 #2850～#2853）的第一輪完整體檢。

## DEBUG 例行

1. **讀新增的程式找當機寫法**（強制解包、`try!`、`as!`、`fatalError`、`precondition`）：新的都安全。
   - `RouteNeeds` 的 `stops!.isOn(route)`：上一行 `if stops == nil { stops = stopping(candidate) }`。`precondition(worked.services… == plan.services…)` 照舊只在測試的稽核開關下跑。
   - `Map3DHongKongLandmarks` 的 `models[true]!`／`models[full]!`：字典固定兩鍵（DEBUG-153 同一段）。
   - `Map3DOldOvertrack` 的 `rows.min()!` 等：`corners` 固定四點。
   - `Map3DStations` 的 `all[partner!]`：前一行 `island = partner != nil`，只在 `island` 時取。
   - `Map3DCableways.funicular` 的 `corners[0]`：纜車至少兩站（GameCore 驗證）；真實軌跡要 `track.count >= 2`。
   - 由浮點轉 `Int`（`Int(x.rounded())`）三處：值都是有限的長度或座標。
2. **Xcode 警告**（025b147 的 build job，排掉 `Accessing Environment` 與 `appintentsmetadataprocessor`）：**0 個**。`Accessing Environment<Bool>'s value outside of being installed on a View` 76 次，和 153 一樣（DEBUG-146 已記）。
3. **完整 `ci.yml`**：見上面兩節。
4. **full lane**：11-28 每晚那輪見上；5f2ffb4 那輪還在跑。

## UNVERIFIED

- `head_full_run` 的改動只在 selftest 的假 `gh` 驗過；真的效果要看下一個「最後一個合併是 GameCore」的晚上，每晚那輪有沒有照常跑完整的。
- 實機、Metal、聲音。
