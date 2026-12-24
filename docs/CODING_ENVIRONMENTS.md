# 程式單環境分級：哪一種單在哪裡寫、在哪裡驗

作者 2026-11-27 定下（「由簡單到困難的程序碼，所選擇的環境就不一樣」「有高價值程序碼才用高 token 的環境」），
2026-12-23 照現況更新（決策 1895）。
派程式單、開工時照這份選環境與模型。測試方法本身（命令列、模擬器、實機、Mac 上開）在
[`TESTING_SOP.md`](TESTING_SOP.md)。
這份只回答「這張單用哪一種環境、哪個模型，才不會把 token 花錯地方」。

**會變的執行規定只寫在這裡**：模型與強度（第 3 節）、CI 在哪跑（第 1 節）、容器編不編得動（第 6.1、6.4 節）、
兩個平台怎麼驗（下表）。`CLAUDE.md` 與 `AGENTS.md` 只指過來，不重抄。

| 平台 | 雲端 Linux 能跑的 | GitHub Actions | 只有實機能答的 |
| --- | --- | --- | --- |
| 共用的 GameCore、GamePresentation | `swift build --build-tests`、`swift test --skip-build --filter <Class>` | `ci.yml` | — |
| iOS | 看程式碼；App 編不起來 | `ios-build.yml`（PR 跑短清單，`main` 的 full lane 跑全部 UI 測試）、`release-archive.yml`（未簽章封存） | 手感、fps、記憶體、溫度：TestFlight，或本機 `xctrace` |
| Android | 改到 C／JNI 介面：`swift test --filter GameCoreCTests`，`GameCoreJNI.c` 用 `clang -Wall -Wextra` 編。改到 `Android/`：下面的 Gradle 指令 | `android-probe.yml`（PR：fixture、JNI、debug APK、16 KB 對齊、JVM 測試；不屬於 gate）、`android-release-aab.yml`（只能手動：Release AAB、16 KB 對齊、合併後 Manifest 的權限） | 畫面、溫度、耗電 |

```sh
cd Android && LC_ALL=C.UTF-8 ./gradlew :app:testDebugUnitTest :app:lintDebug \
  :app:verifyDebugMergedManifestPermissions -x checkJniLibs
```

有 Android SDK（`ANDROID_HOME`）就必跑；沒有 SDK 或裝不了的環境，如實寫 `UNVERIFIED`，交給 `android-probe.yml`。
同一個容器不要同時跑 Swift 建置和 Gradle，記憶體會不夠。

## 1. 兩種環境

| 環境 | 誰寫程式 | CI 在哪跑 | token 花在哪 |
| --- | --- | --- | --- |
| **雲端** | 雲端 session（Linux，能跑 `swift test`） | GitHub 的 Linux 與 macOS 機器 | 寫程式、Linux 測試、看 CI 結果 |
| **全本地**（舊稱 C，下文的「C」都指它） | 作者 Mac 上的 session（Remote Control 或直接開） | 本機 Xcode、iPhone 模擬器自己建置與截圖；推上去後 CI 照常跑 | 同上，再加上 Xcode 輸出、截圖、操作模擬器的畫面 |

- PR 的 iOS 檢查一律用 GitHub 的 macOS 機器（同時最多 5 台）。自架的 Mac runner（`chien-mac`）已停用移除，不要重裝；
  作者哪天要重啟，設定在 [`MAC_RUNNER.md`](MAC_RUNNER.md)。
- **C 最貴**：每張截圖都是一張圖進對話，Xcode 的輸出很長，操作模擬器每一步都要再拍一張；同一件事在 C 做，
  token 通常是雲端的數倍（估計，未逐張量過）。它的好處只有一個：**能親眼看畫面、快速改了再看**。
- 實機手感、fps、記憶體、iCloud 不是 agent 的環境：作者的手機或 TestFlight（TESTING_SOP §2.3）。

## 2. 先看價值，再看難度

**token 只花在值得的單上。** 一張單要升到 C，必須同時是：

1. **高價值**：玩家會碰到的 bug、上架或發版前必修的、或優先清單加權分數 ≥ 3.0
   （權重照 NEXT_PRIORITIES §19；分數在私有 `docs/priorities/`）；**而且**
2. **雲端看不到答案**：要看畫面、動作或手感，而 CI 的 UI 測試、`website-screenshots.yml` 一次截圖答不了。

價值低的單（加權 < 3.0、不影響玩家、可以晚點做的整理）**就算麻煩也不升到 C**：留在雲端，
畫面靠一次截圖（ui-review §3「只試一次」）加作者發版後在手機上看；看起來不對就開下一張單，不在這張單上燒 token。

## 3. 分級表（由簡單到困難）

