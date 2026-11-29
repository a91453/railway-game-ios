# CIOPT-20：0.6.0 (155) 發版例行的 CI 優化

串「加快 CI 第 20 輪」，分支 `claude/project-thread-yj3cg2`，2026-11-29。接 `docs/handoff/CIOPT-19.md`「下一步」。

## 量到的

1. **最近一次真的全跑的 nightly（46199050907，main 74485e0，11-28 22:55Z）**：15 個分片都綠，最長 rest-1 20.2 分，其次 campaigns-2 16.3、-12 15.2、-13 14.7；最短 -4 8.1。**時刻表全日檢查 5 組紅 4 組**（hong-kong-realistic、taiwan-metro-realistic、taiwan-metro-simple、branch-lines-and-rovaniemi），是「比 main 的數字差」（例：南港島綫誤點 129 > 68 + 3、東鐵落馬洲 24 > 15 + 2），不是逾時；這是行為退步，不是 CI 速度，已轉給協調者，這串沒有動。
2. **main 16bf1e9（#2889）的推送 46263371175，最後一次完整一輪：rest-1 到 30 分被取消**（不是測試錯）。當時最慢的類別：`BoughtLineGroundTests` 256 s、`Map3DPlacementAuditTests` 147 s（權重 82）、`RealLineGradeCapTests` 104 s、`LoopsStraightBesidePlatformsTests` 57 s，都是 11-29 才加的，三個沒有權重。同一輪 campaigns-2 的測試跑了 26.5 分：`SharedStationLayoutShinkansenTests` 892 s。
3. **GamePresentation 十片也快滿**：main da5fe1b 的 selected-1 28.2 分（同一個類別 868 s）、main 2f1cc5c（155 那個 commit，46275781461）的 selected-5 27.1 分（`ThsrEndPlatformsTests` 372 s，新的、沒有權重，加 `SharedStationLayoutHongKongTests` 344 s）。十片合計 9,175 s 的測試（160 分），CIOPT-19 量的是約 6,700 s（112 分）。
4. **九州、山陽新幹線共站的兩個測試一天內變成 3.4 倍**：`testTheSanyoShinkansenStandsAtTheKyushuShinkansensPlatforms` 145 s → 525–538 s，`testKumamotoToShinMinamataStandsBesideHakataKumamoto` 111 s → 343–354 s（兩輪、不同機器都一樣，不是機器慢）。11-28 22:55Z 的 nightly（74485e0）還沒變慢，da5fe1b（11-29 11:53Z）已經慢了，中間是 #2868–#2895。沒有 Swift 工具鏈，這串沒有二分；最可疑的是「收購真實路線時讀進軌道經過的每一塊地形」與「每條邊都守坡度上限（決策 1045 §8）」。玩家買這幾條線時也會等比較久，已轉給協調者開單。

## 做了什麼

1. **再拆兩個類別**（只搬測試，斷言一字不改）：
   - `SharedStationLayoutShinkansenTests` 留熊本–新水俁（354 s）；新 `SharedStationLayoutSanyoTests`（山陽，538 s）。
   - `SharedStationLayoutHongKongTests` 留青衣高架（210 s）；新 `SharedStationLayoutAirportLinesTests`（機場線共用島式月台，134 s）。
2. **權重**（`CLASS_WEIGHTS`）：照上面三輪（16bf1e9、da5fe1b、2f1cc5c）裡較慢的那次，18 個比權重重的類別調高（Map3DFarViewTests 375 → 508、HongKongSharedTrackBuyOrderTests 320 → 432、RealUndergroundTests 114 → 185、Map3DSceneRebuildTests 88 → 172、Map3DPlacementAuditTests 82 → 147 等），12 個沒有權重的補上（ThsrEndPlatformsTests 372、BoughtLineGroundTests 256、RealLineGradeCapTests 104、LoopsStraightBesidePlatformsTests 57、三個 Map3DPlacementAudit*Tests 等）。沒有調低任何一個（只看到一兩次、多半是快機器）。
3. **完整一輪的放法**：山陽 → campaigns-4（原本最短，5.4 分）、熊本–新水俁從 -2 → -13、BoughtLineGroundTests 從 rest → -3、ThsrEndPlatformsTests → -12、Map3DPlacementAuditTests → -6、RealLineGradeCapTests → -7，機場線的新類別留在 -10。估計 -2 約 11.6 分、最重的 campaign 約 16 分、rest 每片約 14 分。
4. **GamePresentation 分片 10 → 12**（`PRESENTATION_PARTS`）。照新權重發牌、用 2f1cc5c 那輪的時間算：十片每片 14–17 分，十二片 11–14 分（原本最長 27–28 分）。自我測試的兩個預期與 `CLAUDE.md`「in ten jobs」跟著改。

沒有動放置偏差的基準檔（另一串在拆）；只改了 `Map3DPlacementAuditTests` 這個類別在分片表裡的位置與權重。

## 驗證

- VERIFIED（本機，這個容器）：`bash .github/scripts/swift-shards-selftest.sh` 通過；campaign 名單沒有重複的類別。
- UNVERIFIED LOCALLY：Swift 編譯與測試（這個容器沒有 Swift 工具鏈）。這張 PR 改了 CI 腳本，PR 自己跑完整一輪，結果寫在 PR。

## 沒做的與原因

- **30 分時限：不調高**（同 CIOPT-19）。
- **讓那幾個測試本身變快：不做**，慢在收購鋪線本身（上面第 4 點），要修的是鋪線，不是測試。
- **CIOPT-17 第 5 項 `Map3DFarViewTests`（現在 508 s）**：仍是單一類別最重的之一，十二片後一片裝得下；要再快就得改測試量的範圍。

## 下一步

- 鋪線變慢那張單修好後，`SharedStationLayoutSanyoTests`、`SharedStationLayoutShinkansenTests`、`ThsrEndPlatformsTests`、`BoughtLineGroundTests` 的權重照新的時間調回來。
- 約 2026-12-03：CIOPT-18 的 Mac runner 一週量測（照舊）。
- 下次發版後的 CI 例行：照 CIOPT-19「下一步」第 3 點；另外看當天新加的類別有沒有權重（這次三次快滿都是新類別沒有權重）。
