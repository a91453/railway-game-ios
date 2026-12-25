# OPENING-FESTIVAL：1.0 開業紀念祭（派工簡報 #267、#270，決策 2173）

## 做了什麼

已接手並完成。活動、任務、徽章、塗裝、煙火、三語文案、更新小卡、測試與截圖測試都在同一張 PR（分支 `claude/project-thread-qyfvqv`）。規則、做法與理由在 [決策 2173](../decisions/2173.md)，徽章的顏色在 `docs/UI_THEME.md`「開業紀念祭的徽章與花結」。

- 存檔 v131、golden 79、`Sources/GameCore/`、`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/` 都沒動。
- 壓縮次數：前一個 session 2 次（照規定交接），接手的 session 1 次。

## 還留下什麼

- Android 還沒有這個活動（決策 2173 §6）。
- 截圖：`WebsiteScreenshotTests` 的 `testOpeningFestival`、`testOpeningLivery`，照規定只跑一次，圖由總控看過才合。
- 1/7 之前上架的版本，活動卡要等到當天才出現；要先看可用 Debug 版的啟動參數 `-screenshot-opening-event`（日期當成 1/15）與 `-screenshot-opening-badges`（三枚徽章都拿到，不寫檔）。

## UNVERIFIED

- 實機的畫面、幀率與夜間煙火，等內部測試版。