| 級 | 程式單類型 | 例子 | 預設環境 | 什麼時候升級 | 模型 |
| --- | --- | --- | --- | --- | --- |
| **1** | 只改文件、發版說明、資料表 | `docs/`、`WhatsNew`、地圖資料 JSON、時刻表資料 | 雲端（只跑 `WhatsNewTests` 等，決策 1017） | 不升級 | Opus 5.6 high |
| **2** | 模型、地標登錄接入 | 工作室交件的 GLB 轉 Swift、`registration`、雜湊鎖 | 雲端（UI 冒煙只跑工具列那支，決策 1019；審過的模型不拍截圖） | 不升級；模型外觀問題退回工作室，不在程式單上看 | Opus 5.6 high |
| **3** | 一般邏輯：GameCore 規則、數值、GamePresentation 的邏輯、一般 bug | 票價、需求、選單列什麼、卡片放哪 | 雲端（Linux `swift test --filter`，其餘交 CI） | 只在 bug 只出現在 iOS（Linux 重現不出）**且**高價值時，借 C 重現一次；修法回雲端寫 | Opus 5.6 high |
| **4** | 畫面、版面的小改 | 面板加一列、按鈕位置、文字長度、顏色 | 雲端＋一次截圖（`website-screenshots.yml`） | 高價值，且截圖看出要來回改兩次以上 → C | Opus 5.6 high |
| **5** | 要看動態、手感的：新畫面、動畫、觸控、3D 場景的鏡頭與光 | 新面板、轉場、拖曳建造、夜景 | 高價值 → **C**；價值低 → 雲端＋一次截圖 | 手感、幀數 → 作者實機（TestFlight） | Opus 5.6 high |
| **6** | Xcode 專案設定、Info.plist、Asset Catalog、權限、簽章與發版流程 | `project.yml`＋XcodeGen、entitlements、`release-archive.yml` | 雲端（Linux 上用 XcodeGen 產生、`release-archive.yml` 驗）；簽章與 TestFlight 只在 GitHub 或發版專用 runner | CI 的錯誤訊息看不懂、要在 Xcode 裡點開設定才知道 → C 看一次，改法仍寫進 `project.yml` | Opus 5.6 high |
| **非常難** | 跨級：查三輪還沒找到原因的 bug、死結、效能退步、存檔遷移、決定論、GameCore 大改 | 收班死結、tick 變慢、存檔讀不回 | 照它本來的級 | — | 開工標「非常難」才用 **Opus 5.6 xhigh** |

- 模型一律是 `claude-opus-5-6`：平常 `high`；只有開工時就標「非常難」的單才升 `xhigh`；不開 `max`，也不用 Fable／Mythos（決策 1895）。
  Opus 做到一半卡住的，先照 `.claude/skills/diagnosing-bugs` 做出會變紅的指令再判斷要不要換。
- 一張單跨兩級，照高的那級；但**升到 C 仍要先過第 2 節的價值門檻**。

## 4. Mac 太忙時退回（作者 2026-11-27：「本地真的太忙也要有退回半雲端、全雲端機制」）

Mac 同時是 C 的工作機和工作室的建模機。忙的時候一律往雲端退，不等 Mac。

### 4.1 C → 雲端寫程式

有下面任一條就不開 C，已經在 C 的退回雲端：

| 條件 | 怎麼看 |
| --- | --- |
| Mac 離線、Remote Control 2 分鐘內接不上 | `list_devices`、`start_remote_control` 的回覆 |
| 工作室正在跑建模（會吃滿 CPU 與 GPU） | Mac 的工作室任務清單有進行中的單 |
| 本機一次建置超過 15 分（平常幾分鐘） | 建置指令的時間 |
| 磁碟或 swap 過了下面的紅線 | `df -h ~`、`sysctl vm.swapusage`（清法見 TESTING_SOP §5） |

**本機 Mac（12 核、32 GB）的紅線**：

- 可用磁碟維持 100 GiB 以上；不到 80 GiB 主動清理，不到 30 GiB 暫停本機的 Swift 建置。
- swap 維持 6 GB 以下；Swift 建置用 `lockf` 排隊，一次只編一個。
- 不在本機用單一行程重測全部地圖（例如整套 `DEPOT_CENSUS=1`），交給 CI。

**怎麼退**：C 把手上的改動推到分支（推不了就把 patch 交回雲端的串），PR 說明寫清楚在 C 看過什麼、
還沒看的寫 UNVERIFIED；之後由雲端接著寫，畫面照第 2 節用一次 `website-screenshots.yml`（在 GitHub 的機器跑，不用 Mac）。
高價值又非看不可的，在交接寫「等 Mac 空了再看」，不讓整張單停著。

### 4.2 自架 Mac runner：已停用

