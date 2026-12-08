# CAMERA-PRECISION-1233：3D 鏡頭安全衛兵與渲染精度

派工單「決策 1233：3D 鏡頭安全衛兵與 Metal 渲染精度升級」（#2878 登記），雲端工作串 Claude Ultra，
分支 `claude/3d-camera-precision-1233`，決策 1233（`docs/decisions/1233.md`）。
存檔版本（128）、golden schema（77）、GameCore 都不動；沒有新增 Xcode 檔案。
這串壓縮兩次後照規則停手：四項都寫完、Linux 能跑的都跑過、PR 已開，下面「還留下什麼」交給看 CI 的人。

## 做了什麼

- **隧道衛兵**（`Map3DFollow` 的 `guardsTunnels`、`enclosure`、`corridorPoint`、`guarded`；`Map3DMetalView.moveCamera` 接上）：
  跟車（後方、後上、側面，與車站外觀）時，列車車頭接近洞口，鏡頭的眼睛平滑地拉進洞體中線、車頂上方的走廊，
  出洞後平滑放回。駕駛室、車窗、俯瞰（眼高 160–240 m 以上）不動。畫面留著「洞外的鏡頭」當下一幀的起點，
  所以放回時不會從車頂的位置重新追。
- **近鏡樹冠讓開**（`Map3DCamera.nearTreeClearance` 6–10 m、`nearTreeRow`、`nearTreeShare`；著色器 `map3dInstancedVertex`）：
  眼睛離樹幹 10 m 內，樹在頂點階段往樹腳收，6 m 內收成一點。片段階段沒有新增 `discard`。
  每個 draw 只重綁頂點階段的 uniform，不動 instance 格式、函式常數、管線數量。
- **從眼睛算起**（`Map3DCamera.Relative`、`relative(depthScale:)`；著色器 `map3dClip`、`map3dWrapped`、`cameraOrigin`、`patternOrigin`）：
  矩陣用 `Double` 以眼睛為原點算好，11 個場景頂點函式先減 `cameraOrigin` 再乘矩陣。
  地面的重複花樣（路燈光斑、水面漣漪、地面細紋、玻璃裡的街燈倒影）改用每 7,488 m 繞回的 `wrapped` 座標。
  光照、霧、日照陰影、透視、夜窗仍用場景座標，意義不變。
- **兩段式飛鏡**（`Map3DFlight.turnShare = 0.4`、`stagedDip`、`staged`、`stages`）：長距離的飛鏡先在前 40 % 的時間轉向、
  後 60 % 才俯仰；短距離（`dip` 不到 1 個倍距）和以前完全一樣，中間平滑過渡。
- **`tools/` 的兩處（派工單檔案清單之外，PR 第一次 CI 紅了才知道要動）**：
  - `tools/native-glass/build-inputs.sh` 與它的自測：玻璃探針（`native-glass-metal.yml` 的 `metal`，改到著色器或 `Map3DMetalView.swift` 的 PR 才跑）
    自決策 1220 把 `Map3DMeshData` 拆成獨立模組之後就編不過（`missing required module 'Map3DMeshData'`），這個 PR 是拆分後第一個觸發它的。
    找模組與目的檔的清單補上 `Map3DMeshData`。這不是 1233 造成的，但不修這個檢查永遠是紅的。
  - `tools/native-glass/verify-metal.swift.txt` 與 `tools/wulai-cabin-studies/verify-metal.swift.txt`：兩支探針自己填 148 個浮點數的 uniform，
    1233 把結構加到 160 個，不跟著改就會讀到緩衝區外面。改成 160、最後三列留 0（畫面與改前相同）。這是 1233 造成的。
  - `tools/map3d-preview/` 的 WebGL 預覽用自己的著色器與絕對矩陣，不受影響，沒有動。

## 已驗證（Linux，Swift 6.4.3）

