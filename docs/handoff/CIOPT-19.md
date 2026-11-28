# CIOPT-19：0.6.0 (154) 發版例行的 CI 優化

串「縮短 154 之後 CI 的時間」，分支 `claude/project-thread-ld3y4y`，2026-11-28。接 `docs/handoff/CIOPT-18.md`「下一步」的「下次發版後的 CI 例行」，加上 154 發版當晚 GamePresentation 分片逾時。

## 量到的

1. **11-28 的 nightly 沒跑分片。** 46089136674 只跑 38 秒：`main` 最新的 025b147 在推送 run 46071649004 已經跑過每個分片（決策 413，日誌寫「already ran every shard of this commit」）。所以「最新一次完整一輪」是那次推送，不是 nightly。
2. **完整一輪（46071649004，main 025b147，11-27 21:53Z）的測試時間**：rest-2 17.2 分（1,012 s，最慢 KyushuShinkansenSouthTests 107 s，沒有權重）、campaigns-4 16.4、rest-1 14.7（SanyoShinkansenTests 64 s，沒有權重）、campaigns-5 12.2、-8 11.3、-13 11.3、-12 10.7、-11 9.3、-6 9.2、-3 8.6、-10 8.6、-1 7.6、-9 7.2、-7 7.0、-2 6.3。
3. **GamePresentation tier 的 selected-3 在 30 分逾時三次**：main fdfdb36 推送（46130008042）、main 1f5ef1a 推送（46145441361，154 那個 commit）、#2851 第一次（46151339148，重跑才過）。卡在 `SharedStationLayoutTests`：#2851 重跑時它一個類別 635 s（權重寫 281），慢的機器約 1.5 倍，前面的類別跑了 15 分才輪到它，就過 30 分。
4. **selected-4 也快滿**：#2851 第一次 28.5 / 30 分，`RealLineBoughtAgainTests` 595 s（權重 270）。兩個類別都是因為九州、山陽新幹線的測試（決策 1028–1032）加進來才變重：
   - SharedStationLayoutTests（#2851 重跑，快機器）：山陽 145 s、熊本–新水俁 111、接力海鷗 107、青衣 97、機場線 63、博多疊在地鐵上 41、香港全買 42，其他 7 個合計約 30。
   - RealLineBoughtAgainTests（#2851 第一次，慢機器）：香港機場三線 284 s、九州新幹線 233，其他 6 個合計約 80。
5. **八個分片總共 112 分的測試**（main 5f2ffb4 推送 46162657414：9.3–20.3 分），平均每片 14 分；慢機器 1.6 倍就是 22 分，加上準備約 4 分，任何一片多一個重類別就碰 30 分。

## 做了什麼

1. **把兩個重類別照地圖拆開**（只搬測試，斷言一字不改）：
   - `SharedStationLayoutTests`：留羅瓦涅米、台灣、香港全買、福岡地鐵與共用的 helper（約 70 s）；新 `SharedStationLayoutHongKongTests`（青衣、機場線，160 s）、`SharedStationLayoutKyushuTests`（博多疊在地鐵上、接力海鷗，148 s）、`SharedStationLayoutShinkansenTests`（山陽、熊本–新水俁，256 s）。helper 的 `metre` 從 private 改成 internal。
   - `RealLineBoughtAgainTests`：留台灣、羅瓦涅米、福岡地鐵（約 80 s）；新 `RealLineBoughtAgainHongKongTests`（284 s）、`RealLineBoughtAgainKyushuTests`（233 s）。
2. **權重**（`CLASS_WEIGHTS`）：SharedStationLayout 四個用快機器的時間乘 1.5（105／240／222／384），RealLineBoughtAgain 三個用慢機器的時間（80／284／233），補 KyushuShinkansenSouthTests 125、SanyoShinkansenTests 64，Map3DNightAndGroundTests 33 → 72。另照「修 154 的錯誤和 UI 測試」串量到的四輪 presentation tier（46130008042、46145441361、46160926018、46162657414）：HongKongBoughtAgainTests 91 → 183、CablewayToolTests 5 → 35、Map3DFrontageTests 14 → 33、Map3DCableCarTests 12 → 26、FerryCijinShoreTests 6 → 15、AmbientRealTrainsTests 4 → 14，補沒有權重的 KumamotoTramTests 50、Map3DStreetScootersTests 44、Map3DStationLandmarksTests 40、Map3DCityBusTests 22、StationAlignmentReportTests 19、RelayKamomeTests 17、Map3DKyushuLandmarksTests 17、NishiKyushuShinkansenTests 14。那四輪裡 SharedStationLayoutTests 最慢 817 s，拆後四個類別權重合計 951。
3. **完整一輪的放法**（第 2 段那次的最輕幾片）：SharedStationLayoutShinkansenTests → campaigns-2、RealLineBoughtAgainHongKongTests → -7、RealLineBoughtAgainKyushuTests → -9、SharedStationLayoutKyushuTests → -1、SharedStationLayoutHongKongTests → -10；KyushuShinkansenSouthTests 與 SanyoShinkansenTests 從 rest 搬到 -5（-5 少了大半個 SharedStationLayoutTests）。原本的兩個類別留在 -4、-5。
4. **GamePresentation 分片 8 → 10**（`PRESENTATION_PARTS`）。照權重算，十片每片約 994（約等於快機器 670 s、11 分），八片時每片 1,243。PR 的 presentation tier 最長那片從 20–28 分降到約 11–15 分，多 2 個 job（每個約 1.5 分準備）。`swift-shards-selftest.sh` 的兩個 8 片預期改成 10 片，本機跑過。`CLAUDE.md`「in eight jobs」改「in ten jobs」。

## 驗證

- VERIFIED（本機，這個容器）：`bash .github/scripts/swift-shards-selftest.sh` 通過；campaign 名單沒有重複的類別。
- UNVERIFIED LOCALLY：Swift 編譯與這些測試（這個容器沒有 Swift 工具鏈）。這張 PR 改了 CI 腳本，所以 PR 自己跑完整一輪，每個分片都會跑到新類別；結果寫在 PR。

## 沒做的與原因

- **把 30 分時限調高：不做。** 時限是安全網；拆類別、加分片才會讓等待變短。
- **讓這些測試本身變快：不做。** 每個測試都是在整張地圖上照不同順序買好幾條真實路線，慢在收購鋪線本身；要改就得改測試量的東西，留給寫那些測試的串。
- **CIOPT-17 第 5 項（Map3DFarViewTests 397 s，selected-1）**：這次 selected-1 17 分，十片後會再分散一點；仍等 Swift 那邊又變成瓶頸再處理。

## 下一步

- 這張合了以後看下一次 presentation tier（任何改 GamePresentation 的 PR）的十片時間，和第 1 段的完整一輪（下一次 nightly 或 GameCore 推送）：如果某片印「took N s; CLASS_WEIGHTS says M」，照數字改權重。
- 約 2026-12-03：CIOPT-18 的 Mac runner 一週量測（照舊）。
- 下次發版後的 CI 例行：先看 nightly 有沒有因為決策 413 跳過，跳過就改看它指的那次推送；再看 presentation tier 的 `selected-*` 有沒有接近 30 分，一個類別超過 300 s 就照這次的方式拆。
