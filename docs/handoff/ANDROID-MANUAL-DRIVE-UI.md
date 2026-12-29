# ANDROID-MANUAL-DRIVE-UI：Android 手控駕駛的畫面與操作（決策 2405，做到一半）

## 進度

- **做到哪**：控制器、軌道、HUD 文字與結算接線寫好並編譯通過；**畫面還沒做、還沒掛進遊戲**，玩家目前看不到任何改變。
- **已驗證**：見下面〈驗證〉。
- **下一步的第一個指令**：`sed -n '18,230p' Android/app/src/main/kotlin/io/github/a91453/railwaygame/ManualDriveController.kt`（先看控制器給畫面什麼），接著寫 `ManualDriveOverlay.kt`。

分支 `feat/2405-android-manual-drive-ui`。實作 session 到第二次 context 壓縮，照 `CLAUDE.md`〈Decisions and handoffs〉停下交接（壓縮次數：2）。存檔版本 131、golden 79 不動；GameCore、`GameCoreNative.kt`、`FilamentMap3D.kt` 都沒改。

## 做了什麼

以下都在 `Android/app/src/main/kotlin/io/github/a91453/railwaygame/`。

| 檔 | 內容 | 對照的 iOS |
| --- | --- | --- |
| `ManualDriveTrack.kt`（新） | 從存檔讀這班車到下一站的軌道、限速、坡度、隧道；接手判定（剩 300 m 以上、沒超過 ATS-P 曲線）；車廂站位 | `ManualDrive*`、`TrainDrive` |
| `ManualDriveHudText.kt`（新） | 停車對準條、警示、連跑成績與三語文字 | `Map3DDriverHUD` 與停車條、連跑 |
| `ManualDriveController.kt`（新） | 等車、接手、駕駛、停站、開關門、下一站、再開一次、結算；`SessionManualDrivePort` 接 `GameSession` | 手控駕駛的 model |
| `GameSession.kt` | `manualDriveSnapshot`、`settleDrivenRun`、`askGameCore` | |
| `CarPose3DPlacement.kt` | `CarPoseFrame.replacing` | |

C 介面沒有手控駕駛的資料，所以在背景讀一次存檔，並以當下的遊戲秒接手。結算走 `RealLineHandover`，和改編組同一條路。3D 地圖照舊讀 `frameFlow`、`followedTrainFlow`，改由控制器的 `frames`、`followed` 餵進去，`FilamentMap3D.kt` 因此不必改。

## 還留下什麼

1. **`ManualDriveOverlay.kt`（Compose）**：跟車卡上的「駕駛」鈕；抬頭列（路線、下一站、距離、早晚分、暫停、視角、停車輔助、結束）；停車條、前方停車與警示；速度與限速；把手（拖曳、點上下半、EB 鍵，點按不會進 EB）；成績卡（開關門、下一站、再開一次、完成）。用 `withFrameNanos` 呼叫 `controller.step`。觸控至少 48 dp、無障礙標籤、減少動態效果。
2. **掛進 `GameScreen.kt`**：`frames`／`followed` 換給 `FilamentMap3D`；駕駛時收起平常的 HUD；返回鍵與 Escape 先結束駕駛。有測試把這個檔當文字讀，`frameFlow = session.frame,` 要仍然出現（一般地圖那一處有）。
3. **`AppPreferences.kt`**：記住停車輔助（iOS 的鍵是 `manualDriveStopAssist`，預設開）。
4. **測試**：新的三個檔還沒有任何測試。軌道對 `QuadVehiclePoseEngine.worldPath`；用 `SaveFixtures/`（只讀）的 `v107-full-end-south-island.json`（1 號車）、`v107-night-terminal-berths.json`（5 號車）、`v58-curve-speed-limits.json` 測接手；用假的 port 測控制器；結算；接線。
5. **雙平台稽核收尾**與 `docs/decisions/2405.md`（還沒寫）。到目前為止對過、一致的：`ManualDriveEngine.kt` 的常數與單位、雪地與下坡的前方停車、空的坡度清單、三語文字。**還沒找到真的 bug**，所以沒有改 `ManualDriveEngine.kt`。
6. 新畫面，照〈Screenshots〉要總控看過截圖才合併。

決策裡要寫明的已知差異：玩家開的車不隨軌道超高傾斜；結算後軌道超高要到下次重建場景才再出現（和改編組相同）；暫停營運路線的存檔不收結算（有評分、沒有獎勵）；開關門是 Android 才有的，不影響評分；沒有段位音、停車視角、停車標、喇叭與拍照選單、挑戰模式、把手方向設定。

同一批檔案：決策 2403 的分支 `claude/project-thread-iess70` 也改 `GameSession.kt`（3D 場景那一段），這裡加的在明信片與護照那一段。

## 驗證

- **VERIFIED（作者的 Mac，JDK 21，2026-12-29）**：`:app:compileDebugKotlin` 通過，這次新增與改到的檔案 0 警告；`:app:testDebugUnitTest` 5733 個、0 失敗（全是原有的測試，這次沒有新增）；`doc_numbers.py --check` 差異 0；`check_terms.py --check` 0。Gradle 都加了 `-x checkJniLibs`，因為本機沒有編 GameCore 的 `.so`。`JAVA_HOME` 要直接指到 JDK 21，`/usr/libexec/java_home -v 21` 在那台 Mac 找不到。
- **UNVERIFIED**：新的控制器、軌道、結算只編譯過，沒有執行過；沒有畫面、模擬器或實機結果。原有檔案（例如 `FilamentMap3D.kt`、`Map3DStreetLifeEngine.kt`）在改動前就有編譯警告，沒有處理。
