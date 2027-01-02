# Android App 殼（決策 1117 / 1184 / 1185，Android 2D & 3D）

一個 Jetpack Compose 的 App：支援在 **2D（MapLibre Android）** 與 **3D（Google Filament 1.82.0，Vulkan／GLES 3.0 雙後端）** 之間即時切換，載入同一份存檔並讓 GameCore（Swift）持續推進時間。背景音樂見決策 1868；存檔同步、上架仍不在這裡。

**硬體門檻（決策 1876、2605）**：Android 13（`minSdk = 33`）以上，manifest 要求 Vulkan 1.3（`0x00403000`）、OpenGL ES 3.0 與觸控螢幕（`android.hardware.touchscreen`，決策 2605），三者都是 `required="true"`；不符合的裝置在 Google Play 看不到、裝不了。正式發版 AAB 僅收錄 `arm64-v8a`（Debug APK 維持 `arm64-v8a`＋`x86_64` 供 CI 模擬器與開發使用）。合併後的 manifest 由 `verify<Variant>MergedManifestFeatures` 守著，不照這個門檻就建不出來（決策 1938）。這只是商店的篩選，側載不受限；裝得了但 Vulkan 驅動出錯的機器，App 內仍會改用 OpenGL ES 3.0，再不行才回 2D（決策 1814）。

## 怎麼接

```
Kotlin  GameSession（自己的執行緒，每 0.1 秒一個 tick）
   │      2D: GameCoreNative.advance / trains(direct ByteBuffer)
   │      3D: GameCoreNative.trains3d / sceneMeshCounts / sceneMeshCopy / timeOfDay / lighting3d
   ▼
JNI     Sources/GameCoreJNI/GameCoreJNI.c（JNI_OnLoad 裡 RegisterNatives）
   ▼
C ABI   Sources/GameCoreJNI/include/GameCoreC.h 的 rg_* 函式
   ▼
Swift   Sources/GameCoreC/{GameCoreC,Scene3D}.swift（@c 匯出）→ GameCore
```

