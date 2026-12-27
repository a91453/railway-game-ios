# ANDROID-PR184C：Android 開放購買真實鐵道（決策 2291，做到一半）

## 進度

- 做到：資料讀取、路網追蹤、九州新幹線票價、機廠實測資料、`AndroidRealLineSource` 都寫好、編得過；**還沒接進遊戲、沒打包、沒有測試**，玩家看到的和以前一樣。
- 已驗證（本機 Mac，JDK 21）：`:app:compileDebugKotlin` 成功；既有的 `*RealLine*`、`PlayComplianceGuardTest`、`VulkanFallbackPolicyTest` 通過。新程式一行都還沒被測試跑過，也沒讀過真的資料檔。
- 下一步的第一個指令：`cd Android && ./gradlew :app:compileDebugKotlin --no-daemon -x checkJniLibs`，過了就做下面「還留下什麼」第 1 項。

## 工單

- 分支 `feat/2291-android-pr184c-real-line-source`，從 `main` 的 `2c6811985` 開出。存檔 131、golden schema 79、GameCore 都不動。
- 停在這裡的原因：實作 session 第二次 context 壓縮（CLAUDE.md「Decisions and handoffs」）。壓縮次數：2。
- `docs/decisions/2291.md` **還沒寫**；等數字量出來再寫。
- 工單原文要求：做完開正式（非草稿）PR；不自己合併；不用 `pkill`／`killall`；本機 Swift 編譯與測試用 `/usr/bin/lockf /tmp/alongtheline-swift-build.lock` 包起來；Gradle 加 `--no-daemon`。

## 已經寫好的檔（`Android/app/src/main/kotlin/io/github/a91453/railwaygame/`）

| 新檔 | 移植自 | 內容 |
| --- | --- | --- |
| `RealRailwayFiles.kt` | `RealRailways` 的讀檔、`RealLineRuns` | 串流 JSON 讀取、車站、班次、結構、月台端點、運量、路線顏色、島式月台表 |
| `RealRailwayTracesEngine.kt` | `RealRailwayTraces` | 沿真實股道找路；橋與隧道的區段 |
| `RealLineDepotTracesTandemEngine.kt` | `RealLineDepotTraces` 的內湖、木柵、淡海、富合 | 四座機廠的 OpenStreetMap 股道 |
| `KyushuShinkansenFaresEngine.kt` | `KyushuShinkansenFares.swift` | 九州新幹線票價 |
| `AndroidRealLineSource.kt` | `RealLineLaying.offer`、`joinedTracks` 的資料端 | 依世界的錨點選地圖；背景載入、只留一張地圖的資料；檔案缺或壞就是「沒有路線可買」；`AndroidRealLineEnvironment` 提供地面、國家出資的軌道、票價 |

改到的既有檔：`RealLineDesk.kt`（`RealLineSource.prepare`，預設什麼都不做，還沒有人呼叫）、`RealLineAcquisitionPlanning.kt`（`Geography` 加 `whenJoining`、`shown`，還沒有人讀）、`RealLineAcquisitionStations.kt`（`mostEndLoops`）。

## 還留下什麼

1. **計畫引擎和 iOS 不同的四處**（`RealLineAcquisitionPlanning.kt`）：
   - 機廠：`drawing()` 改成 `options.realDepots` 時 `bought(runsID, false, …)`、否則 `sites(runsID)`；`laidOffer()` 的 `bought(runsID, true, …)` 改成 `false`。現在會把 27 座真實股道機廠全用上，iOS 預設只用 8 座（`boughtOnRealTracks`）。
   - `options.joining` 時改用 `geo.whenJoining`。
   - `join()` 用中文站名找分岔前的車站，英文與日文會找不到；要連 `geo.shown(站名)` 一起比。
   - 阪神難波線拿掉尼崎時，班次的停站序號要一起減一。
2. **接線**：`RealLineDesk.look` 在 `sale` 之前呼叫 `prepare`，載好後回 GameCore 執行緒、世界沒換才重看；`GameSession` 的 `realLineSource` 由 `MainActivity` 傳入（`VulkanFallbackPolicyTest` 會找 `session = GameSession(` 這串字）；海外資料夾用 `PlayAssetDeliveryFactory` 的 `externalBasemapRoots()`，用完要 `close()`。
3. **打包**：
   - 台灣：`Android/app/build.gradle.kts` 的 `copyGameAssets` 加上 `RealRailways` 裡 `RealRailwayData.TAIWAN_FILES` 列的檔，放到資產的 `realrailways/`，並加進測試的輸入。原始大小約 5.2 MB；基底約 103 MB，`check-aab-size.py` 200 MB 才警告，所以放 APK 即可。壓縮後的大小還沒量。
   - 海外：`tools/android-probe/stage-pad-packs.py` 替香港、九州、京阪神、羅瓦涅米各加五個檔（`RealRailwayData.MAP_FILES`），檢查缺檔與壞檔，`--selftest` 補案例。`pack_taiwan_3d` 仍不能有 `mappacks`。
4. **測試** `AndroidRealLineSourceTest.kt`：平溪、集集、高鐵、香港、九州的真實資料載入與購買往返（存檔再開、`GameWorldCodableEngine.invariantViolation`），缺包與壞檔安全退回，顏色、島式月台、機廠股道和 Swift 原始碼逐項對照。做法照 `RealLineAcquisitionRealDataTest.kt`。
5. **量測**：每張地圖用新遊戲的實際大小，列出哪些線會上架、哪些真的買得下來、各花多久。
6. **文件**：`docs/decisions/2291.md`（五方角度、移植對照表），決策 2214「目前玩家看不到這個功能」補後記；更新小卡（日文要加在 `Translations/Japanese_*.swift`）或照決策 2289 寫明隨 Android 184 的更新說明。

## 和工單寫的不一樣，決策裡要講清楚

- **74 條不會全部買得到，最多 68 條**：香港的班次檔只有機場快綫、東涌綫、落馬洲支綫、康城支綫、南港島綫、迪士尼綫；其餘六條沒有班次，iOS 也沒有上架。
- **板南線不在 74 條裡**（iOS 也不賣），只有畫線資料；測試驗載入，不驗購買。
- **Android 台灣新遊戲的地圖是臺北—桃園周圍 65.5 公里見方**，集集線、高鐵全線、高雄與臺中不完全在圖上，所以不會上架。測試要另開以該線為中心的大世界。
- 決策 2214 的引擎還不做直通運轉與共用路廊（例如機場快綫和東涌綫）；`AndroidRealLineEnvironment` 對這幾項不做事。
- 舊的簡化版路線目錄（`rg_world_catalog_*`）也賣同樣的線，兩者怎麼並存還沒決定，要問總控。

## 會撞到的工作

- 決策 2290（台灣高鐵苗栗站）會改收購引擎的 Kotlin 檔與雜湊鎖，可能碰到 `RealLineAcquisition*.kt`。

## UNVERIFIED

- 新檔的執行結果、完整的 `:app:testDebugUnitTest`、`:app:lintDebug`、`stage-pad-packs.py --selftest`（還沒改它）、真機。
