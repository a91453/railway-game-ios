# Android 3D 地圖接四個引擎（簡報 #371，決策 2403）

## 進度

- **做到哪**：隧道與 GPU 分級完成。`RoadLand3D.kt`（路床、擋牆、切開的地面、遠景地面、護牆路燈、伸縮縫）寫好、接上、編譯得過，**沒有測試，也沒拿任何地圖跑過**。這個 session 壓縮 2 次，照規則停手。
- **已驗證什麼**：見 `docs/decisions/2403.md` 第 7 節。
- **下一步的第一個指令**：寫 `RoadLand3DTest.kt`，再 `cd Android && ./gradlew :app:testDebugUnitTest -x checkJniLibs --tests '*RoadLand3DTest'`

分支 `claude/project-thread-iess70`。存檔 131、golden 79、`GameCore` 都不動。認領在 #3733。

## 還留下什麼（照順序）

1. **`RoadLand3D` 的測試**。輸入用真的網格最有用：私有的專案檔案夾裡有兩份匯出（台灣新遊戲：147,816 頂點、221,724 索引，地面全平；示範存檔 `v107-terminal-platform-wait`：136,456 頂點、204,684 索引，台北車站附近的大道埋在地面下 6–14 m）。要查：
   - 每個三角形的繞向與法線相符（材質是單面的，反了就看不見）；
   - 切開的地面加上切掉的面積等於原本的面積，塊與塊之間沒有縫；
   - 路面在地面上、沒有被地面蓋住；路的兩端有擋牆；
   - 平的地面不該多出擋牆；
   - 沒有路、讀不到地面時回 `null`，照原樣畫。
2. **量數字**：多出幾個頂點與三角形、`RoadLand3D.of` 要多久。現在每次換地都要先算完才換畫面（`FilamentMap3D` 開頭的 `laidLand`），太慢的話第一次開 3D 會空等。
3. **遠景地面**：第 3 級、3% 遲滯、鏡頭近於 2,400 m 不換，要有接線測試；有水的塊與地圖邊緣的塊不換。
4. **路上的車**：`StreetRoads3D` 走 `RoadLand3D.Avenue` 的高度，要有測試（折點、等紅燈的位置、切開的地面不再擋路）。
5. **護牆路燈與伸縮縫**：`Scene3DMeshData.elevatedRoads` 固定是空的。測試照 `Map3DRoadParapetLampsEngineTest.kt` 的 `ElevatedRoadScenes` 給一條高架路，看燈與縫的數量、夜裡才亮（`SURF_GLOWING`）。Android 沒有橋面光圈那一步。
6. **`rg_world_tunnels_3d` 的 Swift 測試**，放 `Tests/GameCoreCTests/`。
7. 決策 2403 第 3 節寫「還沒查」的四格，查完改寫；找到的蟲在範圍內就修並加測試。
8. 之後整套 Android 測試、CI 全綠，才請總控審。

## 容易踩到的

- 五條大道在 GameCoreC 的網格裡各是一個 12 頂點的長條（4 個頂面、兩側各 4），`RoadLand3D.read` 靠路面的 surface 認出來。GameCoreC 改了 `addBeam` 就要一起改。
- 路床引擎的空間雜湊會略過跨 100 格以上的長線段，所以每 400 m 切一段（`PIECE`）；一條大道比引擎最寬的路床寬，所以並排鋪成好幾條車道。
- 引擎的圖層要換成 Android 的 surface（`RoadLand3D.append`），認不得的會畫成一般材質。
- 讀 `FilamentMap3D.kt` 原文的測試很多，改接線之後至少跑 `*WiringTest`、`CarPose3DPlacementTest`、`StreetTraffic3DTest`。
- C 介面加函式要同時改 `GameCoreC.h`、`GameCoreJNI.c`、`GameCoreNative.kt`，與 `LineTimetableCardTest` 裡的函式數（現在 52）。
- iOS 的 `.apple11` 若 CI 的 SDK 沒有，就拿掉那一項。