- `libGameCoreC.so` 只連 GameCore 與 `FoundationEssentials`（讀存檔的 JSON），不連完整的 Foundation，所以沒有 ICU。
- 2D 列車位置（每列 5 個 double）與 3D 列車姿態（每列 8 個 float）皆直接寫進 Kotlin 的 direct `ByteBuffer`，過 JNI 不複製。
- 3D 場景（決策 1184／1185）：
  - 材質：`Android/materials/map3d_vertex.mat` 以 Filament 1.82.0 的 `matc -a opengl -a vulkan -p mobile -S -V skinning,ssr,vsm,stereo` 預編譯為 `app/src/main/assets/materials/map3d_vertex.filamat`（同時含 Vulkan SPIR-V 與 OpenGL ES 3.0 shader，支援幕牆格線、樓層線、屋瓦肋條、4 波動態水面波紋與天空 Fresnel、夜間亮窗與台北 101 漸層照明、道路黃光路燈暈，並依遊戲時鐘連動日夜色溫與曝光後線性自發光）。重編見下面「重編 3D 材質」。
  - 單站剖視檢視器（決策 1853）：材質 `Android/materials/map3d_cutaway.mat` 用同一組 `matc` 參數預編譯為 `app/src/main/assets/materials/map3d_cutaway.filamat`。車站網格在建置時由 `Android/cutaway/pack_station_mesh.py`（只要 `python3`）從 `Sources/Map3DMeshData/Map3DMinquanWestMesh.swift` 打包進 APK，repo 裡不放第二份。
  - 聖誕雪橇（決策 1973、2102）：12/1 到 1/6 由 `ChristmasSleighEngine.kt` 決定何時飛、飛到哪。網格在建置時由 `Android/sleigh/pack_sleigh_mesh.py`（只要 `python3`）從 `Sources/Map3DMeshData/Map3DReindeerMesh.swift` 打包進 APK，repo 裡不放第二份。
  - 街道車輛（決策 2335）：台北的 3D 地圖在畫出來的大道上有車流，多寡由設定的「道路車流」決定。模型在建置時由 `Android/street/pack_street_vehicles.py`（只要 `python3`）從 `Sources/Map3DMeshData/` 打包進 APK，repo 裡不放第二份；三款公車另有 `buses.bin`，說明在 `Android/street/README.md`。
  - 目前地名（決策 1907）：鄉鎮市區的名稱與界線在建置時由 `Android/places/pack_townships.py`（只要 `python3`）從 iOS 的 `taiwan_place_names.json` 取出，不含村里與聚落。
  - 人口格網（決策 1950）：路網全覽的人口與服務範圍圖層用的居民與工作，在建置時由 `Android/population/pack_population.py`（只要 `python3`）從 iOS 五張地圖的 `*population.json` 打包，每張地圖一個檔，repo 裡不放第二份。
  - 遠山與天際線地標（決策 2371）：同一份 `map3d_vertex.mat` 另外編成 `map3d_vertex_air.filamat`（`-V skinning,ssr,vsm,stereo,fog -DMAP3D_OWN_AIR -Pname=Map3DVertexAir`），只給遠山與天際線地標用；讀不到時不畫遠山，其他照舊。遠山的高程在建置時由 `Android/horizon/pack_horizon_heights.py`（只要 `python3`）從 iOS 五張地圖的高程檔取每 4 × 4 格的最高值，repo 裡不放第二份。
  - 列車的 LED 目的地燈箱（決策 2376）：字形在建置時由 `Android/glyphs/pack_board_glyphs.py`（只要 `python3`）從 `Sources/GamePresentation/Map3DBoardGlyphsData.swift` 打包進 APK，repo 裡不放第二份。位置規則在 `TrainBoardAnchors.kt`，和 iOS 的 `Map3DTrainBoardAnchors.swift` 要一起改。
  - 地標與車輛：`app/src/main/assets/scene3d/taipei_pack.m3da`（`M3DA` v2，36-byte 頂點，相同的只存一次，決策 2481）由 `GamePresentation` 的 `AndroidScene3DPack` 打包 14 座真實台北地標（`Map3DTaipeiLandmark`）與工作室車輛（`Map3DTaoyuanAirport` 1000/2000、`Map3DEMU3000`），保留 `u/v` 公尺紋理座標與表面分類／地標種子（`RGVertexSurface`），由 `AndroidScene3DPackTests` 鎖住；更新模型後可用 `ANDROID_SCENE3D_WRITE=1 swift test --filter AndroidScene3DPackTests` 重寫。
  - 地形、高架箱梁／橋墩、軌道、藍頂月台與台北低面數建築由 `GameCoreC` 即時依 `GameWorld` 建置為 36-byte Filament 頂點緩衝（`POSITION` + `TANGENTS` + `COLOR` + `UV0` + `CUSTOM0` 表面分類與種子）。
  - 測試啟動參數：`adb shell am start -n io.github.a91453.railwaygame/.MainActivity --es view 3d --es preset taipei`（`preset` 可選 `overview` / `taipei` / `101` / `train`，台灣以外的地圖 `taipei`、`101` 是該地圖的核心車站與代表地標（決策 1838）；`--ez opengl3d true` 強制驗證 OpenGL ES 3.0 後端；`--ei speed 600` 以每 tick 60 遊戲秒測試日夜交替；`--ef focusX <m> --ef focusZ <m> --ef focusDistance <m>` 可將鏡頭對準指定 3D 座標，例如 `-1480`、`80` 看淡水河；`--ez demo true` 不接續存檔、直接開內建示範局，也不寫自動存檔）。
