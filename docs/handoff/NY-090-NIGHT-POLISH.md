# NY-090-NIGHT-POLISH：0.9.0 跨年版 3D 夜間精修五項（派工簡報 #382，決策 2419）

## 進度

- 做到哪：五項的程式都有草稿；測試、三語小卡、決策檔、對比圖都還沒做。第一條工作串壓縮滿 2 次，照規定停手交接。
- 已驗證：`swift build --target GamePresentation -Xswiftc -warnings-as-errors` 通過（Swift 6.4.4，2026-12-29）。**其他一律沒跑**：測試目標沒編譯、Swift 與 Kotlin 測試沒跑、Kotlin 沒編譯、Metal 與 App 沒編譯、沒有「改後」的圖。
- 下一步的第一個指令：`swift build --build-tests -Xswiftc -warnings-as-errors -j 3`，再跑下面列的測試類別（有幾個已知會紅）。

分支 `claude/project-thread-f1mhix`，從 main `cfb4ee1a` 開。存檔版本 131、golden 79、GameCore、三個 fixture 目錄都不動。工作登記 #3733 已認領決策 2419。

## 五項各做到哪

1. **月台燈照在月台面上**：`Map3DMesh.addLightBand`；`Map3DScenePlatforms.swift` 的 `addPlatformLight(_:shifts:halves:lift:)`，燈帶在月台面上 0.03 m（`platformLightLift`），寬度收在月台內；四線高架與輕軌的呼叫端同改；`Map3DNight.platformPool` 強度 0.6 改 0.3。`Map3DNightTunnelFacadeSpec` 的 600 permille 是沒接畫面的規格，沒動。
2. **跨年零點煙火**：`Map3DNewYearFireworks.swift` 與 Kotlin `Map3DNewYearFireworks.kt`、`NewYearFireworkScene3DBatch.kt`。時刻看**裝置時鐘**：23:59:50 起靜場 10 秒，零點起壓軸 60 秒，之後回平常。視距 12 km；6 km 外或不是最近的那組星數減半。Android 的聲音仍是 6 km（`HEARD_METRES`）。粒子上限只靠分配比例推算，還沒量。
3. **透視時店面跟著透明**：`Map3DMetalView.swift` 把畫 facade 的那段搬成 `drawFacade`，透視的區塊改在 `seeThroughPipeline` 那一輪畫；`close` 沒動。Android 沒有這段邏輯，決策檔要寫明。
4. **羅瓦涅米雪夜**：`Map3DNight.snowDim` 0.52，只給朝上的面（shader `nightDimSnow`，由 `surface.w` 開關；`Map3DSurfaceWeather.liesUnderSnow` 在芬蘭地圖設為真；預覽頁 `NIGHT_DIM_SNOW` 與 `snowGround`）。積雪路面的燈光改照在積雪後的路色上（`map3dRoadSnow`），`Map3DStreetLight.row` 除以 `snowBrightens`，避免雪的亮度算兩次；`onRoads` 沒動，Kotlin 對拍預期不變。**L\* 18–20 的目標還沒量**。Android 的雪夜沒改。
5. **耶誕大樹**：`Map3DWinterLights.swift` 加三處，座標是查過的定點，不讓程式另外找位置：

| 地點 | 座標 | 高 | 來源 |
| --- | --- | --- | --- |
| 梅田藍天大廈 Wonder Square | 34.70530, 135.49010 | 25 m | <https://www.skybldg.co.jp/event/xmas/>、<https://sp.jorudan.co.jp/illumi/news/jrd_260925_4.html>；OSM way 1315222373 |
| 京都車站前廣場（巴士售票處前） | 34.986422, 135.759200 | 7 m | <https://ja.kyoto.travel/event/single.php?event_id=16058>、<https://prtimes.jp/main/html/rd/p/000002539.000095753.html> |
| 天神中央公園 | 33.59068, 130.40268 | 12 m | <https://www.nishitetsu.jp/nishitetsu_news/entry_type/post-8552/>、<https://fukuokachuo.goguynet.jp/2026/11/17/hikarinoforest-2/>（樹在會場入口；園內確切的點是推估，UNVERIFIED） |

   博多站前不放：2022–2025 年有樹，2026 年主角改成光雕（<https://www.jrhakatacity.com/contents/2026illumination/>）。
   用 OSM 查過地面淨空：梅田定點東西 −18～34 m、南北 −14～20 m 沒有東西；京都離售票所約 5.8 m；天神淨空。程式裡還沒有測試守著。

## 還留下什麼

- **SHA 鎖**：`Android/app/src/test/kotlin/io/github/a91453/railwaygame/QuadTrackRenderAndOverheadEnginesTest.kt` 第 43 行鎖 `Map3DQuadTrackPlatformsOverhead.swift` 的 SHA-256，要改成 `5d8ad7aafd30ec0337d3fd70003dcb43c5de31ec12cc5487f36fd201792a00a9`（舊值 `528dcc5b…`），現在會紅。
- **Swift 測試**
  - `Map3DNewYearFireworksTests`：`testNoneBeyondTheReach` 的 6 km 改 12 km。新增 23:59:45 平常、23:59:55 靜場、00:00:15 壓軸、00:01:30 平常、12 km 視距；整 60 秒的星數上限（768，省電 384）要用真實的相鄰組合量：維港兩艘、天保山＋櫻島、101＋大稻埕、高雄港＋夢時代。
  - `Map3DNightTests`：高架月台燈＝月台面＋0.03、不在橋下、寬度在月台內；shader 與預覽頁多比 `nightDimSnow`；雪夜軌道仍比地面亮 1.8 倍以上。
  - `Map3DWinterLightsTests`：三棵樹有放，不碰軌道、道路、真實建物輪廓。
  - `Map3DStreetLightTests`、`Map3DCameraRelativeShaderTests`（約 L182，鎖住 `map3dRoadLight(` 呼叫的文字）、`Map3DSurfaceWeatherTests`（L530 起鎖 `rows` 的文字）：第 4 項可能碰到，先跑再看。
- **Kotlin 測試**：`Map3DNewYearFireworksTest`、`NewYearFireworkScene3DBatchTest`、`NewYearFireworkWiringTest`、`OpeningFireworksTest` 裡的 6 km 與以零點起算的斷言要改；加靜場、壓軸、上限。固定摘要的測試不傳 `newYear`，預期不變，沒驗證。
- 第 3 項可加一個讀原始碼文字的接線測試。
- `WhatsNewNext` 三語小卡（中文 60 字內）、`docs/decisions/2419.md`（五個角度的理由、參考查找結果、VERIFIED／UNVERIFIED）。
- `docs/art/ny-090-night-polish-2026-12-29/overview.jpg`（2 MB 內，標明非實機畫面）。「改前」的圖、產圖小程式 NightProbe 與查淨空的腳本在專案共用資料夾 `handoff-2419/`；NightProbe 是暫時的，不進版本庫。「改後」要用同樣的鏡頭重拍。
- `doc_numbers.py --check`、`check_terms.py --check`、CI 全綠後回報總控。

## UNVERIFIED

- 所有畫面效果；Metal 只有 macOS CI 能編，實機要看內部 TestFlight。
- 12 km 視距與壓軸在手機上的效能與粒子上限。
- 天神中央公園那棵樹的確切位置。
