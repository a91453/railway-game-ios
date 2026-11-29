# THSR-PLATFORMS（決策 1060）交接：高鐵台中站閃爍、台中兩島六股、通過線旁不畫月台、地下月台不跨軌

2026-11-30，雲端工作串（分支 `claude/project-thread-6ivtjw`）因週額度用完，寫完程式、沒驗完就交出。接手的人（Antigravity）從這裡做完。來源：Chien 0.6.0 (155) 的錄影與「桃園月台 列車好像會撞到月台」。

## 已經寫好（都在分支上）

1. **閃爍**：`Map3DStationExterior.withoutCoveredUndersides`（`Map3DStationExteriors.swift`），`carved` 一開始就呼叫。原因是外觀模型裡「盒子的底面」和「下面盒子的屋頂」同高、不同色，沿軌道挖開後露出來，兩面互搶深度（z-fighting），不是 LOD。測試 `Map3DStationExteriorsTests.testAStoreysFloorOnARoofIsLeftOut`、`testNoStudyCutKeepsAFloorOnARoof` **VERIFIED 通過**（Linux）。
2. **台中兩島六股**：`RealBranchLine.thsrTaichungLoops`、`realTracks` 台中 6、`routePreferences` 的 `platforms.count >= 4`（`RealLineAcquisition.swift`）。量到六股在 −22、−11、−5、0、+6、+17 m，各股月台旁直線（偏差 0.0 m），**VERIFIED**。
3. **通過線旁不畫月台**：`Map3DStoppingTracks`（`Map3DScenePlatforms.swift` 檔尾）、`throughPlatforms(of:middles:)`、`platformPlacing(... through:)`。高鐵站裡沒有任何路線偏好點名、而且兩側都有被點名股道的那一股算通過線，不畫月台、也不當島式的另一半。
4. **地下月台**：`Map3DUndergroundStations.lay(_:point:stopping:)`：島式的另一半中間不能隔著別的股道；兩側都有股道時放比較寬的那側、不超過空間，不到 2 m 就不放；高鐵站月台邊 1.76 m。`Map3DSharedBuild.UndergroundKey` 多記 `stopping`。
5. 測試 `ThsrTaichungPlatformsTests`（12 站逐站：月台型式、月台離任何軌道中心 ≥ 1.73 m）、決策 `docs/decisions/1060.md`、更新說明 `WhatsNewNext/fixed/2026-11-30-thsr-taichung-islands-no-flicker.txt`、技能 `real-line-laying` §4 一列。

## 還沒驗（UNVERIFIED，照順序做）

1. `swift build --build-tests -Xswiftc -warnings-as-errors`（第 3、4 項寫完後還沒編過一次乾淨的）。
2. `swift test --skip-build --filter "ThsrTaichungPlatformsTests|ThsrEndPlatformsTests|Map3DStationExteriorsTests"`。`ThsrTaichungPlatformsTests` 的斷言是照設計寫的，還沒跑過：預期台中 4 個島式半邊（各 ≥ 3 m）、其他四股站各 2 座 ≥ 3 m 的岸式、每站印一行 `THSR-PLATFORMS`。`ThsrEndPlatformsTests` 可能因地下高鐵月台邊 1.6→1.76 m（南港島式半邊 3.9→3.74 m）要調數字。
3. 動到共用規則，要跑：`Map3DXRayRealTests`、`Map3DSharedBuildTests`、`Map3DUnderground*`、`SharedStationLayoutTests`、`SharedStationLayoutShinkansenTests`、`LoopsStraightBesidePlatformsTests`、`ThsrSaleTests`、`RealLineRebuildTests`、`Map3DSuspensionBridgeTests`、`WhatsNewTests`、`python3 -I tools/golden-checks/doc_numbers.py --check`。地下月台的新規則會動到非高鐵的地下站（兩側都有股道、沒有島式夥伴的那種），有測試紅就逐站看是不是原本就蓋在軌道上。
4. 放置偏差小樣本 `Map3DPlacementAuditTests`（含「台中烏日／台74高架／高鐵」）；數字動了照規則同 PR 調 `Tests/GamePresentationTests/PlacementAudit/Map3DPlacementAuditBaseline.swift`，並跑 `PLACEMENT_AUDIT=1 PLACEMENT_AUDIT_ONLY=taiwan` 的 `testWholeAuditHoldsItsBaseline`。#2896、#2904、#2908 在排隊，一張一張合，後合的併 main 重量。
5. 高鐵體檢 `TimetableCheckupTaiwanTests`（預算 `CheckupBudgets/Taiwan.swift` 的 `thsr_sched:THSR realistic`：沒發 0、晚點 38、出庫晚 9、尖峰 12）：台中多兩股後要重量，數字變了在 PR 說明並改預算。約 40 分鐘。
6. 決策 1060 與 PR 補上量到的數字；`docs/decisions/1060.md` 目前只寫了台中與閃爍，第 3、4 項（通過線、地下月台、桃園）要補一節。
7. PR 轉 ready、CI 綠就合，在 #2878 留言。

## 留給下一張單

- **台北**：真實是兩座島式四股（四股都停車）。這張 PR 之後畫成待避線外側兩座岸式（和桃園一樣）。要改成島式得把台北的待避線改鋪在 11 m 外（`realLoops` 加台北）、正線月台也列進偏好或備用月台，並重跑體檢。
- **苗栗**的真實月台型式在 `tools/station-platform-types/platform_types.json` 還是 unknown。
- 板橋（岸式 ×1 的記載）、左營、南港這次量起來月台都離軌道 ≥ 1.74 m，沒動。
- `Map3DXRay.platforms`（只有測試在用）還是舊規則，和 `lay` 不再逐一對應；`Map3DXRayRealTests` 若因此紅，改成由 `lay` 的結果換算。

## 量到的原始數字（修之前，main 9e1b108 加台中六股）

四股高架站（台南、嘉義、雲林、彰化、苗栗、新竹）：股道 −11、−5、0、+6 m；畫出 4 個「島式半邊」各寬 1.14～1.36 m（正線與待避線中間 2.5 m 的窄條），外側沒有月台。地下四股站（桃園、台北）：`lay` 把每股配給 11 m 外的那股，島蓋在中間那條正線上（讀程式得出，修後由測試驗）。
