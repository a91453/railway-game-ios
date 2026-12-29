# THREE-HERITAGE-2420：聖福寺、旗桿屋、鹿港天后宮接回 3D 地圖

## 進度

- **做到哪**：三座都已接好，PR #4517（草稿）；`main` 的 `268cc77c` 已併入，衝突解完。CI 有一個真的紅燈沒修：香港中銀大廈南側的地面被旗桿屋墊高（見「還留下什麼」第 1 項）。前一個 session 壓縮 2 次，依規定停手。
- **已驗證什麼**：併入 `268cc77c` **之前**（基底 `3e1e9c41`）整包編譯零警告，重跑的測試全過；併入**之後沒有編譯、沒有跑測試**。
- **下一步的第一個指令**：`swift build --build-tests -Xswiftc -warnings-as-errors`，再跑 `swift test --skip-build --filter 'Map3DHKCentralTowersTests|Map3DDecision2420LandmarksTests'`。

## 基本資料

- 派工簡報 #383，決策 2420，分支 `claude/project-thread-uvxode`。私有素材庫另有一張配對的草稿 PR（清冊與三支經驗檔，檢查已綠），要一起合併。
- 存檔版本 131、golden schema 79、`GameCore` 與各項上限都沒有動。`Android/` 只改香港致謝句。

## 還留下什麼

1. **修 `Map3DHKCentralTowersTests`（CI 的 `rest-9`，在 `2cb88e4c` 上 1,124 項紅 2 項）**
   - `testNothingUnderTheGroundShows`：中銀大廈的地面高出它的 0 有 9.21 m，上限 7.4 m。
   - `testTheWaterCourtsLieOpen`：南側平臺上的地面高出平臺 1.19 m，應該低於 0。
   - 推測的原因，**還沒有改值驗證**：`Map3DHKFlagstaffHouse.ground` 把（東 −36.7、北 23.1）固定在 27.9 m。中銀大廈在旗桿屋西邊約 97 m、北邊約 101 m，這個格角在它的座標約是（東 60、北 −79），和它自己固定在 13.4 m 的格角同屬南側平臺那一格，所以把平臺的地面拉高。（−100.7，23.1）也在同一排，要一起量。
   - 兩邊要同時成立：這個格角同時撐著旗桿屋西北角，那裡的基腳現在只埋 0.30 m（模型腳底 25.0 m），降低它基腳會露出來。
   - 可以先試：把它降到中銀大廈測試通過的最高值，再量旗桿屋的基腳露出多少，用既有的台地或模型底座蓋住。`plinth` 只在 `sink` 是 0 時有用，旗桿屋的 `sink` 是 3，不能直接加。不要放寬中銀大廈的測試，也不要改它的登錄值；兩邊無法同時成立時，帶著量到的數字問總控。
   - 改完重跑 `Map3DHKCentralTowersTests`、`Map3DDecision2420LandmarksTests`、`Map3DHongKongLandmarksTests`、`Map3DLandmarkTerraceGuardTests`、`Map3DPlacementAuditLandmarksTests`，並重看旗桿屋的總覽圖，地面有變就重拍。
2. **併入 `268cc77c` 之後要重跑**：`main` 多了甘棠第等香港地標，重跑登錄、地面、香港地標、資源包、`WhatsNewTests`、`TranslationTableTests`、`JapaneseGameTests`、`DataSourceCredits…` 與 Android 的致謝句測試。
3. **更新數字**：`docs/decisions/2420.md` 的預算表還是併入 `3e1e9c41` 後的值（福岡 35.34 MB、香港 31.83 MB、台灣 62.63 MB）；香港要重量。#4517 描述的數字同步改。
4. **CI**：停手時 `2cb88e4c` 的 `rest-7`、`rest-8` 還在跑，結果沒有看到。全綠後由接手的人回報總控。

## UNVERIFIED

- 併入 `268cc77c` 之後的編譯與所有測試。
- iPhone 與 Android 實機畫面與幀數、iOS 與 Android 建置。
