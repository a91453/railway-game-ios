# OVERSEAS-FARVIEW-BUDGET：海外六城遠景面數（派工簡報 #410，決策 2526）

## 進度（2027-01-01）

- **做到哪**：規則、Android 對應、測試、前後對照圖與決策檔都完成，在分支 `claude/project-thread-52a867` 的 Draft PR。這個工作串已壓縮 2 次，照規定停手，不再擴充。
- **已驗證**：併入 `main` 後整包編譯 0 警告；受影響的 32 個類別 321 項 0 失敗（9 項略過）；完整 Android JVM 測試 6,359 項 0 失敗；文件、譯文、架構三項檢查通過。
- **下一步**：總控審 PR；轉 Ready 後看完整 CI。要重跑六城：`swift test --skip-build --filter Map3DFarViewTests/testTheHeaviestViewsOfSixCitiesAbroadAreWithinBudget`。

## 做了什麼

- 存檔 131、golden 79 不動；沒有動 GameCore、任何基準檔或地標模型。
- 規則在 `Map3DFarDetail.swift`（`atFrom`、`slope`、`most`、`least`、`first`），Android 的同一組在 `Map3DFarGroundEngine.kt`，兩邊要一起改。
- `Map3DRoadBed.swift` 被 Android 的測試 `Map3DRoadEnginesTest` 鎖著內容雜湊，再改就要重算。

## 還留下什麼

- **2,000 m 以內**照簡報要求完全不動，那裡仍然什麼都畫；剛好在 2,000 m 時，六城最密的地方還是 121 萬到 161 萬面。要處理得另外開單。
- 大阪最重（946,905 面），離 980,000 只剩約 33,000 面。之後大阪若加大量道路或建物，先重跑上面那個測試。
- 新的六城測試約 570 秒，`Map3DFarViewTests` 整個類別會比原本的權重（866）重。`.github/scripts/swift-shards-weights.sh` 依簡報不能動，留給總控在 CI 量到實際時間後調整。
