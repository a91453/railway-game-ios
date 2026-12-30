# THREE-HERITAGE-2420：聖福寺、旗桿屋、鹿港天后宮接回 3D 地圖

## 做了什麼

- 三座都接回遊戲，決策 `docs/decisions/2420.md`。派工簡報 #383，由第二個 session 接手做完，分支 `claude/project-thread-ll13zx`（接替 `claude/project-thread-uvxode` 與 PR #4517）。私有素材庫另有一張配對的草稿 PR，要一起合併。
- 前一個 session 留下的 2 項紅燈（`Map3DHKCentralTowersTests`）修好了：旗桿屋的西北格角由 27.9 m 改成 21.8 m，主館基座加深 3.2 m 並改成石色。中銀大廈的登錄值與測試沒有改。
- 併入 `main` 的 `268cc77c` 後整包重編、相關測試重跑，數字寫在決策第 4 節與第 11 節。
- 存檔版本 131、golden schema 79、`GameCore` 都沒有動。

## 還留下什麼

沒有。

## UNVERIFIED

- iPhone 與 Android 實機畫面與幀數。
