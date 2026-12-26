# SKY-GATE-BRIDGE：關西機場聯絡橋（Sky Gate Bridge R）接進 3D 地圖

派工簡報 #291，決策 2236。分支 `claude/project-thread-az54ar`。
**上下文壓縮 2 次，依規則停手，由新的工作串接手。這張 PR 還不能合。**

## 進度

- 做到哪：模型、放置、軌高、上層公路都已寫好，編譯通過；**買了 JR 機場線之後橋沒有站出來**，這是第一個要修的。
- 已驗證什麼：`swift build --build-tests -Xswiftc -warnings-as-errors` 通過；相關舊測試通過；新測試類別有紅（下面逐項列）。
- 下一步的第一個指令：在 `Map3DLandmarkRailDecks.swift` 的 `stands(_:under:)` 印出第一段不合格的軌道（位置、高度、離橋中線多遠），再跑 `GamePresentationTests-test-runner GamePresentationTests.Map3DSkyGateBridgeTests/testJRsTrainsRunOnItsLowerDeck`。

存檔版本 131、golden schema 79、三個 fixture 目錄、`GameCore`、`Android/` 都沒有動。

## 總控已裁決（A 案，2026-12-26）

1. 橋段範圍內 JR（關空線、はるか）的軌條頂鎖在 10.0 m。
2. 南海機場線維持現狀（決策 1349、2049 不動），南海的鋪線指紋不可變。
3. 整座橋往南（往機場方向的左手邊）移約 2.3 m，讓 JR 雙線落在下層兩側護欄內；下層路面到公路層天花板 7.43 m。
4. PR 列出 `jrwest:HRK` 鋪線指紋的前後值與理由。
5. 三個 fixture 目錄或南海指紋若有變動，停手回報。

## 做了什麼

| 檔案 | 內容 |
| --- | --- |
| `Map3DSkyGateBridgeMesh.swift` | 四種構件的近、遠模型，由 `tools/landmarks/glb_to_swift.py --turn 0 --raise 4.0` 產生。近／遠面數：桁架孔 3,596／1,224、桁架端墩 740／240、引道箱 1,604／368、橋台 520／200 |
| `Map3DSkyGateBridge.swift` | 轉折點、孔數、橋的線形（工作室量測表裡避開臨空町匝道的那一組）；彎道兩側的端面照轉折角的一半斜切；`Map3DBaseMap.carried(on:)` 把地圖的兩股高速公路放上上層。共 34 件，海上第 1 座橋台不放（遊戲那裡接著自己的臨空引橋） |
| `Map3DLandmarkRailDecks.swift` | 地標軌床可以是折線，各自有寬度與自己的樓板高度；只鎖 JR 的軌高 |
| `RealRailStructures.swift` | OpenStreetMap way 394999725 在橋的臨空町端切開，只有橋上那段帶軌高 |
| `Map3DSceneTrack.swift`、`Map3DOverheadLine.swift` | 軌條與樓板之間補道碴與側牆，電桿腳站在樓板上 |
| `Map3DGuanduBridge.swift`、`Map3DTrussBridges.swift` | 上層公路借用既有的拱橋橋面規則。`Map3DRoadBridgeBuilder.swift` 被 Android 測試鎖住雜湊，所以沒有動 |
| `Map3DLandmarkInstances.swift` | 直的桁架孔共用一份網格，可以沿長度微調 |
| `Map3DSceneAssembly.swift` | 呼叫上面兩步 |

既有測試改了三個：`Map3DLandmarkInstancesTests`（多一個共用原型）、`Map3DLandmarkRegistryTests`（預算算進這座橋）、`Map3DOunaskoskenSiltaTests`（關西多出帶軌高的橋）。

## VERIFIED（雲端 Linux，Swift 6.4.4，2026-12-26）

- 編譯連測試通過，0 警告。
- 通過：`Map3DOunaskoskenSiltaTests`、`RealRailStructuresTests`、`Map3DLandmarkInstancesTests`、`Map3DLandmarkRegistryTests`、`Map3DRinkuGateTowerTests`（合計 29 項）、`Map3DLandmarkColoursTests`、`Map3DMemoryAndVertexManifestTests`（合計 21 項）。
- 新類別 `Map3DSkyGateBridgeTests` 通過 2 項：`testALineBoughtBeforeItIsLeftAsItWas`、`testThePiecesAreTheStudios`。
- 南海 `nankai:NKA` 指紋沒有變。

## 現在是紅的

1. **買了 `jrwest:S` 的每一種順序，橋都不站出來**：`testJRsTrainsRunOnItsLowerDeck` 與 `testItStandsWithTheTrackOnIt` 紅。沒買線、只買南海時會站出來。表示 `stands(_:under:)` 認為有一段軌道不在軌床上；是哪一段、差在高度還是左右，還沒查。`testALineBoughtBeforeItIsLeftAsItWas` 的通過因此還不能當證據：現在不管怎樣橋都不站。
2. **上層公路在某些地方沒有照著走**：`testTheRoadRunsOnItsUpperDeck` 紅。車道中心離橋中線應為 7.4 m，有些點只有 0.25–7.35 m；也有點不在橋面範圍內。像是往另一側切過去的一段，可能是匝道或橋端銜接，還沒查。
3. **`testTheSpansAreTheStudiosTable` 當掉**（陣列超出範圍），它後面的 `testTheSpansMeetAtEveryJoint` 因此沒有跑到。
4. **`TokyoCorridorEngineATests.testKansaisStoreysAndLanesAreLaidAsBefore`**：`jrwest:HRK` 由 `79c5f3a2351ed571` 變成 `b602e1a6fc4b120a`，其餘三條不變。總控已准許這一條變動，但修第 1 點可能再改到它，**等橋修好才更新期望值**，不要先改成綠的。

## UNVERIFIED（都還沒跑）

- 任何預覽圖或遊戲畫面。這座橋在遊戲裡長什麼樣子，目前沒有人看過。
- `KansaiRailwaysTests`、時刻表檢查、`Map3DSceneBudgetTests`、拱橋與桁架橋各類別、`TokyoCorridorEngineATests` 的其他項目、整套測試、iOS 與 Android 建置。
- 遊戲自己畫的路燈會不會和模型的路燈重複；沒買南海時，它的背景軌道會不會穿過橋。

## 還留下什麼

1. 修上面四項紅的，再跑 UNVERIFIED 那幾類。
2. 出預覽圖：近、遠、彎道接縫、兩端銜接、買線前後；做 `docs/art/` 的總覽圖一張。
3. `docs/decisions/2236.md`（照 2162 的格式，含五個角度、找過什麼、指紋前後值）。
4. `DataSourceCredits+Kansai.swift` 加這座橋（OpenStreetMap ODbL、国土地理院），日文翻譯表與 Android 的出處頁要不要同步，先看其他關西地標怎麼做；跑 `check_terms.py --check`。
5. `WhatsNewNext/new/` 一張更新小卡。
6. 地區素材包不會匯出這座橋（它不在地標登記表裡，和臺灣的桁架橋一樣），在 PR 寫明。
7. 私有素材庫的配對 Draft PR：接回紀錄、經驗檔、模型清單。還沒開。
8. 兩張都全綠後回報總控。
