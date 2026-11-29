# AIRFIELD-LEVEL（單 G：機場跑道貼平地面）

規劃4 工作串「讓機場跑道貼平地面」，分支 `claude/project-thread-rx6oaj`，決策 1056。存檔版本、golden schema、GameCore、fixture 都不動。派工單：`a91453/railway-assets-private-2` `docs/audits/all-objects-height-placement-2026-11-29/PLAN.md` 單 G（O6、O7、O8）。

## 做了什麼

- 新檔 `Sources/GamePresentation/Map3DAirfieldLevels.swift`：每條跑道一個平面（沿中心線對乾的地面做最小平方直線，坡度最多 1.5%，橫向水平），跑道、滑行道、停機坪碰到的 64 m 格登記成決策 1054 的定高區（`Builder.fixAirfields`，在 `levelGround` 之後，`Map3DSceneAssembly.swift`、`Map3DSceneRebuild.swift` 各一行）。
- `Map3DAircraft.swift`：飛機的滑行路徑每 15 m 取一點貼在地面上，停機位也貼地（`Laid.Field.onGround`）。
- `Map3DLowRise.swift`（`AirfieldClear.underWing`）：真實建物離跑道中心線 20.9 m 內不畫；離滑行道中心線 20.9 m 內也不畫，航廈與滑行道盡頭 30 m 內（停機位前的航廈、棚廠）除外。接在 `Map3DFootprints.swift`、`Map3DRealBuildings.swift`、`Map3DFrontage.swift`。
- 測試 `Tests/GamePresentationTests/PlacementAudit/Map3DPlacementAuditAirfieldTests.swift`：29 座機場逐座量 O6、O7，印 `AIRFIELD-LEVEL <代碼> …; before: …`；O8 的規則有單元測試。數字在決策 1056。

## 還留下什麼

- **和單 H（水域）的交界**：決策 1054 的規則是同一格水先於地面。單 H 會把整張圖的水格登記成水面；跑道的格如果被海岸線資料標成水，那一格會變成水位，跑道在那裡斜下去。`Map3DAirfieldLevels.runwayCells` 是所有跑道自己的格，鋪了跑道的就是陸地。單 H 說好在 Builder 留 `var dryCells: Set<ChunkKey>`（這些格不算水格）：後合的那一張在 `Map3DSceneAssembly.swift` 與 `Map3DSceneRebuild.swift` 的 `builder.levelGround(under:)` 前各加一行，把 `runwayCells` 交給 `dryCells`（兩條路要給同一組）。後合的那一張併 `main` 之後跑 `Map3DPlacementAuditAirfieldTests`，紅了就是這件事。
- O8 只有規則的單元測試，沒有逐座機場數建物的場景測試（要讀各地圖的建物檔，一座機場一個場景，跑一次很久）。盤點用的量法在私有 repo 的 audit 資料夾。
- `Map3DSceneRebuild.swift` 那條重建路徑沒有 `airfieldClear`（原本就沒有），所以重建的區塊裡 O8 的規則不作用；定高區有登記。
- 滑行道、停機坪的格在軌道壓住的格兩格內、或是世界的水格時不定高（軌道的高度不能動），那裡的鋪面照舊跟著抹平的地面。
- 多條跑道的機場（桃園兩條差約 9 m），滑行道與停機坪在兩個平面之間按距離平方反比混合，每 64 m 一個標記。

## UNVERIFIED

- iPhone 上實際看跑道、航廈、飛機起降：這裡沒有 Simulator，只有 Linux 上的數字。
- 南竿、北竿這種山上的跑道，定高之後兩側的地面最多只朝它收 3 m（決策 737 的上限），跑道邊會有陡坎；好不好看要在裝置上看。
