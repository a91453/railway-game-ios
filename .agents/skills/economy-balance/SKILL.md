---
name: economy-balance
description: 經濟與平衡怎麼量、怎麼判：改票價、成本、需求、城市成長、稅、貸款、子公司、挑戰目標之前與之後，用報告測試量出數字並對照目標，給出 HEALTHY／CONCERNS／CRITICAL／NOT ASSESSED。Use before changing any GameCore or GamePresentation rule or constant that moves money, ridership or city growth, or when judging whether the game's balance looks right.
---

# 經濟與平衡的量測：公開的程式規則

完整的平衡目標來源、各項報告情境、前後對照流程、檢視面向與判定標準，2026-12-06 搬至私有庫 `a91453/railway-assets-private-2`（`../railway-assets-private-2/docs/studio/skills/economy-balance.md`）。**改到錢、運量或城市成長規則之前先讀那一份**；這裡只留公開報告測試指令與必要檢查。

## 公開程式規則與檢查

- 報告測試位於 `Tests/GamePresentationTests/`，一律使用 release 建置量測：
  `swift build -c release -Xswiftc -enable-testing --build-tests`
  `BALANCE_REPORT=30 swift test -c release --skip-build --filter 'BalanceReportTests/testALineBetweenTwoTowns$'`
- 沒量到的項目誠實標記 **NOT ASSESSED**；golden 與 replay checksum 變動須逐項說明理由，不為過測任意改期望值。
- 相關驗證 shard：`.github/scripts/swift-shards.sh run campaigns-8`（含 `NewGameBalanceTests`、`GoldenScenarioTests`）；外部 MIT 授權見本目錄 `LICENSE`。
- 照 `CLAUDE.md` 回報 VERIFIED／UNVERIFIED（標明 release、base／head commit 與環境）。
