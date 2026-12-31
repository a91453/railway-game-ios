# SENDAI-STATION：九州川內站接入遊戲（派工簡報 #283，決策 2225）

## 進度

- 做到哪：功能、測試、決策、更新小卡、預覽圖都推在 Draft PR #4297。head `73eb2dc9` 之後 main 又合進宜蘭站（#4291），現在有一處衝突還沒解。這個 session 第二次上下文壓縮，依決策 1895 停手，沒有解這次衝突。
- 已驗證：併到 main `897085c6` 時，整包建置 0 警告；川內 5 項、車站地標、登錄、地面、九州地標、色盤、更新小卡、翻譯表與獨立測試包的相關類別 0 失敗。併入 `12e5f61f` 之後的組合還沒建置、沒測過。
- 下一步的第一個指令：`git fetch origin main && git merge origin/main`

## 接手要做的

1. 解衝突：只有 `Tests/GamePresentationTests/Map3DStationLandmarksTests.swift` 約第 89 行的車站清單。兩邊都留，順序照登錄清單（`Map3DLandmarkRegistryList.swift` 自動合併）：川內兩塊（`jp-station-sendai`、`jp-station-sendai-grounds`）、`tw-station-yilan`、`jp-station-yufuin` 都要在，先後以測試實際跑出的順序為準。
2. 這次 main 帶進兩個會碰到車站地標的改動，要重跑相關測試，不能沿用上面的結果：#4291 加了 `Map3DStationLandmark` 的 `platformReach`；#4294 改成超過四個角的外框照實際形狀避讓。
3. 重建（`-warnings-as-errors`），跑 `Map3DSendaiKyushuStationTests`、`Map3DStationLandmarksTests`、宜蘭與由布院兩站的測試、登錄、地面、九州地標、`WhatsNew`、`TranslationTable`；再跑 `doc_numbers.py --check` 與 `check_terms.py --check`。
4. 推上去等 CI。私有素材庫的配對 Draft PR 檢查已綠、沒有衝突，要和這張一起合。
5. 兩張都綠就向總控回報完單，由總控審合。**還沒有回報過。**

## 回報時要講的

- 模型拆成兩塊登記：站房（軌面 5.30 m，跟著遊戲的軌道升高）與廣場、地面月台（維持原高度）。一整塊的話，廣場的樹與雨庇會被拉長約兩倍，因為遊戲的新幹線軌面離地 8.33 m，實地是 3.80 m。
- 站房埋深用 1.50 m：玩家在地面鋪線時，站房才不會被壓低。
- 東口圓環會冒出自動擺的房子，用埋在土裡的盒子讓開，有測試。
- 後續另開單的候選：遊戲在川內把新幹線鋪高了 4.53 m；軌道比實地偏西約 2.4 m。
- 決策檔是 `docs/decisions/2225.md`；數字檢查是 `tools/golden-checks/doc_numbers.py`。
- 本機只跑相關測試。

## 沒動的

存檔版本、golden、三個基準資料夾、`Android/` 都沒動。

## UNVERIFIED

- iOS 與 Android 建置、完整測試、全日本擺放稽核、實機。
- `73eb2dc9` 的 CI 在寫這份時還差 Linux `selected-6` 一片沒跑完，其餘除了一個被取消的經驗檢查外都通過；新 head 要整輪重跑。

上下文壓縮次數：2。
