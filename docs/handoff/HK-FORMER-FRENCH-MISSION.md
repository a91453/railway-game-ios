# 前法國外方傳道會大樓：待接回遊戲

## 進度

- 做到哪：模型在私有素材庫，登錄數值已量好（決策 2519），**還沒有**登錄進遊戲。總控裁決先接同一批的其他四座。
- 已驗證：轉檔 0 掉面（近 5,500／遠 2,400 面，資源包 81,640 B）。剛開局的地面不蓋住任何地坪，牆腳最淺埋深 2.99 m，兩棟鄰房用 `keeps` 留住。
- 下一步：作者核准放寬 4.096 km 方格的上限之後，先照下面的指令轉檔。核准之前不要接。

## 為什麼還沒接

香港中環的 4.096 km 方格上限是 110,000 面。決策 2519 接進香港醫學博物館後是 108,584 面，再加這一座的 5,500 面會到 114,084 面。上限要由作者決定，模型不減面。

## 怎麼接

轉檔（兩支模型在私有素材庫的 `hk-landmark-former-french-mission-2026-12`）：

```sh
python3 -I tools/landmarks/glb_to_swift.py --enum Map3DHKFormerFrenchMissionMesh \
  --materials arcade,ballast,cityRoof,concrete,ground,paneSky,patinaGreen,paved,platform,redBrick,slateRoofTile,tankSteel,tunnelLining \
  --source "hk-landmark-former-french-mission-2026-12 (decision <N>)" --pack --turn 0 --raise 1.2 --allow-ground-plate \
  --out Sources/Map3DMeshData/Map3DHKFormerFrenchMissionMesh.swift <近景.glb> <遠景.glb>
```

登錄：

```swift
static let latitude = 22.279442112910903, longitude = 114.15967358048097

static let registration = Map3DLandmarkRegistration(
    id: "hk-landmark-former-french-mission", map: "hongkong", latitude: latitude, longitude: longitude,
    sink: 5.2,
    palette: [
        Map3DPalette.arcade, Map3DPalette.ballast, Map3DPalette.cityRoof, Map3DPalette.concrete, Map3DPalette.ground,
        Map3DPalette.paneSky, Map3DPalette.patinaGreen, Map3DPalette.paved, Map3DPalette.platform, Map3DPalette.redBrick,
        Map3DPalette.slateRoofTile, Map3DPalette.tankSteel, Map3DPalette.tunnelLining,
    ],
    glass: [5],
    source: .packed(Map3DHKFormerFrenchMissionMesh.self),
    keeps: [(16.7, 18.81), (39.29, -23.54)],
    size: (41.19, 47.67, 31.76),
    clearsProps: true)
```

## 還留下什麼

- **炮台里**（`way/295407284`）：地圖的這條服務道直接畫過大樓自己的外框，是地圖資料本來的矛盾。大樓不要搬也不要改形，用 `Map3DSurveyedGround` 的 `paths` 把它在大樓範圍內的那一段切掉，外面的照畫。
- 買下港島線與荃灣線之後再量一次（剛開局量到離港島線 123 m、荃灣線 216 m）。
- 白天與夜裡的預覽圖、`floodlit` 選哪個色槽、名稱三語與更新小卡、iOS 與 Android 的出處加上這一座。
- `Map3DHongKongLandmarksTests/testOnHongKongsMap` 的名單要加它。
