# LANDMARK-PLINTH-DEFAULT（其他 10 類物件高度計畫的單 B）

- 派工單：assets-2 `docs/audits/all-objects-height-placement-2026-11-29/PLAN.md` §4 B
- session：規劃4 工作串「給地標與廟宇加預設基座」，分支 `claude/project-thread-rkenck`
- 決策：1053（`docs/decisions/1053.md`）。存檔版本、golden schema、GameCore、fixture 不動。

## 做了什麼

- 沒寫 `plinth:` 的註冊地標、`RealTemples` 的廟、台北十座宗教建築模型：上坡側會埋 0.5 m 以上時，站到腳下最高的地面（不高於最低地面 + 6 m），腳下補石色基座到最低地面下 0.3 m。
- 規則在 `LandmarkMesh.defaultFooting`（`Map3DLandmarkPlinth.swift`）；三個放置處各有一個只算不畫的函式，測試直接問它：`landmarkFooting`（`Map3DHongKongLandmarks.swift`）、`templeFooting`（`Map3DLandmarks.swift`）、`taipeiTempleFooting`（`Map3DTaipeiTemples.swift`）。
- 門檻：`Tests/GamePresentationTests/PlacementAudit/Map3DPlacementAuditLandmarksTests.swift`。`PLACEMENT_REPORT=1 swift test --skip-build --filter Map3DPlacementAuditLandmarksTests/testReport` 印每座地標改前、改後埋多深、基座露多高。
- 量到（`origin/main` 157228e 的地面）：規則管得到的 60 座地標埋地 ≥ 0.5 m 從 41 降到 8；廟 19,201 座從 8,284 降到 0（850 座畫小一號、240 座不畫）；台北十座從 2 降到 1。

## 還留下什麼（給 B2，LANDMARK-SITE-FIX）

1. **基座到 6 m 為止、上坡側還埋著的 8 座**（`stillSunk`；括號是還埋多深）：`hk-chi-lin-nunnery`（13.5 m）、`hk-che-kung-temple`（7.5）、`hk-po-lin-hall`（6.6）、`fgs-main-hall`（3.1）、`tw-cien-pagoda`（3.0）、`fukuoka-gas-holder-701217745`（2.4）、`jp-shrines-yutoku-inari`（1.9）、`fgs-big-buddha`（0.6）。B2 重量座標與地坪後，改一座就從 `stillSunk` 拿掉一座。（2026-12-26：`hk-po-lin-hall` 換新模型後已移出，決策 2262。2026-12-27：`hk-che-kung-temple` 同樣移出，決策 2270。）要整平地面的話等單 D 的定高區。
2. **站低的 3 座**（`LandmarkMesh.standingLow`，不補基座）：`jp-bridges-tsujun`（兩端埋 5.3 m；該改成 `deck:` 那樣兩端對地面）、`jp-dazaifu-taiko-bridge`（0.8 m）、`tw-dragon-tiger-pagodas`（2.1 m；等單 H 把湖面定高）。改好就從名單拿掉。
3. **指南宮**（`Map3DTaipeiTemple.zhinan`）：落差 23.3 m，基座 6 m，還埋 16.4 m。計畫說它離 OSM 主體 49.3 m，先重量位置。
4. **不畫的 240 座廟**：廟埕範圍內地面落差超過 6 m，連土地公廟大小（12 × 11 m）都站不下。`templesNotStood` 是門檻。單 D 的定高區做好後可以替它們整一塊平地。
5. **這張單的檔管不到的**：圓山大飯店（`Map3DTaipeiLandmarks.swift` 的 `addTaipeiLandmarks`）、多良車站與其他車站地標（`Map3DStationLandmarks.swift`）、日月潭自己放的那幾座、香港舊的那批高樓（`Map3DHongKongLandmark`，有自己的 `baseHeight`）。沒動。
6. **有 `sink`、`deck` 的**照舊（凌霄閣、文武廟前後殿、各座橋）；`testReport` 會印它們的數字。

## UNVERIFIED

- 實機上的樣子，沒有截圖。基座是腳底的凸包：L 形或分散的模型（聖誕老人村 `rovaniemi-arctic-village`、佛光山本館）凹進去的地方會多一塊石平台；路剛好從凹處穿過時會被平台蓋住。看到不對的，在那座地標寫 `plinth:` 換顏色，或加進 `standingLow`。
- 廟在有路、有軌道的真實場景裡畫小一號與不畫的數量：測試只看地面，沒有路。
