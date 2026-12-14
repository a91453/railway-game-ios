---
name: real-line-laying
description: 收購真實路線怎麼鋪（RealLineLaying、RealLineAcquisition）：車站、站內待避線、第二條正線、高架與隧道、和公司已有的線共站。改鋪線規則、加新地圖的線、或有人回報「兩條線月台分開／疊在一起／一條在橋上一條在橋下」之前先讀。Use before changing how a real line is laid when bought (RealLineAcquisition.swift, RealLineSharedStation.swift, RealLineRing.swift), adding a new map's lines for sale, or when a report says two lines' platforms at one station are split, stacked or on different levels.
---

# 收購鋪線：公開的程式規則

共站對齊原則、探針細節、跨系統／高架地下分層規則與歷次鋪線教訓表，2026-12-06 搬至私有庫 `a91453/railway-assets-private-2`（`../railway-assets-private-2/docs/studio/skills/real-line-laying.md`）。**改鋪線規則或加新地圖路線之前先讀那一份**；這裡只留公開程式入口與必跑測試。

## 公開程式規則與檢查

- 收購鋪線主程式在 `Sources/GamePresentation/RealLineAcquisition.swift`；共站路線以 `RealLineBundle` 整組出售，新地圖須補進 `SharedStationLayoutTests.mapsChecked` 與 `RealLineBundleTests`。
- 改完必跑測試（須涵蓋同站不同購買順序與拆線重買）：
  `swift test --skip-build --filter "SharedStationLayoutTests|SharedStationLayoutKansaiTests"`（京阪神的共站在後者，決策 1452）
  `swift test --skip-build --filter "RealLineAcquisitionTests|RealLineRebuildTests|RealLineBoughtAgainTests|RealLineBundleTests"`
- 可用 `SHARED_STATION_REPORT=/tmp/shared.txt` 輸出改前／改後各共站高度與價格對照；3D 預覽見 `tools/map3d-preview/README.md`。
- 照 `CLAUDE.md` 回報 VERIFIED／UNVERIFIED（只改 `.json` 時刻表免重編 Swift，macOS Release 下不覆寫 `tools/train-models/hashes.lock.json`）。
