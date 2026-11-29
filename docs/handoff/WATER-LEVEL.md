# WATER-LEVEL（單 H：海、湖、河的水面高度）

規劃4 工作串「讓海湖河水面高度一致」，分支 `claude/project-thread-8g8jdf`，決策 1057。存檔版本、golden schema、GameCore、fixture 都不動。派工單：`a91453/railway-assets-private-2` `docs/audits/all-objects-height-placement-2026-11-29/PLAN.md` 單 H（O9a、O9b、O9c）。

## 做了什麼

- 新檔 `Sources/GamePresentation/Map3DSurfacesWater.swift`：`Map3DWaterLevels`。封閉的水一個高度（岸上最低）、開放的水取沿水 6 格內最低且不超過 1 m 就是 0 m；碰到水格的角取最低的水位。規則與數字在決策 1057。
- 場景內（`Map3DLevelledGround.corner`）與場景外（`Map3DGroundGrid.settled`）都先問水；場景範圍的水格另外登記成定高區（`Builder.fixWater()`）。
- 整張地圖的水（`WaterGrid`）傳進場景：`Map3DScene` 三個入口的 `water:`，App 傳 `session.water`。**世界的水格只存在於已讀進來的地塊，剛開局是 0 格，所以沒傳 `water:` 的場景沒有水位。** 自己建 `Builder` 的測試要在 `levelGround` 前設 `builder.state.water.grid`。
- 地面上的路在水邊鋪在岸的高度（`Builder.bankGround`，`bedLevel` 讀它），路和改前一樣高；橋的路基照舊。小樣本基準改了 D10（香港 49→54、日本 0→2、芬蘭 0→10）、D11（芬蘭 44→45），理由在基準檔頭與決策 1057。
- 驗收測試 `Map3DPlacementAuditWaterTests`；放置偏差稽核（`Map3DPlacementAuditTests`）的兩個 `Builder` 也傳了水。

## 給後面的單

- 單 I（渡輪、碼頭）：執行期問 `scene.drawnGround.waterLevel(x:z:world:)`（陸地回 `nil`，場景外也答）；建場景時問 `builder.fixedLevel(at:)`，`kind == .water` 就是水位。不要再讀地面當水位：岸邊那一格的地面是斜的。
- 單 J（跨水橋）：水面變了（多半變低），橋墩腳與橋下淨空重量一次。`TrackRise.waterClearance` 沒動。
- 單 G（機場，已合）：這張併 main 時接上了。`builder.keepRunwaysDry(fields, frame:, under:)` 在 `levelGround` 之前（`Map3DSceneAssembly`、`Map3DSceneRebuild`），跑道格不當水、角照跑道平面。`Map3DPlacementAuditAirfieldTests` 改成帶水量。

## 還留下什麼

- 底圖的水面多邊形畫到「水格旁邊的陸格」上的部分，仍順著岸坡上去（那一格的地面從水位升到岸的高程）。沒有把岸格拉平，理由在決策 1057「沒選的做法」。要處理的話，方向是把水面多邊形裁在水格內，或鋪面時讀 `fixedLevel`。
- 岸邊路基高出岸坡超過 3 m 的 17 段（小樣本 D10；全量多 32 段）：那一格的地面在 64 m 內從岸降到水，路留在岸上。要再降這個數字，得讓地面在水邊有比 64 m 細的網格，或給這幾格畫專用的岸壁；是道路高度計畫的事，不在這張單。
- 軌道貼著水的地方（軌道經過的陸格），水格在共用的角仍往岸上斜：那些角維持世界的高程，月台才不會浮空（`trackHolds`）。沿海線旁的海面要全平，得先讓月台與路堤自己接到降下去的地面。
- 全量稽核 `whole` 的日本三格沒有重量：併了 #2896（`main` `8d876f0`）之後，小樣本與 `whole` 的香港、芬蘭都重量過、和基準相同；日本的 D4 11、D10 9、D11 214 是 #2896 的數字加上這張單先前量到的差（+1、+7、−5），台灣沿用 `main`（水沒有動到台灣的任何一格）。夜間全量若紅，照它印出的數字改 `Map3DPlacementAuditBaseline.whole` 的日本那一欄即可（`PLACEMENT_AUDIT=1 PLACEMENT_AUDIT_ONLY=japan`）。R1 日本 16 在沒有水的 `main` 也是 16，不是水造成的。
- 全量稽核 D4 多 2 處（香港、日本各 1）：橋下的路在水邊，地面降了、橋的路基跟著低。單 J 重量跨水橋時一起看。
- 開放的水庫（超過 4,096 格或連到河的）若湖內高程有破洞，會讀到破洞的低值；目前量過的點沒有遇到。
- 河面沿河道不是嚴格單調下降（每格取 6 格內最低），相鄰格最多差 1～2 m；感潮段歸 0 與上游河面交界處有一階，最多約 2 m。
- 沒有 `WaterGrid` 的地圖（非實景）不受影響，也沒有水位。

## UNVERIFIED

- iPhone 上的畫面：海岸、日月潭、河岸實際看起來如何，這裡只有 Linux 的數字。
- `RailwayGameApp/Views/Map3D/Map3DPreviewScreen.swift` 的改動本機編不到，由 CI 的 Xcode 建置驗。
