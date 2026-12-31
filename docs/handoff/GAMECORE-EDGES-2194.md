# GAMECORE-EDGES-2194 交接（2026-12-26，雲端 session）

派工簡報 #275，決策 [2194](../decisions/2194.md)：修好第二批 GameCore 邊界缺陷，共 7 項。分支 `claude/project-thread-zwpcqe`，草稿 PR #4263。存檔 131、golden schema 79、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。

第一個 session 上下文壓縮 2 次後停手，由第二個 session 接手查完 CI 的紅燈。

## 進度

- 做了什麼：7 項修正、測試、Kotlin 對照、決策與更新小卡；另加一條互卡的判斷（下一節）。
- 已驗證：清單與數字在 PR 內文。
- 下一步：看 PR 最新 head 的 CI；全綠後報總控審合，不自己合。

## `campaigns-10` 的紅燈：已查完

`KansaiShinkansenThroughTests.testTheTokaidoBoughtFirstRunsADay` 互卡 7 分鐘，上限 4 分鐘。確定是第 1 項（換股道）造成：同一個開局，還原那一個條件就回到 4 分鐘。

多出來的 3 分鐘不是真的互卡：後車早到京都，停在站外時前車剛收班，下一分鐘前車就開進機廠。改法是馬上要進機廠的車不算擋路，互卡降到 2 分鐘。逐分鐘的對照與數字在決策 2194 第 2 節。測試與 4 分鐘的上限都沒有動。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| 京都第 670、1046 分鐘的互卡 | `main` 原本就有，每次 1 分鐘，這次沒有查 | 另案 |
| 更新小卡的日文 | 只有中、英兩行，`WhatsNewTests` 不收第三行 | 照平常的流程，發版時補 |

## 接手要知道的

- 和簡報寫法不同的地方（第 1、4、6、7 項，與多改的 `SanyoPhase4WiringSpec.kt`）寫在 PR 內文「請總控留意」。
- `TrackGauge.ofRealLine` 在 Kotlin 有兩份上鎖的移植，要一起改。
- 對拍的暫時產生程式沒有留在倉庫；新答案一律由編譯過的 GameCore 算出，先在未改的版本上重現舊答案。
- 整天營運的測試要編 GamePresentation，單一行程約吃 8–10 GB，15 GB 的機器要用 `-j 1`，約 27 分鐘。要反覆試規則時，先把買好路線的 `GameWorld` 存成 JSON，再用只依賴 GameCore 的小程式重播，改一次約 2 分鐘就能重編。
