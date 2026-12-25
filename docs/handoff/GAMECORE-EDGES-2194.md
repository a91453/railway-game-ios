# GAMECORE-EDGES-2194 交接（2026-12-25，雲端 session）

派工簡報 #275，決策 [2194](../decisions/2194.md)：修好第二批 GameCore 邊界缺陷，共 7 項。分支 `claude/project-thread-zwpcqe`，草稿 PR #4263。存檔 131、golden schema 79、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。

這個 session 的上下文已壓縮 2 次，依規定停手交接。7 項修正、測試、Kotlin 對照、決策與更新小卡都寫完了，**但 CI 還有 1 項紅，原因沒有查完，PR 還不能合**。

## 進度

- 做到哪：7 項都已推送，程式停在 `0f04a131`；之後只多了這個交接檔。`campaigns-10` 紅 1 項（見下），還沒有改任何程式去修它。
- 已驗證：golden 24＋1 項、存檔與重播等 54 項（52 過、2 略過）、相關的 42 個類別、Android 整批 4,739 項都過；完整清單在 PR 內文。
- 下一步：重現下面那項紅燈，第一個指令 `swift build --build-tests -Xswiftc -warnings-as-errors -j 1`，再 `swift test --skip-build --filter KansaiShinkansenThroughTests/testTheTokaidoBoughtFirstRunsADay`。

## 還沒解決的紅燈

`Swift 6.4 (Linux) / campaigns-10`，`KansaiShinkansenThroughTests.testTheTokaidoBoughtFirstRunsADay`（先買東海道新幹線、再買山陽新幹線，跑一天）：

- 互卡 7 分鐘，上限是 4 分鐘；第一次在第 505 分鐘，東海道新幹線的 3 號車往京都，停在 `edge(790)` forward、offset 14124。
- 兩條線的班次都有全部發出（山陽 280／280、東海道 386／386）。
- 測試註解記的基準是京都第 670 分鐘起的 4 分鐘，所以第 505 分鐘的互卡是新出現的。

**推測（沒有驗證）**：是第 1 項修正造成的。`Deadlock.swift` 的 `berthChange(memo:)` 以前在全圖沒有閒置車、又開著閉塞號誌時直接回傳 `nil`；現在只要有列車停在最後一站收班（`standsForLastCall(_:)`）就會往下找，後車會比以前早換股道。沒有做過修正前後的對照，也沒有確認 `main` 目前跑這項是綠的。

查法：

1. 先在 `main` 上跑同一項，確認它本來是綠的。
2. 在分支上只把 `berthChange(memo:)` 開頭的 `guard` 還原再跑。變綠才能確定是第 1 項。
3. 環境變數 `KANSAI_SHINKANSEN_WATCH=495-515` 會印出那段時間每分鐘的列車狀態，看是哪一班換了股道、擋住誰。

找到原因後：

- 能把第 1 項的條件收緊到兩邊都對，就改 Swift、`DeadlockDetectionEngine.kt`、原始碼鎖與對拍，補一項回歸測試，並更新決策 2194。
- 兩邊無法兼顧，就把選項、數字與建議報給總控裁決。撤回第 1 項也是選項之一，撤回時更新小卡要一起拿掉。
- **不可以放寬 4 分鐘的上限**，那只有作者能決定；也不可以略過這項測試。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| `campaigns-10` | 紅 | 見上一節 |
| `campaigns-12`、`rest-4`、Android 13 模擬器 | 在 `0f04a131` 上還沒跑完，結果未知 | 看最新 head 的 CI |
| JDK 17、release 建置 | 本機沒跑 | 交 CI |
| 完單回報 | 還沒報 | CI 全綠後報總控審合，不自己合 |
| 更新小卡的日文 | 只有中、英兩行，`WhatsNewTests` 不收第三行 | 照平常的流程，發版時補 |

## 接手要知道的

- 和簡報寫法不同的地方（第 4、6、7 項，與多改的 `SanyoPhase4WiringSpec.kt`）寫在 PR 內文「請總控留意」。
- `TrackGauge.ofRealLine` 在 Kotlin 有兩份上鎖的移植，要一起改。
- 對拍的暫時產生程式沒有留在倉庫；新答案一律由編譯過的 GameCore 算出，先在未改的版本上重現舊答案。
- 編譯 GamePresentation 時單一行程約吃 8–10 GB，15 GB 的機器要用 `-j 1`。