- 底圖：`app/src/main/assets/basemap/style-*.json` 是 GamePresentation 的 `BaseMapStyle` 產生的（`AndroidBaseMapStyleTests` 鎖住；`BaseMapStyle` 改了就用 `ANDROID_STYLE_WRITE=1 swift test --filter AndroidBaseMapStyleTests` 重寫）。圖磚、山影、字型是 iOS 那份 `RailwayGameApp/Resources/BaseMap/`，建置時複製進 APK，repo 裡不放第二份。
- 海外地區資源包（決策 2232，Google Play Asset Delivery）：Android 1.0 不架設公開 HTTP CDN，四個海外上架地區改走官方 Play Asset Delivery（`com.google.android.play:asset-delivery-ktx:2.3.0`）的四個 `on-demand` 模組：`:pack_hongkong`、`:pack_kyushu`、`:pack_kansai`、`:pack_rovaniemi`（共佔 Play 100 包上限的 4/100）。每個模組在 Git 內只放極小的 `src/main/assets/<packName>_meta.json`，本機開發與 PR CI 不需預放大型 `.m3da`／`.pmtiles` 即可全綠建置；發版 `.aab` 前由 `tools/android-probe/stage-pad-packs.py`（已接入 `.github/workflows/android-release-aab.yml`）自動將該區 `scene3d/<regionKey>_pack.m3da`、`scene3d/<regionKey>_anchors.json` 與經 `sea_box.py` 處理的 `mappacks/<folder>/*.pmtiles` 填入對應模組打包進單一 `.aab`；執行期透過 `PlayAssetPackDeliverySource` 直接就地讀取 `AssetPackLocation.assetsPath()`，不額外複製檔案，離線或非 Play 安裝環境安全降級不閃退。
- 台灣 3D 地標包（決策 2287）：第五個模組 `:pack_taiwan_3d` 是 `install-time`，隨遊戲一起安裝，裝 `taipeiNorth` 與 `taiwanSouth` 兩份 `.m3da` 與 `_anchors.json`（底圖已在 APK 內）。這種包沒有自己的資料夾（`getPackLocation` 回傳 `null`），執行期由 `InstalledSceneAssets` 經 `AssetManager` 就地映射讀取，也永遠不會交給 `removePack`。本機 `installDebug` 不含這個包，畫面會退回內建的台北 14 座。
  - 等玩家決定與移除（決策 2250）：Play 停在 `WAITING_FOR_WIFI`／`REQUIRES_USER_CONFIRMATION` 時，儲存空間頁說明原因，玩家按下才用 `showConfirmationDialog` 開 Play 的對話框；拒絕就取消，可以再試。已下載的地圖在同一頁移除，只走 `removePack`，不自己刪檔。`tools/android-probe/check-aab-size.py` 另外擋下壓縮後接近 1.5 GB 的資產包。
- 海：`taiwan.pmtiles` 的海是「方框挖掉陸地」，方框切到每個圖磚時剛好和陸地的洞共用邊，MapLibre Android 13.8 會把整格塗成海（Vulkan 與 OpenGL ES 都一樣；iOS 的 7.0 沒事）。建置時用 `tools/basemap/sea_box.py`（只要 `python3`）把方框往外推，寫出 APK 用的那一份；iOS 的檔案不動。
- 內建示範局：`SaveFixtures/v107-terminal-platform-wait.json`（桃園機場捷運第一天 16:40），建置時複製成 `assets/saves/demo.json`。
- 存檔（決策 1419）：放在 App 的 `filesDir/saves/`。離開畫面（`onStop`）時，有變動就寫自動存檔 `autosave`，寫之前把原本那份移到 `autosave_prev`；關閉時（`onDestroy`）再補寫一次。每個存檔是三個檔一組（`.railway.json`、停駛路線的 `.suspended.json`、`.meta`），先全部寫成 `.tmp` 並刷進磁碟，再一起改名，`.meta` 最後：它記著另外兩個檔的長度與檢查碼，對不上的存檔不讀。冷啟動接續最後寫入、而且讀得回來的那一份（自動存檔或手動存檔），讀不到就退前一份，都讀不到才開內建示範局。
- 冷啟動的保護（決策 1421）：讀一份存檔之前，先在 `filesDir/saves/loading_slot.sentinel` 記下是哪一份；遊戲畫出第一個畫面再跑 5 秒、或玩家離開畫面時才拿掉。下次冷啟動看到還留著的記號，就知道上次開那一份時 App 沒活下來，這次跳過它，往下試（前一份自動存檔 → 手動存檔 → 內建示範局），並告訴玩家。被跳過的存檔不會刪，仍可從存檔清單手動載入。`--ez demo true` 不讀也不寫這個記號。
- 開新局或載入別的存檔前（決策 1421）：目前這局有沒存的進度就先問（儲存並繼續／不儲存直接切換／取消）；剛開、玩家沒動過的示範局或新局，以及剛讀進來還沒走時間的存檔不問。「儲存並繼續」寫成一份手動存檔。
- 3D 列車（決策 1421）：一個畫面最多畫 96 列車（原本 32），模型等有列車要用才做。軌道上超過 96 列時，被跟的那一列一定畫，其餘照離鏡頭看的地方由近到遠取。
- 列車的路線徽章（決策 1421）：跟車小卡、列車清單與站內到站看板都顯示列車真正的路線代號與顏色（向 GameCore 依車號問）；沒有路線或還沒問到的列車顯示車號（`T12`）。

