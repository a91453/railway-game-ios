# OPENING-FESTIVAL：1.0 全線開業紀念祭（派工簡報 #267，決策 2173）

## 進度

- **做到哪**：遊戲邏輯、塗裝、煙火、App 畫面的程式都寫了第一版，還沒整體編譯過，也沒跑過任何測試。前一個 session 第 2 次壓縮，照規定停手。
- **已驗證什麼**：`swift build --target GamePresentation -Xswiftc -warnings-as-errors` 通過（Linux、Swift 6.4.4）；`doc_numbers.py --check` 與 `check_terms.py --check` 通過；日文覆蓋還缺 14 句。 塗裝以離線 WebGL 圖看過 18 種列車的車頭（不是遊戲實機畫面）。
- **下一步的第一個指令**：`swift build --build-tests -Xswiftc -warnings-as-errors`（預期測試檔會先紅，修法見「已知會編不過的地方」）。

## 基本資料

- 分支 `claude/project-thread-qyfvqv`，從 `main` 的 `4b19b737` 開出；登記在 #3733（總控代登）。
- 存檔 v131、golden 79、`Sources/GameCore/`、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。活動紀錄存在世界旁邊的 `opening-event.data`。
- 壓縮次數：2。

## 已寫好的

| 部分 | 檔案 |
| --- | --- |
| 活動日期（每年 1/7–1/31，看裝置日期）、三項任務、徽章、紀錄、塗裝開關 | `Sources/GamePresentation/OpeningEvent.swift` |
| 塗裝：深藍車身、金腰帶、「祝」圓頭牌，用模型自己的三角形重新上色，模型包雜湊不變 | `Sources/GamePresentation/Map3DOpeningLivery.swift`、`Map3DChristmasLivery.swift`、`Map3DModels.swift`、`Map3DModelBufferLedger.swift`、`Map3DTrains.swift`、`Map3DNorthernMap.swift` |
| 10 秒煙火（沿用新年煙火的星點） | `Sources/GamePresentation/Map3DOpeningShow.swift`、`Map3DNewYearFireworks.swift` |
| 每小時檢查、手動駕駛、存放位置、明信片標記 | `GameSession.swift`、`GameSession+SimulationLoop.swift`、`ManualDriveSession.swift`、`GameLauncher.swift`、`LauncherPreferences.swift`、`NetworkPostcard.swift`、`ChallengeStory.swift` |
| 活動卡、路線面板開關、站長報告、明信片、3D 地圖 | `RailwayGameApp/Views/` 的 `GoalsPanel`、`ContentView`、`LinesPanel`、`SettingsView`、`StationMasterView`、`PostcardView`，以及 `Map3D/` 四個檔 |
| 三枚徽章與花結 SVG | `Assets.xcassets/OpeningBadge-*.imageset`、`OpeningRosette.imageset` |
| 離線預覽工具（變體 `opening`；改用 lld 並補兩個漏連結的模組） | `tools/model-look/export-winter.sh`、`export-winter-options.swift`、`shoot-livery.mjs` |

任務代號：`firstRun`（有一條線準點行駛 → 1.0 創始站長）、`drive`（手動駕駛或 3D 跟車 → 開業運轉士，明信片加標記）、`stamps`（5 個車站印章或拍到 3D 地標 → 開業印章客，永久解鎖塗裝）。耶誕塗裝與開業塗裝互斥，後選的蓋掉先選的。

## 已知會編不過的地方

1. `Tests/GamePresentationTests/OpeningEventTests.swift` 從沒編譯過：
   - `testTheGameAsksEachHourAndOnTakingTheHandle`：`step(ticks:)` 改 `advance(ticks: 60)`；`canManualDrive` 在 `session.world` 上；之後用 `session.followTrain(train)`、`session.startManualDrive()`（沒有回傳值）。
   - `testTheFirstRun…`：`removeTrain(_:fromLine:)` 改 `world.unassignTrain(train)`。
