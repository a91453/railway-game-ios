# TAICHUNG-STATIONS-2395：中捷文心中清、豐樂公園兩站與四座古蹟園區（決策 2395）

## 進度

- 做完：六座專屬模型接進 3D 地圖、從一棟鄰房切掉一塊的功能、鎖檔、更新小卡三語、決策檔、總覽圖。
- 驗證：數字與沒跑的項目在決策 2395 第 11 節與 PR 內文。
- 下一步：等總控審合；CI 紅了先看是哪個分片，只重跑那一類：`swift test --skip-build --filter <類別>`。

## 工單

- 派工簡報 #364，2026-12-29。分支 `claude/project-thread-cqt8ga`。
- 存檔版本（131）、golden schema（79）、`GameCore`、`Android/` 都不動。
- 總控裁決兩件：長棟只切掉入口塔、階梯前留 12 m；兩站照真實位置不動，買線後由列車淨空裁切。
- 對話壓縮 2 次，照規定停手交接，不再加新東西。

## 從哪裡看起

- 車站：`Map3DWenxinZhongqingStation.swift`、`Map3DFengleParkStation.swift`；古蹟：`Map3DLinFamilyGarden.swift`、`Map3DAnpingTreeHouse.swift`、`Map3DPingtungAcademy.swift`、`Map3DTaoyuanMartyrsShrine.swift`。
- 切鄰房：`Map3DNeighbourCuts.swift`，在 `Map3DFootprints.init(tiles:)` 最後呼叫一次。要再切另一棟，在那座地標的檔案寫 `static let cut`，加進 `Map3DNeighbourCuts` 的清單；留下的每一段都要在 `keeps` 有一點，不然貼著地標的那段會被讓開。
- 測試：`Map3DDecision2395LandmarksTests`；兩站股道間距的例外寫在 `Map3DStationLandmarksTests`。

## 還留下什麼

1. **買線後月台對不齊**：遊戲把兩股道固定鋪成相距 5.0 m。文心中清南月台緣會被切掉約 1.3–1.7 m，豐樂公園東月台離列車約 5 m。要真的對齊得讓收購的線照真實股道間距鋪，會動 `GameCore`，不在這張單裡。
2. **兩站軌面**比模型低 3–7 m，站體中段壓低。軌面高度是從照片推定的，有實測資料再改 `railHeight`。
3. **文心中清長棟**留下的兩段是地圖的通用建物。
4. **安平樹屋**跨過巷道的天橋沒有做。
5. 真機外觀要等下一次內部測試版看。
