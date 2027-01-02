# UNDERGROUND-MALL-PHASE-2A：多層車站與地下街 Phase 2A（決策 1854）

## 進度

- 做到哪：GameCore 的資料模型、指令、帳本與存檔 132 已完成，Android 的 Kotlin 移植已同步；PR #3902 是 Draft，1.0.0 核准上架前絕不合併。
- 已驗證什麼：Swift 112 個類別 1,010 項、Android JVM 6,357 項，都是 0 失敗（細目在決策 §6）。
- 下一步的第一個指令：`git fetch origin main && git merge-tree --write-tree HEAD origin/main`（看有沒有新的衝突；沒有就不要併）。

## 工作

- 分支 `claude/1854-underground-mall-phase2a`，PR #3902。存檔 131 → 132，golden 不動，決策 1854。
- 實作 session 已壓縮兩次，依規定停手；之後的衝突或紅燈由接手的 session 處理。

## 還留下什麼

1. **1.0.0 核准上架後才能合併**，由總控決定。合併前先確認 `main` 的存檔版本仍是 131；132 若被別人用掉，要改號並重做 fixture 的檔名與版本。
2. Draft 的 CI 只跑一小組，gate 一定是紅的（決策 2433）。要看完整結果，加 `full-ci` 標籤再推或重跑。
3. 決策 §4 的限制：畫面與模型、鋪隧道時避開地下街、步行轉乘、Android 沒移植的部分。
4. `main` 每次改到有雜湊鎖的 Swift 檔（`GameWorld`、`Accounts`、`Assets`、`DisplayText` 等），併入時兩邊的鎖會衝突或過期：先確認 Kotlin 兩邊的改動都在，再照合併後的 Swift 重算雜湊。

## UNVERIFIED

- 完整的 Swift 分片、macOS／Xcode 建置與 Android 的原生建置沒有在本機跑，留給 CI。
- 經濟平衡 NOT ASSESSED。
