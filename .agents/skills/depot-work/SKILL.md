---
name: depot-work
description: 做或改機廠（車廠）之前先讀：收購真實路線時蓋的機廠（位置、入出庫線、股數）、玩家自己蓋的機廠、入出庫與回送的規則、收班與清晨的死結。Use before adding or changing a depot or yard (RealLineDepot, RealLineAcquisition's depot laying, RealLineDepotAddition, RunDepot.swift, depot-related deadlock rules), or when a ticket says a depot is full, trains stand at platforms overnight, or the first morning runs are not sent.
---

# 做機廠：公開的程式規則

機廠選址經驗、歷次死結修法對照表、GameCore 入出庫踩坑紀錄、班次與股數判定細節，2026-12-06 搬至私有庫 `a91453/railway-assets-private-2`（`../railway-assets-private-2/docs/studio/skills/depot-work.md`）。**動機廠或相關調度規則之前先讀那一份**；這裡只留公開建置與報告測試入口。

## 公開程式規則與檢查

- `SaveFixtures/`、`ReplayFixtures/` 與 golden 期望值不因鋪軌調整而任意更動；收購價變動另照 [economy-balance](../economy-balance/SKILL.md) 檢查。
- 建置與量測入口（`GamePresentationTests`／`GameCoreTests`）：
  `swift build --build-tests -Xswiftc -warnings-as-errors`
  `DEPOT_RETURN_REPORT=1 swift test --skip-build --filter DepotReturnReportTests/<test>`
- 另跑 `RealLineBoughtAgainTests` 驗證拆線重買；機廠工具說明見 `tools/rail-depots/README.md`。
- 照 `CLAUDE.md` 回報 VERIFIED／UNVERIFIED，明列跑過的測試格與未跑項目。
