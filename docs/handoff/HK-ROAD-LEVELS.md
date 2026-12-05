# HK-ROAD-LEVELS（決策 1176）

## 進度

- 做了什麼：香港道路的路基照地政總署實測街道高度往上抬（`road_levels.dat`、`StreetLevelGrid`、`bedLevel` 一處），資料來源頁加一筆。雲端串「用港府資料校正香港道路」，分支 `claude/project-thread-n1k2ev`，目標 build 163。存檔、golden、GameCore、行車規則不動。
- 已驗證（Linux 雲端）：`swift build --build-tests -Xswiftc -warnings-as-errors`；`StreetLevelGridTests`、`HongKongRailwaysTests`、`HongKongGroundTests`、`RealRailwaysTests` 過；半山區七個鏡頭前後對照看過。UNVERIFIED：iOS 上的畫面與效能（讀格子每個路基取樣一次經緯度換算）。
- 重做資料：`python3 -I tools/hk-map/build_hk_road_levels.py fetch /tmp/hk/ped`（約 10 分鐘、100 MB），再 `build /tmp/hk/ped`（約 2 分鐘），然後照 `tools/hk-map/README.md` 更新 `pack.json`。

## 還留下什麼

- **路放在實測高度、擋土牆切開地面**（決策 1176「沒選的」第一項）：折角可再降到 0.34 m、縱坡到 16.6%。要新的垂直擋牆路塹與路口處理，是一張獨立的工單；評分在私有庫 `docs/priorities/HK-ROAD-CUTS.md`。
- 巷道（service）大多沒有實測高度（2,400 km），照舊貼地面。
- 平面位置不用修（中位數差 1.0 m）。
