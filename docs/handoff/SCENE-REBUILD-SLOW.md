# SCENE-REBUILD-SLOW：155 跟車 fps 與系統報告（交接）

2026-11-30，雲端工作串「提高熊本跟車時的 fps」，分支 `claude/project-thread-i62hp8`。前一份：`docs/handoff/FOLLOW-FPS-154.md`。

## 做完的（決策 1062、1063，同一張 PR）

- 作者截圖的 33 fps 是低耗電模式把 GPU 降速（GPU 一格 39.9 ms；關掉後同畫面 8.5–11.9 ms、60 fps）。三角形沒有超量：面板的 1,000,000 只是會動的東西的預算，場景另有 2,400,000。
- 高畫質在低耗電模式下跟不上才降階，關掉立刻回到最滿；效能面板寫出兩個預算並標 `low power`。
- 列車模型頂點檔留在快取，不再每次啟動寫 290 MB（系統報「寫入儲存空間 1074 MB」的來源）。
- 場景建造每一步多記實際運算秒數，回報會標出「其餘在等」的步驟。

## 沒做完的

1. **centre lines 249.99 秒（一次 3D 重蓋 263 秒、沒顯示）沒有定論。** 同一局其他幾次是 2.5–4.9 秒。兩個假說：(a) 那段時間 App 在背景或螢幕關著，`ContinuousClock` 照算；(b) 和玩家買第三條線（那次建造結束後兩分鐘內，軌道 1221 → 1502 段）搶處理器，加上低耗電模式。156 起回報那行會寫出實際運算秒數：再出現一次，「其餘在等」就是 (a) 或 (b)，沒有這幾個字就是 `Map3DRealGround.addRoads` 的 `centreLines`／`laneLines`／`addStrip` 真的慢，從那裡查。雲端 Linux 重現不了（除錯建置慢約十倍，也沒有背景）。
2. **串流街區時算路床很吃 CPU（系統報 CPU 90 s／154 s）。** 堆疊：`Map3DChunkStreamer.step` → `Map3DScene.chunks`（`Map3DSceneFraming.swift`）→ `Map3DScene.init` → `addBaseMap` → `roadBed(of:)`（`Map3DRoadBed.swift`）→ `bedLevel` → `splits`。每一塊街區都把附近道路每 `step` 公尺取一點、每點橫切一次地面格線。可以量的方向：一塊街區路床占建造幾成（`Map3DSceneBuildTimeReportTests` 的步驟表）、相鄰街區能不能共用同一條路的樣本、`splits` 每次配置陣列能不能省。還沒評分，接手的人量完再寫 `docs/priorities/`。
3. 實機上低耗電模式降到哪一階、有幾格，以及第二次啟動不再寫檔：都要 iPhone，UNVERIFIED。

## 怎麼解 iPhone 系統報告的堆疊

作者把「設定 › 隱私權 › 分析」的 `.ips` 或問題回報給過來後，在作者的 Mac 用該版封存的 dSYM（`~/RailwayTestFlight/<版號>/RailwayGame.xcarchive/dSYMs/RailwayGame.app.dSYM`）跑 `atos -o <dSYM 裡的 DWARF 檔> -arch arm64 -l <載入位址> <位址…>`。155 的 dSYM UUID 開頭是 080E26C3。
