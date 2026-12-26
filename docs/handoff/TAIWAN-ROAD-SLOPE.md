# TAIWAN-ROAD-SLOPE：台灣近景道路不平治本 A（派工簡報 #304，決策 2255）

## 進度

- 做到哪：iOS／共用層的坡度解算做完；`Android/`、正式基準、更新小卡還沒做。實作的 session 壓縮了 2 次，照規定停手。
- 已驗證：見下面「已跑」。
- 下一步的第一個指令：`swift build --build-tests -Xswiftc -warnings-as-errors`，再跑 `swift test --skip-build --filter 'Map3DRoadBedTests|Map3DRoadGradeTests'`，先修 4 項沒過的。

分支 `claude/project-thread-a1ydsi`，底是 `main` 的 `8b0eae9e7`。存檔版本、golden、GameCore 都不動。

## 做了什麼

設計、參數與改前改後的數字在 `docs/decisions/2255.md`。程式：

- `Sources/GamePresentation/Map3DRoadSlope.swift`（新）：尖點過濾、坡度解算。
- `Sources/GamePresentation/Map3DRoadBed.swift`：第 1 步後過濾尖點，第 4e 步 `levelSteepRoads()`。
- `Sources/GamePresentation/Map3DRoadGrade.swift`：高速公路上限 0.05 → 0.048。
- `Tests/GamePresentationStandaloneTests/Map3DRoadSlopeTests.swift`（新）。

## 已跑

雲端 Linux、Swift 6.4.4，2026-12-26：

- `swift build --build-tests -Xswiftc -warnings-as-errors`：通過，0 警告。
- `Map3DRoadSlopeTests`：6 項全過。
- 路基、坡度、隧道、橋、地標橋橋面、分塊載入、平交道、路面標線、街道設施等 18 類共 167 項：161 項通過、2 項略過、**4 項沒過，還沒修**（沒有改測試或基準去遷就）：
  - `Map3DRoadBedTests.testPiecesOfOneRoadMeet`：同一條路切成兩塊，接縫兩側和整條算的差 2.8 公分與 2.0 公分（容許 2 公分）。**先查這個**：切開的取樣點不同，解算結果就略有不同，可能是真的缺陷。
  - `Map3DRoadBedTests.testASideStreetMeetsTheRoadAtItsHeight`：25% 山坡上的巷道，250、400、460 公尺處離地面 0.17、0.93、0.21 公尺，測試要求貼地。看來是新規則的結果（陡坡會挖填），改測試前要先確認。
  - `Map3DRoadBedTests.testPriorityJunctionSharesHigherRoadElevation`：主要道路有巷道相交時，路口高度比單獨一條時低 0.32 公尺。推測是路口中間要維持水平造成，未證實。
  - `Map3DRoadGradeTests.testOtherRoadsLieOnTheGround`：山脊旁平地上的幹道高出地面 0.13 公尺，應是為了降低上坡坡度而填的，未證實。
- `doc_numbers.py --check`：通過。

## 還留下什麼

0. 修好上面 4 項沒過的測試。
1. **正式的 3D 擺放檢查**：跑全部地區，把 `Map3DPlacementAuditBaseline*.swift` 改成較嚴的實測值，只能變嚴；`Map3DRoadSlope.swift` 加進 `Map3DPlacementAuditTests` 的 `watchedSources`。高鐵高架站（決策 2254）與高架道路（決策 2256）的 PR 也可能改同一份基準，後合的重算。
2. **Android**：`Map3DRoadBedEngine.kt` 的 `buildRoadBed` 照 Swift 補第 1 步的過濾與第 4e 步；`Map3DRoadEnginesTest.kt` 更新 `Map3DRoadBed.swift` 的兩個 SHA-256、加 `Map3DRoadSlope.swift` 的鎖與常數，`swiftGoldenSweepRoadBed` 的雜湊用編譯後的 Swift 重算。**沒做之前這個測試會紅。**
3. 路基層的回歸測試：隧道口水平、`BuildingGuard` 旁不挖、分塊與整張一致（高低起伏的地面）。
4. 更新小卡（`Sources/GamePresentation/WhatsNewNext/new/`，三語），`check_terms.py --check`。
5. 截圖看近景：還沒有人用眼睛看過結果。

## 要總控決定

- **D9 降不下來**（56 → 56）：全是平坦市區的地下道，決策 611 規定那裡不立洞門。建議把 D9 從這張單的驗收拿掉，或另開一張單改洞門規則或檢查的定義；基準與檢查都沒有動。
- **檢查的台灣場景和遊戲不同**：遊戲會載入 `taiwan_road_levels.dat` 與 `taiwan_water.json`，檢查沒有。加上之後 D11 是 127 → 68，仍高於 60；要不要讓檢查也載入，另外決定。

## 剩下的 56 處 D11

竹東、國姓的長陡巷道（山坡本身太陡）、林口坡的高速公路 8 處（山坡本身超過 5%），以及約 12 處高架與橋的坡道（決策 2256 的範圍）。

## 試過不行的

- 把坡度上限只套在一個滑動範圍內：邊緣會補一段更陡的，或跳 4 公尺。改用重疊方格混合。
- 只放寬壓不下來的那一點：陡坡集中在一處。改成整段平均放寬。
- 讓橋的兩端跟著動：橋的坡度（D1）變差。改成固定。
- 已有實測高程的路用地面算挖填範圍：熊本站的 D11 由 29 變 37。改成以實測高度為準。
