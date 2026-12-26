# NOBEOKA-STATION：延岡站＋encross 接入九州地圖（決策 2224）

派工簡報 #282。分支 `claude/project-thread-4mkuj7`，PR #4295（草稿）。實作的工作串上下文壓縮了 2 次，依規定停手，由新的工作串接著做。

## 進度

- 做到哪：接入本身做完了；剩下 Android 收購移植的對齊等總控裁決，CI 還沒全綠。
- 已驗證什麼：見下面「驗證」。
- 下一步：先看總控在討論議題對「派工簡報 #282 請示」的裁決（方案 A 或 B），再照「剩下的步驟」做。

## 等裁決的事

#4298（決策 2214，Android 收購移植）先合入 `main`，和這張 PR 有兩處對不上：

1. `RealLineAcquisitionEngineTest.swiftSource` 鎖住 `RealLineAcquisition.swift` 整個檔的 SHA-256。延岡的股道表一改，這項 Android 測試**一定會紅**。這是已知的紅，不是新的壞掉。
2. 五股的位置與道岔層級兩邊相同，排列順序不同：Swift 是東 11、西 5、東 17、23、29 m；Kotlin 是西 5、東 11、17、23、29 m。

總控先前只准這張 PR 動 `Android/` 的 `KyushuCredits.kt`，所以對齊的改動**沒有推上來**。

- **方案 A（建議）**：在 #4295 一起對齊。
- **方案 B**：#4295 不碰，由 Android 那邊在合併後補；中間 `main` 的 Android 單元測試會紅。

方案 A 的內容已經做好、驗證過，補丁在本專案檔案的 `nobeoka-2224/android-align.patch`，套得上這個分支。補丁不見時照這張表重做：

| 檔 | 改什麼 |
| --- | --- |
| `RealLineAcquisitionEngine.kt` 延岡那一行 | `listOf(Loop(-island, 1), Loop(between, 1)) + (1..3).map { Loop(-island - it * inner, it + 1) }`，註解跟著改 |
| `RealLineAcquisitionEngineTest.kt` | 拿掉 `NOBEOKA_BEFORE_2224`；延岡的偏移期望值改成 −11、5、−17、−23、−29 |
| 同上，`swiftSource` 雜湊 | `57beb75a84433798937f43a9fc1155cdb4725f78c7c75dd3d268f7a07cface4e` |
| 同上，第一組摘要 | `22991e455f2fbf13c9cba6dbfd15496b3eed8d0065f399b5a5ad67789b8dda8c` |
| `docs/decisions/2214.md`、`2224.md` | 對應的段落與雜湊 |

摘要是編譯過的 Swift 算的，不是抄 Kotlin 的輸出：3,411 列裡把延岡那一格換回舊表，得到的正是 #4298 原本鎖住的摘要。`RealLineAcquisition.swift` 若又被別的 PR 改過，兩個值都要重算。

## 剩下的步驟

1. 裁決是 A：`git apply` 補丁、commit、推上來。裁決是 B：不套，在 PR 說明寫明哪一項會紅、由誰補。
2. 等 CI 跑完，紅的自己修。
3. 又有別的車站先合入時會在 `Map3DStationLandmarksTests` 的清單衝突：兩邊的條目都留，順序照 `Map3DLandmarkRegistryList.swift`。
4. 素材那邊的配對 PR（只有文字）等這張合併之後再合，它的 `guard` 已經綠。
5. 全綠後在討論議題完單回報，寫明 head、VERIFIED／UNVERIFIED、壓縮次數 2，以及和簡報不同的兩處：決策檔是 `docs/decisions/2224.md`，`doc_numbers.py` 在 `tools/golden-checks/`。

## 驗證

VERIFIED（雲端 Linux，Swift 6.4.4）：完整清單在決策 2224 §10 與 PR 說明。
- 併到 `12e5f61f`（含宜蘭站與 #4298）之後重編連測試零警告，重跑 `Map3DLandmarkRegistryTests` 8 項、`Map3DNobeokaStationTests` 3 項、`Map3DStationLandmarksTests` 的車站清單與延岡 2 項、`NippoLineTests` 4 項、`WhatsNewTests` 8 項：0 失敗。分支上的 `71f44d36`（總控帳號併入 `main` `0fb02eda`）和測過的版本只差 Android、文件與工具，`Sources/`、`Tests/` 相同。
- Android 對齊的補丁：`RealLine*`、`DataSourceCredits*` 等 131 項全過（只在本機，沒有推）。

UNVERIFIED：iOS 與 Android 建置、整套測試（看 CI）；完整的 Android 測試；iPhone 與 Android 實機畫面與幀數。

存檔版本（131）、golden schema（79）、三個 fixture 目錄、GameCore 都沒有動。