`chien-mac` 已移除，PR 的 iOS 檢查都在 GitHub 的機器上，沒有要手動退回的步驟。等得久也不要輪詢，照第 6 節等事件。
PR 的 run 可以取消，**`main` 的推送 run 一律不取消**（`CLAUDE.md`）。

## 5. 在 C 怎麼省 token

C 只用在要看的那一段，看完就回雲端：

- **只做要看的事**：寫程式、跑 Linux 測試仍在雲端；C 只負責建置、截圖、確認畫面。改法定了就推分支，交給 CI。
- **Xcode 的輸出不整段讀**：`xcodebuild … 2>&1 | tail -40`，或只撈 `error:`、`warning:`、`failed` 的行；
  測試結果用 `xcrun xcresulttool` 撈失敗的那幾個。
- **截圖少拍**：每個狀態改前改後各一張，同一台模擬器、同一個鏡頭（TESTING_SOP §2.2）；能用 UI 測試或無障礙元素回答的
  （「按鈕在不在」「文字對不對」），不用截圖。
- **不用滑鼠一步一步點模擬器**：用 UI 測試或啟動參數直接進到要看的畫面，再拍一張。
- 同一台 Mac 的工作室也在用，一次只開一個 C。

## 6. 雲端怎麼省 token 與時間

- 推一次完整的改動，不要一段一段推（每推一次就多一輪 CI、多讀一次結果）。
- 等 CI 不輪詢：訂閱 PR 的事件，結束這一回合，結果來了再醒。
- CI 紅了只讀失敗那個 job 的最後幾十行，修好只重跑失敗的（CLAUDE.md「Environments and validation」）。
- 截圖、full lane、`full-ci` 都不是預設：照 ui-review 的三級與 CLAUDE.md 的規則，用得到才開。

### 6.1 這台容器該跑什麼：看 `nproc` 和 `.build`，不要假設（2026-12-23 改寫，決策 1895）

現在的雲端容器是 4 核；2026-12-01 寫下的「2 核不冷編」只在真的遇到低配容器時適用。開工先看 `nproc` 和有沒有 `.build`：

| 情況 | 做什麼 |
| --- | --- |
| `nproc` 至少 4，改到 Swift | 照常跑 `swift build --build-tests -Xswiftc -warnings-as-errors` 和受影響的 `swift test --skip-build --filter <Class>`；沒有快取也編 |
| 只改文件、Python 或翻譯檔，沒有 `.build` | 不冷編；跑對應的 Python 檢查就開 PR，其餘交 CI |
| `nproc` 不到 4，有 `.build` | 可以增量編譯，只跑受影響的快測試 |
| `nproc` 不到 4，沒有 `.build` | 照第 6.4 節，不冷編 |

不論幾核：

- 單一測試超過 **3 分鐘**就停下來交 CI：24 小時的全線模擬（`ShinkansenThroughRunsTests`、全天 `TimetableCheckup`）、
  `PLACEMENT_AUDIT=1` 的全境或單區稽核（雲端最多跑 `testSampleHoldsItsBaseline`）。簡報指名要在雲端量的不在此限。
- 沒有衝突不要順手併 `origin/main`：大檔一變，`.build` 快取就作廢。
- 主實作編譯零警告、快測試通過就推分支開 PR。之後只補決策、預算表或 `WhatsNewNext` 時，跑完
  `doc_numbers.py --check` 就好，不必重編。
- PR 附 **3 行交接卡**：分支與 HEAD、改了什麼、留給誰測什麼。沒跑的寫 `UNVERIFIED`。

### 6.2 派單前置與多線排點／幾何規則（2026-12-01，PR `#2989`、`#2990` 經驗）

- **舊臨時方案退場先寫死**：凡是舊版留有臨時分段線或臨時基地（如 `KS2`、臨時站外車輛基地），開工需求就先明定是否同單撤除，避免寫到一半全線重整。
- **拓撲／基地變更排在直通之前**：會改變車站角色（如端點站恢復中間通過站）或收容基地的單，優先順序排在依賴該站過夜／折返的直通單之前，避免兩張 PR 互撞重工。
- **多線共用站時刻表衝突先用 Python 0.5 秒靜態掃描**：只要兩條以上路線共用車站或機廠，先用 Python 檢查「合併所有線後的同時佔股數」與「同向／對向咽喉最小間距（至少留 ≥ 6 分鐘緩衝）」，不要把 13 分鐘的 24 小時 XCTest 當試誤工具。
- **多線共站與幹線鋪軌幾何也先用 Python 秒級預檢**：新增長距離幹線或共站支線前，先檢查四件事再動手編譯 Swift——(a) 新舊線在共站端點的平行並線長度與橫向間距（超過 `sharedEnds` 預設 630 m，如宜蘭線×深澳線平行 980 m，先設 `alongReach` 並確認共站 `crosses`）；(b) 8 輛以上長編組月台長度 vs. 起訖站股道直線段（`loopReach`）；(c) 四線待避站（`overtakeStations`）不放進 `islandStations`；(d) 沿河／沿海複線是否需開 `besideTrack`。

