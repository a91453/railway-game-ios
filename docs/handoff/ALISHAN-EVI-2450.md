# ALISHAN-EVI-2450 阿里山林鐵森里號（Evi）接入遊戲

派工簡報 #388，決策 2450（`docs/decisions/2450.md` 還沒寫），分支 `claude/project-thread-m1dm8v`。存檔（131）、golden schema（79）、`GameCore`、`TrainType` 與 `swift-shards.sh` 都不動。前一個實作串已壓縮 2 次，停手交接；總控希望 12/31 完成。

## 進度

- 做到哪：程式、Swift 測試檔與 Android 檔都寫完；**測試一個都還沒跑**，決策檔、預覽圖、鎖檔、配對 PR 還沒做。
- 已驗證（Linux，Swift 6.4.4）：`swift build --target GamePresentation -Xswiftc -warnings-as-errors` 通過；`check_terms.py --check`、`doc_numbers.py --check`、`tools/meshpack/test_packs.py`（4 個）通過；轉檔六支網格 0 掉面（近景車頭 6,934、中間車 3,446、尾車 4,856；遠景 2,674、1,058、1,470）。
- 下一步：`swift build --build-tests -Xswiftc -warnings-as-errors`，再跑「還留下什麼」第 1 項。

## 做了什麼

- 網格 `Map3DAlishanEviMesh`（毫米轉檔、M3MP），由 `glb_to_swift.py --materials red,redShade,gold,champagne,roofSilver,silver,steel,darkSteel,iron,charcoal,roofGrey,glass,cabGlass,headlamp,taillamp,amber,copper` 產生。
- `Map3DAlishanEvi`：外觀鍵 `alishanEvi`，機車、中間車、駕駛拖車三種車，`ownLengths`，六節 75.4 m，可 2–8 節。燈走 `Map3DTRADiesel.litEnds`，兩個自由端各有白燈與紅燈。
- 車門 `Map3DTrainDoorTable`、`Map3DTrainDoors`：中間車與尾車每側一扇，外推 18 mm、滑 720 mm；機車不開門。
- 真實林鐵本線（`AFR_MAIN`、`AFR_ALISHAN`）單號車是森里號、雙號車是 DL-38；支線照舊只有 DL-38。
- 換外觀：`tw.mountain.narrow762`（經典）與新的 `tw.mountain.evi762`。買下的林鐵本線也能換，靠規則的 `allowsAcquiredRealLineOverride`；其他買下的線維持不能換。玩家選經典款時，單號車也是經典款。
- 名稱、車庫故事、展示、更新小卡三語齊全。
- Android：外觀規則與引擎、真實列車、站名牌位置、區域素材包都照 Swift 改了，測試也加了。

## 還留下什麼

1. **跑測試，失敗就修。** 新的 `Map3DAlishanEviTests` 從沒編譯過，數值（車高、窗面積、燈的位置）是照素材量測寫的，第一次跑可能要改測試或改程式，先查清楚是哪一邊錯。其他要跑：
   - 列車：`Map3DTrainRegistryTests`、`Map3DTrainSetTests`、`Map3DTrainDoorsTests`、`Map3DTrainOwnGlassListTests`、`Map3DTrainOwnGlassTests`、`Map3DTrainMaterialTests`、`Map3DTrainAutoSmoothTests`、`Map3DTrainBoardAnchorsTests`、`Map3DTrainBoardTests`、`Map3DChristmasLiveryTests`、`Map3DPushPullTests`、`Map3DAlishanTests`、`Map3DRealTrainsTests`。
   - 素材包與預算：`Map3DModelPackLockTests`、`Map3DModelPackSizeTests`、`Map3DMotionBudgetTests`、`AndroidScene3DPackTests`、`AndroidScene3DRegionalPacksTests`。
   - 選單與文案：`TrainAppearanceOverrideTests`、`RealLineStockTests`、`RealLineStockNamesTests`、`DiscoveryHintsTests`、`WhatsNewTests`、`GarageDioramaTests`、`StoreReadinessTests`、`TrainPortraitTests`。
2. `RealLineStockTests` 加 `afr:AFR_ALISHAN` 一案（雙號 `ALISHAN`、單號 `alishanEvi`、線名）。
3. 鎖檔 `tools/train-models/locks/alishanEvi.json`：`tools/train-models/run.sh OUT --ids … --lock`，先寫到暫存資料夾再比對，檔尾補換行。
4. Android JVM：`cd Android && LC_ALL=C.UTF-8 ./gradlew --no-daemon :app:testDebugUnitTest -x checkJniLibs --tests '*類別名'`。先跑 `TrainAppearanceOverrideEngineTest`、`RegionalM3daRuntimeResolverTest`、`Map3DStationsGroundTrainsEnginesTest`、`TrainBoardAnchorsTest`，再完整跑一次；Android 測試裡鎖住的 Swift 檔 SHA 也要核對。
5. `docs/decisions/2450.md`（五方視角、拆分四檢核、VERIFIED／UNVERIFIED）與預覽圖 `docs/art/alishan-evi-2026-12-30/`（全列日、夜、開門、推拉對照；JPEG，標明 Linux 預覽）。
6. 私有素材庫的配對 Draft PR（經驗檔、`MODEL-INVENTORY.md`）、#3733 留言、CI 全綠後照簡報回報。

決策檔要寫到的事：

- 官方資料（<https://afrch.forest.gov.tw/AllNews/0079807>）說森里號行駛嘉義到阿里山的本線，機關車 1 節加客車 5 節，不跑神木、沼平、祝山支線，所以只在本線交錯。
- 示範列車一律機車在前，這是既有限制；推拉的燈只在玩家的列車看得到。
- 機車沒有 `glass` 面，夜間不亮；尾車駕駛室用 `cabGlass`，也不亮。
- Android 的換外觀只有引擎層，畫面還沒接。
- `Map3DTrainBoardAnchors` 的 `hauled` 用字面值 `"alishanEvi"`，因為 Android 的測試用正規式讀引號裡的字。

## UNVERIFIED

所有 Swift 測試、Android JVM 測試、`swift build --build-tests`、iOS 編譯、iPhone 與 Android 實機畫面與幀數。
