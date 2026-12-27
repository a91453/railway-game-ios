# CARS-AND-TRANSIT（決策 2303，派工簡報 #334）

## 進度

- 做了什麼：三項介面改造、3D 地圖三處重疊的修正、測試、三語文字、更新小卡與決策檔都在同一張 Draft PR（分支 `claude/project-thread-i3cu59`，接替 #4381）。
- 已驗證：Linux 整包編譯零警告，相關的測試類別沒有失敗（清單與數字在 PR）。
- 下一步：看 PR 的 CI；紅了修到綠，全綠後在討論串回報，由總控審合。

## 換過一次手

第一條工作串的上下文壓縮 2 次，照決策 1895 停手；第二條接手修 iOS 編譯、Android 對拍與三處重疊。

## 接手的人要知道的

- 規則與畫面怎麼改，看 `docs/decisions/2303.md`。沒有動 GameCore、存檔版本（131）、golden schema（79）、任何 fixture、著色器與地標登錄表。
- App 的畫面在 Linux 上只做過語法檢查（`swiftc -parse`），型別錯誤要靠 `ios-build.yml` 才看得到。先看 `TrainControls.swift`、`Map3DOverlayViews.swift`、`NetworkControls.swift`，新的 View 都在這三個檔。
- 接駁的四種模式沒有自己的狀態，是 `FeederMode` 從工具與模式推出來的；纜車底下仍是路網工具。UI 測試找纜車模式要用 `ToolbarSmokeTests`、`MapInteractionTests` 的 `feederMode(_:)`，不再從 `network.mode` 找。
- 3D 地圖左上角平常沒有「建設」鈕了。UI 測試要從 `map3D.manage.build`、`map3D.manage.track` 進建造（`MapInteractionTests` 的 `layTrackOnMap3D()`）；`map3D.build` 只剩教學與只能看的地圖有。
- 在 3D 地圖選新路線的車站時，拍照、書籤那一排鈕仍會回到左上角，這次照指示沒有動。
- 橫幅的膠囊鈕從 4 顆變 5 顆（多了「前往財務」），`SheetsAndAuxPanelUIPolishTests` 的數量跟著改。

## UNVERIFIED

- iOS 編譯、Simulator 的 UI 測試、Android 的 CI。
- 橫放手機、iPad 與實機的畫面；網站截圖流程沒有跑。
- 新的 View 堆疊框是否都在 4,000 B 以內（CI 的檢查才量得到）。
