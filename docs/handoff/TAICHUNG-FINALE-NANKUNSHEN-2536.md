# TAICHUNG-FINALE-NANKUNSHEN-2536：九德站、頭家厝站與南鯤鯓代天府

派工簡報 #411，決策 2536，分支 `claude/project-thread-t6mzaz`。存檔 131、golden 79 不動。實作的工作串壓縮過 2 次，照規定停手，剩下的寫在這裡。

## 進度

- **做到哪**：三座模型、登錄、鎖檔、翻譯、更新小卡、測試、預覽圖與決策都完成，已開 Draft PR。
- **已驗證**：列在 `docs/decisions/2536.md` 第 12 節，每一項都寫了跑的版本。
- **下一步的第一個指令**：`git fetch origin main && git log --oneline HEAD..origin/main`，看海外六城遠景的 PR #4641 合併了沒有。

## 還留下什麼

1. **#4641 合併後**：它改了 `Map3DFarDetail.swift` 與 `Map3DFarViewTests.swift`。把 `main` 併進來，重跑 `Map3DFarViewTests/testTheFarthestViewOfTaichungIsWithinBudget`（雲端約 6 分鐘），臺中每一個高度都要在 960,000 面以內。
2. 決策 2536 第 12 節 UNVERIFIED 列的項目。
3. `Map3DStationDecksTests` 的 `DECISION-2426 kinds` 是各類車站的數目，之後再加專屬車站的人要照 `STATION_DECKS_REPORT=1` 印出的表更新。

## 容易踩到的

- 改 `floodlit` 會讓鎖檔的雜湊跟著變，要用 `LANDMARK_LOCKS_WRITE=1` 重寫。
- 九德的 `railHeight` 只能在 16.64 m 附近：低於 16.63 m 月台認不出來，到 16.8 m 屋頂會被列車的空間切掉。