## 建置

1. GameCore 與 Swift 執行環境（要 swift.org 的 Swift 6.4.4、同版 Android SDK、NDK r30，見 `tools/android-probe/README.md`）：

   ```sh
   SWIFT=~/Library/Developer/Toolchains/swift-6.4.4-RELEASE.xctoolchain/usr/bin/swift \
   ANDROID_NDK_HOME=~/Library/Android/sdk/ndk/30.0.16248370 \
   tools/android-probe/build-jnilibs.sh arm64-v8a        # 模擬器在 Apple 晶片的 Mac 上是 arm64
   ```

   產物在 `Android/app/src/main/jniLibs/<abi>/`（不進 git）。

2. APK（要 JDK 17 以上、`python3`，與 Android SDK 的 platform 37.1、build-tools 36）：

   ```sh
   export JAVA_HOME=/opt/homebrew/opt/openjdk@21/libexec/openjdk.jdk/Contents/Home   # Mac 上 Homebrew 的 JDK，不改系統預設
   cd Android && ./gradlew :app:assembleDebug
   adb install -r app/build/outputs/apk/debug/app-debug.apk
   ```

3. JVM 單元測試（不用裝置；沒先建 `jniLibs` 時加 `-x checkJniLibs`）：

   ```sh
   cd Android && ./gradlew :app:testDebugUnitTest -x checkJniLibs
   ```

CI（`.github/workflows/android-probe.yml`）的 `jnilibs` 與 `apk` 兩個 job 做前兩步，`unit-tests` job 做第三步（決策 1421；不等 Swift 的建置，並核對測試數與略過數）。APK 是那次執行的 artifact `railway-game-android-debug-apk`，可以直接下載來裝：

```sh
gh run download <run> -n railway-game-android-debug-apk -D /tmp/apk
adb uninstall io.github.a91453.railwaygame      # 每台 CI 機器的 debug 金鑰不同，換一版要先移除
adb install /tmp/apk/app-debug.apk
adb shell am start -n io.github.a91453.railwaygame/.MainActivity
```

artifact 裡另有 `app-debug-opengl.apk`（`-Pmaplibre.opengl`，MapLibre 的 OpenGL ES 版），畫面不對時拿來分辨是地圖的問題還是那台機器 Vulkan 的問題。

## 重編 3D 材質（決策 2369）

App 用的是 Filament **1.82.0**，只收材質版本 **82** 的包（`FilamentShaderContractTest` 鎖住）。改了 `Android/materials/*.mat`，就要用同一版的 `matc` 重編 `.filamat`，兩個一起提交；`.filamat` 不會在建置 APK 時產生。

不用在自己的電腦裝 `matc`：`.github/workflows/android-materials.yml` 只能手動啟動，在 GitHub 的 `macos-15` 上編好，放成 artifact。用 macOS 是因為官方 Linux 版 `matc` 要 glibc 2.43，`ubuntu-24.04` 只有 2.39，載入不了。

1. 把改好的 `.mat` 推到自己的分支（分支上要有這個 workflow 檔），啟動並等它跑完：

   ```sh
   gh workflow run android-materials.yml --ref <branch>
   gh run list --workflow android-materials.yml --branch <branch> --limit 1     # 看 run 的號碼
   gh run watch <run> --exit-status
   ```

2. 下載、放進 App，核對雜湊和那次執行的摘要相同：

   ```sh
   gh run download <run> -n android-materials-filamat -D /tmp/filamat
   cp /tmp/filamat/*.filamat Android/app/src/main/assets/materials/
   shasum -a 256 Android/app/src/main/assets/materials/*.filamat
   ```

3. 跑 `FilamentShaderContractTest`，再把 `.mat` 和 `.filamat` 放進同一個 commit：

   ```sh
   cd Android && ./gradlew :app:testDebugUnitTest -x checkJniLibs --tests '*FilamentShaderContractTest*'
   ```

