# OHL-MAST-ON-DECK：高架上的電桿站回橋面，電車線從公路橋下面過

派工單：`a91453/railway-assets-private-2` `docs/audits/all-objects-height-placement-2026-11-29/PLAN.md` 的 C。
串：規劃4 工作串「讓高架電桿站回橋面」。分支 `claude/project-thread-pgj5ui`。
決策：不開新號，寫在決策 326 的「後來」（`docs/ARCHITECTURE.md`）。存檔、golden、replay、GameCore 不動。

## 進度

- 做到哪：做完，PR 已開；這串壓縮第 2 次，照規則不再接新工作。
- 已驗證：新的稽核測試 `Map3DPlacementAuditOverheadLineTests`（淡海 291 支、南港島綫 155 支、熊本市電 2 支、羅瓦涅米 42 支在橋面外的電桿都變 0；電桿與電車線穿過公路橋 0）；地面線：凱米耶爾維線地面段的場景摘要前後相同（`fede2a460373300f`），穆羅拉線地面段腳下那一塊相同（`abd580b4cd97c8a7`）。
- 下一步的第一個指令：`PLACEMENT_AUDIT_OHL=taiwan,hongkong,fukuoka swift test --skip-build --filter Map3DPlacementAuditOverheadLineTests/testReport`（這三張地圖全部的線還沒量；羅瓦涅米量過了）。

## 做了什麼

- `Map3DOverheadLine.swift`：橋面不夠寬（捷運、輕軌半寬 2.2 m，臺鐵 2.5 m）時，電桿站在護欄那一線上（離軌道中心 2.025／2.325 m），腳下是一塊和護欄連在一起的墩座；高鐵（半寬 4.25 m）與桁架橋照舊。
- 公路橋的梁底離電桿頂不到 0.3 m 時，那裡不立桿，接觸線與吊線改吊在梁底下（接觸線低 0.3 m、吊線低 0.1 m），前後 12 m 慢慢降下來，橋的兩緣各一個吊架。
- 梁底低到連集電弓都過不了（接觸線會低於 4.2 m）的橋，電車線在橋面前 1 m 收掉，橋下不畫線。
- `Map3DSceneTrack.swift` 只加兩行，把每條高架線的橋型記給電桿用。
- 新測試：`Map3DOverheadLineTests` 加 5 個；`Tests/GamePresentationTests/PlacementAudit/Map3DPlacementAuditOverheadLineTests.swift`（門檻在檔案裡）。

## 還留下什麼（都不是這張單的檔案）

1. **淡海輕軌有 7 座公路橋比集電弓還低**（main 16bf1e9 上量的；梁底離軌面 1.99～4.32 m，最低的那座車會穿過去）：(25.17355,121.45822) 2.37 m、(25.16662,121.45977) 4.32 m、(25.16661,121.45969) 3.95 m、(25.16992,121.46065) 3.74 m、(25.16964,121.46071) 4.21 m、(25.16992,121.46060) 3.84 m、(25.15386,121.45904) 1.99 m。併 main 之前（157228e）是 6 座，(25.16661,121.45969) 那座當時線還過得去。這是公路橋與軌道的高度關係，屬第 2b 階段 RAIL-ROAD-CROSSINGS（`Map3DRoadBridge.swift`、`Map3DCrossings.swift`）。修好後把稽核測試裡的 `danhaiBridgesTooLowAllowed` 從 7 改成 0。
2. **`Map3DRoadBridges.overTrack`（6.5 m）沒有算梁深 1.6 m**：橋面在軌面上 6.5 m 時，梁底只剩約 4.86 m，低於接觸線 5.2 m。同樣給 2b。
3. 稽核寫熊本市電 20 支，現在的 main 只量到 2 支在橋面上（線的鋪法後來變了），兩支都已回到橋面。
4. 臺灣、香港、福岡全部的線的報告（上面的指令）還沒跑；羅瓦涅米跑過（5772 支桿、88 支在橋面上、2 座矮公路橋，都是 0）。這個報告不在每晚的檢查裡，要有人下指令才跑。
5. UNVERIFIED：App 的編譯與 UI 測試（交 CI）、實機的樣子。
