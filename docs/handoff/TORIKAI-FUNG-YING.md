# TORIKAI-FUNG-YING：鳥飼新幹線基地、蓬瀛仙館接入 3D 地圖（決策 2332）

## 進度

- 做到哪：兩座的網格、登記、地面、鎖檔、測試、三語小卡、香港資料來源文字、決策檔與總覽圖都在同一個 Draft PR，沒有做到一半的程式。
- 已驗證什麼：零警告編譯、新測試類別與相關類別、共面檢查與三支文件檢查，清單與數字在 PR 與 `docs/decisions/2332.md` §9。
- 下一步的第一個指令：看這個 PR 的 CI；有紅就先讀那一項的紀錄，只重跑失敗的項目。

## 還留下什麼

- CI 全綠以後，由接手的 session 向總控回報完單，再由總控審查與合併。私有素材庫有一張配對的 Draft PR（模型清單狀態與兩份經驗），在這個 PR 之後合。
- iPhone 與 Android 實機的畫面與幀數沒有看過（UNVERIFIED）。
- 鳥飼的 `body` 靠正線那一側內縮 3 m，是總控 2026-12-28 的裁決：不縮的話，買東海道新幹線以後整座消失。以後若改正線的位置，重跑 `Map3DDecision2332LandmarksTests` 的 `testTheTrainsClearTheWorkshops` 與 `testBesideTheirLines`。
- 要重新產生網格：用 `tools/landmarks/glb_to_swift.py`，蓬瀛仙館要加 `--centre`，登記點的經緯度與 `terraces` 已經跟著補償（決策檔寫了數字）。

存檔版本、golden schema 與 `GameCore` 都沒有動；`Android/` 只改了香港資料來源的一句文字。上下文壓縮次數：1，所以這個 session 不再接新工作。
