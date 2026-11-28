# FOLLOW-FPS-154：154 在 3D 跟熊本市電很卡

- 派工：規劃4 工作串「154 跟車卡頓」，branch `claude/project-thread-xkb5k3`，決策 1048。
- 存檔版本、golden schema、GameCore、fixture：不動。

## 做了什麼

- 主因：`Map3DModelPack.index(of:)` 每節車每格逐一比對模型名字，主執行緒 15–25%（iPhone 17 Pro 上兩段 Time Profiler）。改成名字表（決策 1048）。
- `Map3DMetalView.heldBytes` 不再每格複製三次全部場景格子。
- 新測試 `Map3DModelPackIndexTests`；`Map3DCockpitCostReportTests` 多 `COCKPIT_REPLAY=1`（先重播指令紀錄再量）與離開主執行緒的 tick 計時。

## 還留下的

1. **實機沒量**（UNVERIFIED）：下一版在同一份存檔（作者 154 的指令紀錄）跟熊本市電、停在熊本站前，再錄一次 Time Profiler，看 `index(of:)` 是否消失、主執行緒忙碌率掉多少。
2. **SwiftUI 那一半**（熊本站前主執行緒 55%，沒有 App 程式碼在上面）：世界每變一次，3D 地圖上的按鈕與跟車列、以及被 3D 地圖蓋住的整個 2D 畫面（`MapView.timedBody`、`HUDView`、`InspectorView`、`StationMasterCorner`、`HUDTime`、`ContentView.gameLayout`）都重新排版。沒有單一個貴的 body。可能的方向：3D 地圖開著時 2D 畫面不讀 `session.world`（像決策 367 的 `screenFacts` 一樣讀變了才變的摘要），或把 3D 上的列車標籤（每格位置會變）移出主畫面樹。評分在 assets-2 `docs/priorities/FOLLOW-FPS-SWIFTUI.md`。
3. **`Map3DMetalView.draw` 的 `visible.append(chunks[index])`**：每格把看得到的格子整個複製一份（加釋放約主執行緒 4%）。改成存索引要動 draw 的後半段，這次沒做。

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
