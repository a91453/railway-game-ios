# 景賢里與聖馬利亞堂：待接回遊戲

## 進度

- 做到哪：兩座模型都過審，在私有素材庫，也試轉過檔。**還沒有**登錄進遊戲（決策 2528 只接了同一批的魯班先師廟）。
- 已驗證：轉檔 0 掉面，近遠面數與交件相同；方格面數用 `Map3DLandmarkRegistryTests` 的算法算過。
- 下一步：等總控決定香港 4.096 km 方格的上限。核准之前不要接，也不要減面。

## 為什麼還沒接

兩座不在中環，但方格是 4.096 km 見方，往西蓋得到中環。灣仔、銅鑼灣的地標和中環、尖沙咀的算在同一格，這一格現在是 108,584 面，上限 110,000 面，只剩 1,416 面。

| 接進來的 | 4.096 km 最滿 | 超過 |
| --- | ---: | ---: |
| 景賢里（近 5,998 面） | 111,520 | 1,520 |
| 聖馬利亞堂（近 5,480 面） | 111,444 | 1,444 |
| 兩座都接 | 114,490 | 4,490 |
| 前法國外方傳道會大樓（決策 2519 留下的） | 114,084 | 4,084 |
| 三座都接 | 119,990 | 9,990 |

前三列是 `Map3DLandmarkRegistryTests` 的函式算的，後兩列是同一個算法的離線重算（前三列與決策 2519 的 114,084 都對得上）。8.192 km 方格沒有問題：兩座都接是 178,760 面，上限 300,000 面。

## 怎麼接

轉檔（模型在私有素材庫的 `hk-landmark-king-yin-lei-2026-12` 與 `hk-landmark-st-marys-church-2026-12`）：

```sh
python3 -I tools/landmarks/glb_to_swift.py --enum Map3DHKKingYinLei \
  --materials arcade,concrete,limestoneWarm,patinaGreen,portal,rail,redBrick,slateRoofTile,terracottaTile,terrazzo,timber \
  --source "hk-landmark-king-yin-lei-2026-12 (decision <N>)" --turn 0 --raise 0 --centre --pack \
  --out Sources/Map3DMeshData/Map3DHKKingYinLeiMesh.swift <近景.glb> <遠景.glb>

# 聖馬利亞堂的兩支檔先改名成 hk-landmark-st-marys-church.glb 與 hk-landmark-st-marys-church-far.glb：資源包用檔名當登錄鍵
python3 -I tools/landmarks/glb_to_swift.py --enum Map3DHKStMarysChurch \
  --materials concrete,heritageBrick,limestoneWarm,patinaGreen,slateRoofTile,paneSky,timber,trainRed,arcade \
  --source "hk-landmark-st-marys-church-2026-12 (decision <N>)" --turn 0 --raise 0.65 --pack \
  --out Sources/Map3DMeshData/Map3DHKStMarysChurchMesh.swift <近景.glb> <遠景.glb>
```

- **景賢里一定要 `--centre`**：外框正中在交件原點西 1.57 m、北 4.235 m，登錄測試只容許 0.5 m。登記點跟著移到約 `22.2667500, 114.1807752`，交件的 `body` 與 `outline` 每一點都加（東 +1.57、北 −4.235）。交件 README 寫「禁止再次置中」，指的是不可以只移模型；模型和登記點一起移，真實位置不變。
- 聖馬利亞堂的外框正中離原點 0.09 m，不用 `--centre`。`replaces: [(10.08, -2.49)]`、`sink: 0.65`、`level` 12 m 照交件。

## 還留下什麼

下面都還沒有在遊戲場景裡量過：

- **景賢里的地面**：交件重播 `level` 147.26 m，角點最多升 41.26 m、降 24.74 m，會把鄰棟 Alpex I（最多 +37.5 m）、Altus Link House 1（+28.9 m）與 Bowen Verde（+25.8 m）一起抬高，司徒拔道 −14.1 到 +4.3 m。接的時候先比較逐點 `corners` 的緩坡。
- **聖馬利亞堂的地面**：嘉寧徑 −5.91 到 +1.44 m，只隔 12 m 的鄰棟 `way/779596321` 最多降 9.96 m。
- 鄰房的 `keeps`、天橋、買下真實路線之後、日夜預覽圖、三語名稱、更新小卡，以及 iOS 與 Android 的致謝。
