# KYOTO-MUSEUM-MIZUKI-TSUNO：京都鐵道博物館、水城跡、都農神社接入 3D 地圖（決策 2328）

## 進度

- 做到哪：三座的網格、登記、地面、鎖檔、測試、三語小卡、決策檔與總覽圖都在同一個 Draft PR，沒有做到一半的程式。
- 已驗證什麼：零警告編譯、新測試類別與相關類別、共面檢查與三支文件檢查，清單與數字在 PR 與 `docs/decisions/2328.md` §10。
- 下一步的第一個指令：看這個 PR 的 CI；有紅就先讀那一項的紀錄，只重跑失敗的項目。

## 還留下什麼

- CI 全綠以後，由接手的 session 向總控回報完單，再由總控審查與合併。私有素材庫有一張配對的 Draft PR（模型清單狀態與三份經驗），在這個 PR 之後合。
- iPhone 與 Android 實機的畫面與幀數沒有看過（UNVERIFIED）。
- 要重新產生網格：用 `tools/landmarks/glb_to_swift.py`，博物館要加 `--centre`，登記點的經緯度已經跟著補償（決策檔寫了數字）；格角高度與 `terraces` 直接寫在登記檔裡。
- `Map3DSurveyedGround.paths` 是新欄位：OpenStreetMap 把都農神社的參道標成服務道路，範圍內的服務道路不畫。

存檔版本、golden schema、`GameCore` 與 `Android/` 都沒有動。上下文壓縮次數：2，所以這個 session 不再接新工作。