- **閘門**：先用下載的 `matc` 重編 `main` 的 `map3d_vertex.mat`，要和 `main` 的 `.filamat` 逐位元組相同才往下編。紅了代表 `matc` 或參數不同，或有人改了 `main` 的 `.mat` 卻沒有一起提交包。後一種情形要修 `main` 時，才用 `-f verify_main_gate=false` 略過，摘要會寫明沒有跑。
- **參數的順序也算**：`matc` 把收到的選項（`-o` 除外）原樣寫進包裡，換個順序或寫法，位元組就不同。
- 產物是 `map3d_vertex.filamat` 與 `map3d_cutaway.filamat`；`map3d_vertex.mat` 裡有 `MAP3D_OWN_AIR` 時，多一個不含 Filament 霧的 `map3d_vertex_air.filamat`。
- 升級 Filament 時，workflow 裡的版本、兩個 SHA-256 與材質版本要一起換。那一次 `main` 的包還是舊版編的，閘門一定不同，要略過。

## 不重建就試樣式

debug 版會先找 App 外部檔案夾裡的 `style-override.json`，有就用它當樣式（可以指到同一個資料夾裡的 `pmtiles://file://…`）：

```sh
adb push my-style.json /sdcard/Android/data/io.github.a91453.railwaygame/files/style-override.json
adb shell am force-stop io.github.a91453.railwaygame && adb shell am start -n io.github.a91453.railwaygame/.MainActivity
```

## 版本

| 項目 | 版本 | 為什麼 |
| --- | --- | --- |
| Gradle | 9.9.4（wrapper，校驗碼寫在 `gradle-wrapper.properties`） | 決策 1875；Kotlin 2.5.0 文件只列到 9.8.1，建置出現說不通的錯誤時先懷疑這裡 |
| Android Gradle Plugin | 9.5.3 | 同上（Kotlin 2.5.0 文件只列到 9.4.1） |
| Kotlin（AGP 內建）＋Compose 編譯器外掛 | 2.5.0 | 最新穩定版 |
| Compose BOM | 2026.12.00 | 最新穩定版；要 compileSdk 37.1 |
| MapLibre Android | 13.8.0（`org.maplibre.gl:android-sdk`，Vulkan） | 13.7.1 起才能從 APK 的 assets 讀 PMTiles |
| Google Filament | 1.82.0（`com.google.android.filament:filament-android`，Apache-2.0） | 單一 API 支援 Vulkan 與 GLES 3.0，原生 16 KB 分頁對齊 |
| minSdk／targetSdk／compileSdk | 33／37／37.1 | 決策 1103 |

套件名暫用 `io.github.a91453.railwaygame`（iOS 的 bundle ID 小寫）；正式的 applicationId 可在打包時由品牌檔的選填欄位 `androidApplicationId` 換上（決策 2551，`tools/brand/README.md`），不提交進這裡。

## 發版的 AAB（決策 2551）

帶正式名稱或已簽章的 AAB 只在作者的 Mac 上做，不上傳到這個公開庫。

1. 手動執行 `android-release-aab.yml`，打開 `parts_only`：只做中性的原生函式庫與 3D 包（函式庫保留 3 天）。
2. 在同一個 commit 的乾淨工作目錄執行（金鑰放在 repo 以外，密碼會另外詢問）：

   ```sh
   tools/release/android-aab-local.sh --run-id <run 編號> \
     --version-name 0.9.0 --version-code 190 --keystore <upload.jks>
   ```

`app-release.aab` 與 `native-debug-symbols-unstripped.zip` 輸出到 `$HOME/RailwayAndroidRelease/<versionCode>/`。其他參數寫在腳本開頭。

上傳 Play Console 前，先在本機模擬器實跑約一分鐘（決策 2563；要 `arm64-v8a` 的 AVD 與 `brew install bundletool`）：
`tools/release/verify-android-aab-emulator.sh --aab <app-release.aab>` 會冷啟動 3D、2D、設定頁各一次，跑完自動關掉模擬器。
印出 `PASS` 後看過三張截圖才上傳；印出 `FAIL` 就不要上傳，原因在它列出的 log。
