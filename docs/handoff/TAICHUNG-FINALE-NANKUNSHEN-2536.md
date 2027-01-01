# TAICHUNG-FINALE-NANKUNSHEN-2536：九德站、頭家厝站與南鯤鯓代天府

派工簡報 #411，決策 2536，分支 `claude/project-thread-t6mzaz`。存檔 131、golden 79 不動。實作的工作串壓縮過 2 次，照規定停手，剩下的寫在這裡。

## 進度

- **做到哪**：三座模型、登錄、鎖檔、翻譯、更新小卡、測試、預覽圖與決策都完成，已開 Draft PR。
- **已驗證**：列在 `docs/decisions/2536.md` 第 12 節，每一項都寫了跑的版本。
- **下一步的第一個指令**：`gh api repos/a91453/railway-game-ios/pulls/4646 --jq .mergeable_state`。海外六城遠景（#4641）已經併進這個分支，臺中遠景也重量過。

## 還留下什麼

1. 決策 2536 第 12 節 UNVERIFIED 列的項目：實機畫面、iOS 與 Android 建置、整套測試。
2. `tw-station-tra-liujia` 與 `tw-station-hsr-hsinchu` 沒有登記進 `Map3DStationPlatformGapFillTests.filled`（`main` 原有，和這張簡報無關）。用 `STATION_DECKS_REPORT=1` 跑 `Map3DStationDecksTests` 會看到兩項紅與應填的數字。

## 容易踩到的

- 改 `floodlit` 會讓鎖檔的雜湊跟著變，要用 `LANDMARK_LOCKS_WRITE=1` 重寫。
- 九德的 `railHeight` 只能在 16.64 m 附近：低於 16.63 m 月台認不出來，到 16.8 m 屋頂會被列車的空間切掉。
