# 給炭台（決策 767、決策 1018 續 7）

3D 地圖老磚廠空地上的高架給炭台：6 孔穿透紅磚結構拱廊、1:8 緩斜坡與連續木棧道、台座上 3 座鋼漏斗與煤堆、軌道面（`+X`）3 座卸煤斜溜槽。模型由本地工作室從頭建立（`railway-assets-private-2` `game-art-previews/docs/art/old-port-coal-bunker-2026-11/revision-2`）。

```sh
# 從 repo 根目錄；Node 22；先在 tools/glb-to-m3dmodel 跑過 npm ci --ignore-scripts
node tools/coal-bunker/build.mjs [--output RailwayGameApp/Resources/Models/coal-bunker.m3dmodel]
```

`source/old-port-coal-bunker.glb` 材質名稱即為 `Map3DPalette` 格位名，`build.mjs` 依格位名寫入對應 sRGB 色碼：

| 材質 | 部位 | 遊戲的顏色 |
|---|---|---|
| `brick` | 6 孔穿透結構紅磚拱廊 | `Map3DPalette.brick` `#B8735A` |
| `stone` | 底部石材基座 | `Map3DPalette.stone` `#BFBBB2` |
| `concrete` | 台座壓頂與 1:8 緩斜坡板 | `Map3DPalette.concrete` `#CFCBC2` |
| `dark` | 煤堆、溜槽內底煤面 | `Map3DPalette.dark` `#2B2F36` |
| `steel` | 漏斗、卸煤溜槽、斜撐、門形架與吊運樑 | `Map3DPalette.steel` `#8A9099` |
| `timber` | 連續運煤木棧道地板 | `Map3DPalette.timber` `#9A7657` |
| `timberSiding` | 連續運煤木棧道側板 | `Map3DPalette.timberSiding` `#4E392F` |

換好色以後，交給 `tools/glb-to-m3dmodel/bridge.mjs` 轉檔（`manifest.json`）。設定是 `front: "+z"`，所以長邊在模型的 +x。產出 600 個三角形、7 色，大小 31.50 × 10.80 × 8.50 m。重跑會逐位元相同。

檔案讀不到時，改畫 `Map3DModelPack.standard` 裡同尺寸的程式替身（`Map3DSceneryProp.coalBunker`）。
