---
name: diagnosing-bugs
description: 難修的 bug 與效能退步怎麼查：先做出一個會在這個 bug 上變紅的指令（Linux 的 swift test、PROPERTY_REPLAY、問題回報重播、GameSim、批次對逐分），再列假說、一次改一個變數、修好後留下回歸測試。Use when diagnosing a hard bug, a failing CI shard, a deadlock, a save that does not load, or a performance regression, before reading code to guess the cause.
---

# 查 bug：公開的程式規則

完整的症狀對照表、縮小與假說流程、探針慣例與歷次踩坑指南，2026-12-06 搬至私有庫 `a91453/railway-assets-private-2`（`../railway-assets-private-2/docs/studio/skills/diagnosing-bugs.md`）。**查難修 bug 或效能退步之前先讀那一份**；這裡只留公開核心原則與測試指令。

## 公開程式規則與檢查

- **先有會穩定變紅的最小重現指令，再改程式**；修好後保留會在舊程式失敗的回歸測試。
- `GameCore` 必須保持決定論；貼指令與輸出時金鑰、token 與個人資料一律遮蔽為 `<REDACTED>`。
- 常用重現指令：`swift build --build-tests -Xswiftc -warnings-as-errors`、`swift test --skip-build --filter <Class>/<method>`、`PROPERTY_REPLAY=<suite>@<seed>@<case>`、`.github/scripts/swift-shards.sh run <shard>`、`TICK_REPORT=300 swift test --skip-build --filter TickCostReportTests`。
- 動到存檔格式須升 `SavedGame.currentVersion` 並補遷移與 fixture；外部 MIT 授權見本目錄 `LICENSE`。
- 照 `CLAUDE.md` 回報 VERIFIED／UNVERIFIED，移除所有臨時除錯輸出。
