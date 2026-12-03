# YILAN-TRAIN-TYPES 交接（2026-12-04，Mac 本機 session）

決策 1127：宜蘭線對號列車照台鐵車種畫，車跟著它跑的那一班換車種；時刻表與 GameCore 不動。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| 對號車固定車隊 | 同一列車跑區間車是 EMU800、接到普悠瑪的班就畫成普悠瑪 | GameCore 的班次要能指定車隊（動存檔與派車），或把對號車拆成另一條線；兩條路都要重量宜蘭線整日檢查 |
| 節數 | 全部 8 節（月台 144 m） | EMU3000 12 節、推拉式 14 節要更長的月台 |
| 名稱 | 車庫與列車清單仍寫「EMU500／800／900 區間車」 | `RealLineStock.lineName(ofSet:in:)` 與 `RollingStockCatalog` |
| 176 次 | 時刻表資料是推拉式，不在 assets-2 #928 的編組表 | 下次更新編組表時補 |
| 3D 畫面 | 本機沒看 | 發版後在裝置上看宜蘭線 |

評分檔（`docs/priorities/`）沒有寫：這個 session 對 `railway-assets-private-2` 只能讀，請規劃 session 代寫。

## 更新資料

```sh
python3 -I tools/real-timetables/extract_yilan_runs.py \
    ../railway-reference-private/Railway/rail-reference/regions/taiwan/source/data/tra_schedule_dense.json \
    RailwayGameApp/Resources/RealRailways/tra.json \
    RailwayGameApp/Resources/RealRailways/tra_branch_runs.json \
    Sources/GamePresentation/YilanLineExpressRunsTable.swift
```
