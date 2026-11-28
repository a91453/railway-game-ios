# FOLLOW-FPS-154：154 在 3D 跟熊本市電很卡

- 派工：規劃4 工作串「154 跟車卡頓」，branch `claude/project-thread-xkb5k3`，決策 1048、1049。
- 存檔版本、golden schema、GameCore、fixture：不動。

## 做了什麼

- 主因：`Map3DModelPack.index(of:)` 每節車每格逐一比對模型名字，主執行緒 15–25%（iPhone 17 Pro 上兩段 Time Profiler）。改成名字表（決策 1048）。
- `Map3DMetalView.heldBytes` 不再每格複製三次全部場景格子。
- 新測試 `Map3DModelPackIndexTests`；`Map3DCockpitCostReportTests` 多 `COCKPIT_REPLAY=1`（先重播指令紀錄再量）與離開主執行緒的 tick 計時。

## 還留下的

1. **實機沒量**（UNVERIFIED）：下一版在同一份存檔（作者 154 的指令紀錄）跟熊本市電、停在熊本站前，再錄一次 Time Profiler，看 `index(of:)` 是否消失、主執行緒忙碌率掉多少。
2. **SwiftUI 那一半**（熊本站前主執行緒 55%，沒有 App 程式碼在上面）：被 3D 地圖蓋住的 2D 畫面占 App 這邊 body 時間約六成，已在決策 1049 處理：3D 地圖開著時 `GameSession.world` 只通知讀 `GameSession.map3DWorld` 的 View，2D 在 3D 關上時通知一次。**之後在 3D 地圖上加的 View 要讀 `session.map3DWorld`，不要讀 `session.world`**（讀 `world` 的在 3D 開著時不會更新）；3D 地圖上和 2D 共用的 View（像 `SpeedControl`）用環境值 `onMap3D` 切換。3D 地圖自己的按鈕列、跟車列、列車標籤還是每 tick 更新，沒動（評分在 assets-2 `docs/priorities/FOLLOW-FPS-SWIFTUI.md`）；實機省多少 UNVERIFIED。
3. **`Map3DMetalView.draw` 的 `visible.append(chunks[index])`**：每格把看得到的格子整個複製一份（加釋放約主執行緒 4%）。改成存索引要動 draw 的後半段，這次沒做。

## 3D 效能門檻（FOLLOW-FPS-GATE）

作者問「之後動到 3D 要不要設門檻」：設，分兩層。

1. **每個 PR 自動跑（Linux，約 20 秒，大半是第一次載入模型包，同一片裡其他 3D 測試也要載）**：`Map3DFollowCostGateTests`。
   - 找模型用名字表：同一次跑裡和逐一比對比，至少快 4 倍（2026-11-28 量到 100 倍以上）。
   - 擠滿車的車站（48 列 × 6 節，每節都畫模型）一格的列車：不超過同一格只畫方塊的 2.5 倍（現在 0.7 倍；把 154 的逐一比對放回去是 5.5 倍，會紅），中位數也在 60 ms 內。
   - 用「和同一台機器上的方塊比」而不是只看毫秒，CI 機器快慢不同也不會亂紅。
   - 改到 `Map3DTrains`、`Map3DModelPack`、`Map3DScene`、`TrainMotion` 的 PR 會選到它（決策 1012 依名字挑測試）。
2. **發版前在 iPhone 上看（手動，約 5 分鐘）**：Linux 量不到 SwiftUI 排版與每秒幾格。發版前用作者的九州存檔（熊本市電 31 列）：
   - 3D 跟熊本市電 10×，停在熊本站前 1 分鐘，畫面不明顯卡。
   - 想確認數字時，照下面「在 iPhone 上錄 Time Profiler」錄 60 秒：主執行緒忙碌率、`Map3DModelPack.index(of:)` 不在前幾名、被蓋住的 2D（`MapView`、`HUDView`）的 body 不再每 tick 出現。

## 在 iPhone 上錄 Time Profiler（這次的做法）

作者的 iPhone 用線接 Mac、解鎖，Remote Control 在 Mac 上跑：

```sh
xcrun xctrace list devices                                   # 找 iPhone 的 UDID
xcrun xctrace record --template 'Time Profiler' --device <UDID> --all-processes \
  --time-limit 60s --output ~/Desktop/follow-154-b.trace
xcrun xctrace export --input ~/Desktop/follow-154-b.trace --toc > toc.xml
xcrun xctrace export --input ~/Desktop/follow-154-b.trace \
  --xpath '/trace-toc/run[@number="1"]/data/table[@schema="time-profile"]' > profile.xml
```

TestFlight 的版本沒有符號：用本機同一版封存（`~/Library/Developer/Xcode/Archives/…/dSYMs/RailwayGame.app.dSYM`）以 `atos` 或 `symbols` 對位址。作者開始玩到想錄的地方再說「錄」，錄完就能拔線。