### 6.3 雲端 Linux 容器防呆三條（2026-12-01，PR `#2989` 經驗）

1. **長指令絕不用 `IsDaemon: true`**：背景設成 daemon 結束不會主動喚醒，會讓容器進入休眠卡死；改用 `tmux` 搭配非 daemon 的 `timeout` 監控。
2. **Linux Swift 工具鏈一律裝與 CI（`ghcr.io/a91453/railway-game-swift:6.4-noble`）一致的最新修訂版**（例如 `6.4.4`，不要裝 `6.4.0`）：`6.4.0` 的 `swift-backtrace` 在出錯時自己也會崩潰，會把真正的錯誤堆疊吃掉。
3. **容器休眠復原後若 `swift build` 在 `[Starting]` 階段立刻報 `Signal 4`（exit code 132）**：根因是跨核心時鐘偏移導致 `swift-build` 的 `ElapsedTimer.elapsedTime()` 觸發 `UInt64` 減法 trap，**不要浪費時間清 `.build` 或換 build system**；改用 `taskset -c 0 swift build ...` 釘單核（或直接推分支交由 CI 編譯）即可避開。

### 6.4 低配容器（`nproc` 不到 4）又沒有 `.build` 快取：不論改哪一層都不冷編（2026-12-01，PR `#2991`、`#2993` 經驗）

4 核以上的容器不適用這一節，照第 6.1 節。

- **判斷基準看 `.build` 快取，不只看有沒有改 `GameCore`**：即使只改純 `GamePresentation` 功能／單元測試（如 PR `#2993`）或翻譯檔（`Sources/GamePresentation/Translations/`），只要容器內**沒有現成的 `.build` 快取**，執行 `swift build --build-tests` 或 `swift test --filter ...` 仍會被迫從零冷編開了 `-O` 的 `GameCore` 與 `GameCoreTests`（決策 544），在 2 核雲端容器上直接撞 600 秒指令逾時、浪費數十分鐘與額度（PR `#2993` 在 2 核雲端耗費 34 分鐘仍未編完測試，推上 GitHub Actions 後 `Swift 6.4 (Linux) build` 僅 8 分鐘即綠燈）。
- **低配（`nproc` 不到 4）又沒有 `.build` 快取時的正確做法**：
  1. 跑對應的 Python 靜態／資料檢查（例如翻譯單跑 `extract.py --coverage`、`batches.py`、`table.py` 分檔與佔位符檢查；功能單附更新摘要時跑 `python3 -I tools/whats-new/next.py` 驗雙語格式與中文 ≤ 60 字；文件／設定單跑 `doc_numbers.py --check`）。
  2. 若改到 `.swift` 檔且容器已有 Swift，只跑秒級的 `swiftc -parse <modified .swift>` 驗語法，**不為了冷編譯去裝 Swift 或跑 `swift build --build-tests`／`swift test`**。
  3. **Linux 跨層功能單免碰 XcodeGen**：新邏輯獨立開檔在 `Sources/GamePresentation/`（SwiftPM 自動收錄），新增 SwiftUI 視圖放進既有的 `RailwayGameApp/Views/*.swift`，避免在 `RailwayGameApp/` 下新建 `.swift` 檔而需重跑 XcodeGen 更新 `RailwayGame.xcodeproj`。
  4. 直接 commit、push 開 PR（附 3 行交接卡），把 Swift 編譯與單元測試交給已有 `main` `.build` 快取（決策 545）的 GitHub Actions CI 或本機 Mac；PR 內誠實標註 `UNVERIFIED`（交由 CI／Mac 驗證）。
- **看到 `exit -1` 先對 600 秒逾時，不要誤判 OOM 重跑**：在 2 核容器上 `swift build --build-tests` 跑滿 600 秒會收到 `exit -1`，且未完成連結的模組會被 SwiftPM／llbuild 回滾；不要加 `-j 2` 重跑同一條大指令，應直接中止交由 CI。若在允許冷編且無快取的環境下非編不可，改分目標依序執行 `--target GameCore` → `--target GamePresentation` → `--target GamePresentationTests` → `--target GamePresentationStandaloneTests`，才能分段把 `.build` 快取寫入磁碟。
- **派單 prompt 同步原則**：派給低配（`nproc` 不到 4）且沒有 `.build` 快取之雲端容器的單（不論純資料、翻譯、UI 調整或純 `GamePresentation` 功能單），驗收步驟改寫「跑 Python 工具檢查／`swiftc -parse` 後直接開 PR 交 CI」，不要在 prompt 裡硬性要求本機跑 `swift build --build-tests` 或 `swift test --filter ...`。
