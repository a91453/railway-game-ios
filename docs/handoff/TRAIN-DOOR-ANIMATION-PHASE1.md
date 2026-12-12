## 做了什麼

- TRAIN-DOOR-ANIMATION-PHASE1（Codex，`codex/train-door-animation-phase1`）完成[決策 1325](../decisions/1325.md)。13 款車型的 57 個近景模型依停站時間和月台側開關客室門。GameCore、存檔 129、golden schema 78、模型與燈組鎖檔不變。
- VERIFIED（Linux，Swift 6.4.3）建置含測試並將警告視為錯誤。首輪相關測試 91 項通過。九州 800 系修正為單扇門，與 700T、N700ST 採內收動畫。調整後重跑車門 7 項、燈組 7 項、模型鎖檔 5 項，全部通過。12 檔 Swift 語法與文件數字檢查通過。
- UNVERIFIED（車門機構與 Apple 平台）內收為外觀推定，待開門影片或機構資料確認。800 系後門受 0.72 m 行程限制，全開時仍會露出部分門窗。下一步查看 GitHub Actions 的 iOS 建置，在實機檢查日夜、俯視與低角度門縫、減少動態效果及多車同站幀率。
