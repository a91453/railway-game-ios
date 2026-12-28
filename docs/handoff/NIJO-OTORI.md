# NIJO-OTORI：京都二條城與堺市大鳥大社接入關西 3D 地圖（決策 2324）

## 進度

- 做到哪：兩座的網格、登記、地面、鎖檔、測試、三語小卡、決策檔與總覽圖都在同一個 Draft PR，沒有做到一半的程式。
- 已驗證什麼：零警告編譯、新測試類別與相關類別、共面檢查與三支文件檢查，清單與數字在 PR 與 `docs/decisions/2324.md` §10。
- 下一步的第一個指令：看這個 PR 的 CI；有紅就先讀那一項的紀錄，只重跑失敗的項目。

## 還留下什麼

- 總控審查與合併。私有素材庫有一張配對的 Draft PR（模型清單狀態與兩份經驗），要一起合。
- iPhone 與 Android 實機的畫面與幀數沒有看過（UNVERIFIED）。
- 要重新產生網格或登記檔：網格用 `tools/landmarks/glb_to_swift.py`，二條城的參數是 `--turn -2.862405226111748 --raise 4 --centre`，大鳥大社是 `--turn 0 --raise 2`；格角高度與 `terraces` 直接寫在兩支登記檔裡。
- 如果另一張地標 PR 先合，`Map3DLandmarkRegistryList.swift` 的結尾會衝突，兩邊的行都留下就好。

存檔版本、golden schema、`GameCore` 與 `Android/` 都沒有動。上下文壓縮次數：2，所以這個 session 不再接新工作。
