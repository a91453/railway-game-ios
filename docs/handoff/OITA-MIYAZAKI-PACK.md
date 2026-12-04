# OITA-MIYAZAKI-PACK：日本地圖加大分、宮崎（決策 1128）

## 進度

- 做完：第七、八個縣包 `fukuoka-oita`、`fukuoka-miyazaki`（範圍不動，只重切圖磚）、大分與宮崎開局、大分（OIT）與宮崎（KMI）機場、jp129–jp148 二十個景點（決策 1128）。
- 驗證：見 PR 的 VERIFIED／UNVERIFIED 一節。

## 工單

- 作者 2026-12-04「啊要做九州最後2線了沒」「好目標161」；計畫在 `railway-assets-private-2` `docs/priorities/OITA-MIYAZAKI-PACK.md`。
- 分支 `claude/project-thread-re0frb`；存檔版本、golden schema、GameCore 不動。

## 還留下什麼

1. **發版**：`mappack-fukuoka-oita`、`mappack-fukuoka-miyazaki` 是新的 asset pack，下次發版要在 App Store Connect 審；福岡、熊本、鹿兒島、山口四包的圖磚少了一部分，要重新上傳（佐賀、長崎沒變）。
2. **地標模型**：別府塔、宇佐神宮上宮、舊豐後森機關庫與轉車台、宮崎縣廳本館、青島神社與鬼之洗濯板、高千穗鐵橋，照 DISPATCH-CHECKLIST 查核後派工作室，交件後另開決策接回。
3. **車輛**：883 系、815／817 系、キハ220／200、キハ185、キハ125 海幸山幸、713 系，先查核（`tools/model_status.py --find`，Mac 加 `--catalog`）再派。
4. **兩縣的線**：作者 12-03 說九州先不做在來線；日豐本線、久大本線、豐肥本線、日南線、吉都線、宮崎空港線的資料在研究檔 `duet-ultra-1129/results/OITA-MIYAZAKI-LINES-2026-12.md`，等作者決定九州在來線再上架。