2. `Tests/GamePresentationStandaloneTests/Map3DPaintLUTTests.swift` 約 409 行：`sortedByModelAndChristmas` 已改名 `sortedByModelAndLivery`，附近用到批次 `.christmas` 的地方一併看。
3. App 的 Swift 檔只讀過，沒有編譯，要看 macOS CI。

## 塗裝還沒修好的

對模型包 1,215 個可上色的模型跑過一次統計，以下是當時的結果（之後又加了 `darkBody`，統計沒有重跑）：

- 九州 787 系：`darkBody` 加了以後車身仍是灰的，只有腰帶與頭牌，等於沒有生效；明日號的客車沒有單獨看過。
- 玉手箱列車的黑色半邊沒有變藍；N700A 車頭稜線與新幹線 500 系車底留有白、灰碎片。
- CT273 蒸汽機車改色零碎（黑、藍、紅混在一起），建議蒸汽機車只掛頭牌與腰帶。
- 輕軌綠色電車的頭牌掛在擋風玻璃上，應降到玻璃下方。
- 文湖線 370 型的頭牌原本一半在連結器後面，已把高度由 0.24 調到 0.32，沒有重拍確認。
- 沒有腰帶：`SUMMERFar`、`ALISHANFar`、`STEAMFar` 的車頭與空的平車（`FREIGHTEMPTY`）。上色面太少：高雄捷運遠景、`MAGLEV`、787 系。
- 香港機場快綫與東涌綫車頭的頭牌超出車長外廓約 0.13 m（判斷門檻是 0.12 m）。
- 還沒看：遊戲大小、夜間、面數增加對預算的影響。

## 還留下什麼（照順序）

1. 編譯通過，修上面兩個測試檔；新增 `Map3DOpeningLiveryTests`、`Map3DOpeningShowTests`（車身變藍、玻璃與燈不變、近景車頭有頭牌、遠景只有腰帶、只用調色盤的顏色；煙火 10 秒結束、白天也看得到、星點數不超過上限、同輸入同結果）；在 `.github/scripts/swift-shards.sh` 補權重（#4229 也在改這個檔）。
2. 跑動到的測試：`OpeningEvent`、`Map3DOpening`、`Map3DChristmasLivery`、`Map3DNewYearFireworks`、`WinterEvent`、`WinterStationMaster`、`Map3DPaintLUT`、`Map3DModelBufferBudget`、`Map3DGlow`、`TrainPaint`、`NetworkPostcard`、`ManualDriveSession`、`ChallengeStory`、`WhatsNew`、`TranslationTable`、`Map3DPaletteGuard`、`Map3DModelPackLock`。
3. 日文：`extract.py --coverage ja` 現在回報 14 句沒有日文；`OpeningEvent.swift` 裡用 tuple 寫的字串可能沒被算進去。先看 `tools/translations/extract.py` 的 `TUPLE_FILES`／`PAIR_FILES` 怎麼收 `WinterEvent.swift`，把 `OpeningEvent.swift` 加進去；再跑 `extract.py --coverage ja`（要 100%）與 `check_terms.py --check`（要 0 違規）。
4. 更新小卡：`Sources/GamePresentation/WhatsNewNext/new/2026-12-25-2173-opening-festival.txt`（中文 60 字以內，不寫「舊版」）。
5. `docs/decisions/2173.md`：寫明每年都會辦、煙火等 3D 地圖開著才放、與耶誕塗裝互斥、Android 還沒做、五個角度的理由、參考來源沒有限時活動可沿用（決策 788、795）。`docs/UI_THEME.md` 補徽章與花結的顏色。跑 `doc_numbers.py --check`。
6. 截圖測試加在 `RailwayGameApp/UITests/WebsiteScreenshotTests.swift`（照 `testNewYearFireworks`，啟動參數 `-screenshot-opening-event`），拍活動卡、路線開關、3D 塗裝、煙火；`website-screenshots.yml` 只跑一次，圖列給總控看。
7. CI 全綠後才向總控回報完成。

## UNVERIFIED

- 所有測試（新的與既有的）與 `--build-tests` 都沒有跑過；日文覆蓋跑了但沒到 100%。
- App 的編譯、實機與 Simulator 畫面都沒有看過。