- `swift build --build-tests -Xswiftc -warnings-as-errors`：通過。
- `Map3DCameraGuardTests` 18、`Map3DCameraRelativeShaderTests` 7、`Map3DFollowTests` 12、`Map3DCameraFeelTests` 8、
  `Map3DOpaqueFarShaderTests` 7、`WhatsNewTests` 8、`ReviewL19FixTests` 13：0 失敗。
- 讀著色器或 `Map3DMetalView.swift` 原始碼的既有測試類別 21 個，加上派工單列的
  `Map3DPropBatchTests`、`Map3DPaletteGuardTests`、`Map3DQualityTests`、`Map3DSceneBudgetTests`、`Map3DTrackClearanceTests`：
  200 個測試，0 失敗（那一輪唯一的紅是我把管線快取檔名的 `-p32-` 改成 `-p33-`，已改回：檔名本來就帶建置號，既有契約不動）。
- `bash tools/native-glass/test-build-inputs.sh`：通過。`bash tools/native-glass/check-cabins.sh <報告檔>`（和探針共用同一段找模組的程式）：
  改前 `missing required module 'Map3DMeshData'`，改後編譯、連結、執行都過（「VERIFIED 8 real near/LOD cabin models」）。
- 著色器本身：PR 第一次 CI 的 `metal` 工作在失敗之前已經用 `xcrun metal` 與 `metallib` 把 `Map3DShaders.metal` 編過（macOS，頭 `a931533`）。
- `python3 -I tools/golden-checks/doc_numbers.py --check`：差異 0 項。
- `python3 -I tools/translations/extract.py --coverage ja`：4669 句都有日文，0 句退回英文。

## 還留下什麼

1. **著色器與 App 只有 macOS 能編**（UNVERIFIED LOCALLY）：`Map3DShaders.metal` 與 `Map3DMetalView.swift` 在 Linux 上只做了文字契約與人工逐行檢查。
   PR 的 `ios-build.yml` 第一次跑就是第一次真的編譯。紅的話先看這幾處：
   - 著色器：`map3dClip`／`map3dWrapped`／`map3dWrappedCell` 三個 helper（檔案前段、`map3dIsTransparentGlass` 之前）；
     `map3dRipple` 裡的 `rippleStep`（刻意寫成區域變數，沒有放在檔案層級的 `constant`）；`map3dInstancedVertex` 的近樹區塊。
   - 畫面：`moveCamera` 尾段的 `followOpen`／`followEnclosure`；`draw` 裡的 `camera.relative(depthScale:)`；
     道具迴圈的巢狀函式 `bindVertexUniforms`；`uniformValues(_:seconds:sun:)` 末三列與 `nearTreeUniforms`。
   - `Map3DUniforms` 結尾多三列（`cameraOrigin`、`patternOrigin`、`nearTree`，共 160 個浮點數），Swift 那邊的順序要一樣；
     `Map3DCameraRelativeShaderTests` 釘住兩邊的順序。
2. **實機觀感沒有人看過**：隧道內的車頂視角、出入洞的過渡、樹收起來的樣子、離原點很遠時的畫面、60 fps。發版後由作者看。
   要調手感只需動 `Map3DFollow` 的常數（`corridor…`、`enclosure…`）與 `Map3DCamera.nearTreeClearance`，測試跟著常數走。
3. **已知限制**（決策 1233 §3，不是這次的範圍）：
   - 鏡頭的 `target` 與場景頂點仍是 32 位元：300 公里外頂點在 3 公分的格子上（靜態），跟車鏡頭以 3 公分為一步。
   - 衛兵只知道列車所在處的地面、是否在隧道裡、洞口位置；離軌道遠的山壁與橋梁沒有資料，照舊。
   - 真實班表列車的隧道沒有畫洞體，不拉進去。
   - 被收起來的樹，影子還在（日照深度那一趟沒有動）。
4. 合併交給遊戲規劃等 CI 全綠（派工單）。這串不再接新工作。
