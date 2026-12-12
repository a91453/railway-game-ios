## 做了什麼

- TRAIN-DOOR-ANIMATION-PHASE1（Codex，`codex/train-door-animation-phase1`）完成[決策 1325](../decisions/1325.md)。13 款車型的 57 個近景模型依停站時間和月台側開關客室門。GameCore、存檔 129、golden schema 78、模型與燈組鎖檔不變。
- VERIFIED（Linux，Swift 6.4.3）建置含測試並將警告視為錯誤。相關測試 91 項通過，含車門 5 項與模型鎖檔 5 項。12 檔 Swift 語法與文件數字檢查通過。
- UNVERIFIED（Apple 平台）下一步查看 GitHub Actions 的 iOS 建置，在實機檢查日夜、俯視與低角度門縫、減少動態效果及多車同站幀率。
