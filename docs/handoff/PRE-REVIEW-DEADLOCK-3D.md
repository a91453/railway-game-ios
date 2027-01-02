# PRE-REVIEW-DEADLOCK-3D（派工簡報 #421，決策 2606，2027-01-02）

## 進度

- 做到哪：九項修正都寫完，分九次提交；決策、更新小卡與日文也在同一個 PR。**這條工作串已經壓縮三次，不再接新的工作**；CI 紅了仍由它修。
- 已驗證什麼：見決策 [2606](../decisions/2606.md) §3 與 PR 說明的 VERIFIED。
- 下一步：CI 全綠後由總控審合。下面「還留下什麼」的項目另外派。

## 派工

- 分支 `claude/project-thread-5igvs3`，基準 `main` `c285696d`。存檔版本、golden schema 與三個基準資料夾都不動。
- 總控核准的額外範圍：`ScreenDoorPlan.kt`、`GameSession.kt` 呼叫它的那一行、`GameWorldCodableEngine.kt`、`GameWorldEnginesTest.kt` 的雜湊鎖。
- 簡報沒列、但簽名一定要跟著改的：`RunDepotEngine.kt` 一行（`runLeaving` 多收兩個參數）。

## 還留下什麼

- **寫實規則、行車管制開著時的卡死不在這次範圍**，修改前後完全一樣：南迴線第 7 天晚上約 77 分鐘的互等（自己解開），臺東線的情形見決策 2565 的草稿。
- **關掉行車管制的單線仍然沒有真正的會車保護。** 臺東線只差兩分鐘就會從順暢變成永久互卡（決策 2606 §2），以後改 `waitsForPlatform`、`assessSpacing` 的任何門檻，都要重跑五條長線八天。
- `UnboughtRealTrainsRuntime.sceneOriginOf` 在還沒有任何車站時用地圖正中央當原點，GameCore 的台灣新局用的是台北車站：還沒買線前，未購入路線的示意列車可能畫偏。只讀過程式，沒有實機確認；那個檔不在這次准許的範圍。
- `CurvesAndDepotsEnginesTest` 的 `plain`、`mocked` 兩組雜湊是用改過的 Kotlin 引擎更新的：原本產生它們的 Swift 替身程式不在倉裡。改前改後逐行比過（`plain` 28,484 行變 814 行、`mocked` 20,135 行變 2 行），變的都是這次改的規則；另有 `IdleTrainsAndFullDepotsParityTest` 對 GameCore 真正印出的 163 組答案。
- P0-4 的快取上限在大型世界（很多條線、一次推進很久）省下多少，還沒有量；單線的局量不出差別。
- 和 #4691 合起來只試過 GameCore 的部分，買線時的改動等它合併後再跑一次五條長線。

## 怎麼再量一次長線

1. 用 GamePresentation 在對應的台灣地圖買下一條線，把 `SavedGame` 存成 JSON。
2. 小執行檔只連 GameCore，讀 JSON 後每步一分鐘往前跑，逐日印出：漏班、`deadlockedTrains()` 連續卡多久、開往下一站的車停在原地最久多久、整個世界的雜湊。
3. 修改前後各跑一次，行車管制開與關都要跑。開著時兩邊的世界應該逐位元相同：這次改的規則只在關著時生效。
