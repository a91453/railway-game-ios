# NMNS-921-RUISUI：科博館、九二一園區、瑞穗標誌接入 3D 地圖（決策 2340）

## 進度

- 做到哪：三座的網格、登記、地面、鎖檔、測試、三語小卡、決策檔與預覽圖都在同一個 Draft PR，沒有做到一半的程式。
- 已驗證什麼：零警告編譯、新測試類別與相關類別、共面檢查與三支文件檢查，清單與數字在 PR 與 `docs/decisions/2340.md`。
- 下一步的第一個指令：看這個 PR 的 CI；有紅就先讀那一項的紀錄，只重跑失敗的項目。

## 還留下什麼

- CI 全綠以後向總控回報完單，再由總控審查與合併。私有素材庫有一張配對的 Draft PR（模型清單狀態與三份經驗），在這個 PR 之後合。
- 瑞穗標誌沒有照原先的規劃整平，理由與三種做法的圖在決策檔第 2 節，等總控看過。若要改成整平，把 `Map3DRuisuiTropicMarker` 登記到 `Map3DLevelledSites.sites`（高度 223.41），再看台 9 線。
- iPhone 與 Android 實機的畫面與幀數沒有看過（UNVERIFIED）。
- 台灣登錄地標的網格離 60 MB 上限剩 5.7 MB，下一批接回以前先量。
- 要重新產生網格：用 `tools/landmarks/glb_to_swift.py`，三座都是 `--turn 0 --centre`，九二一加 `--raise 3`，瑞穗加 `--raise 1.60`。登記點的經緯度與 `terraces` 已經跟著補償。

存檔版本、golden schema、`GameCore` 與 `Android/` 都沒有動。上下文壓縮次數：1，所以這個 session 不再接新工作。
