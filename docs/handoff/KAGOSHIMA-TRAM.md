# KAGOSHIMA-TRAM 交接（決策 1119）

2026-12-02／03，雲端工作串「上架鹿兒島市電」。鹿兒島市電 1、2 系統上架，一起賣；細節在 `docs/decisions/1119.md`。

## 做完的

- 地圖包：`kagoshimatram`（1、2 系統），營運者各電停的真時刻表，標準軌，路面電車。
- 收購：1 先鋪、2 從高見馬場到郡元（郡元縮 200 m）；機廠是 2 的交通局車庫（接點中洲通南 130 m、場東移 140 m）與 1 的谷山車庫（遊戲自己的）。
- 新局規則（簡單＋管制）：兩天 0 死結；第二天 598 班沒發 6 班：1 晚上回谷山的空車 5 班找不到車（車已經先回庫），2 的 06:42 中洲通出庫班 1 班。體檢額度在 `CheckupBudgets/Fukuoka.swift`。

## 沒做完的（第一個就是 bug）

**KAGOSHIMA-REALISTIC**：寫實規則下 1 系統傍晚在鹿兒島站前（3 股）前排隊、死結。原因是表上的 1 系統平日 08 時起在鹿兒島站前整天多出 8–9 輛
（真的是到站後改跑 2 系統或空車回庫），遊戲照先到先開讓它們等後面的班。數字在決策 1119 §4。可以試的：

1. 工具在早上尖峰後就排空車回谷山（`extract_branch_runs.balanced` 的 `prompt` 只在當天最後一班後排）；谷山是端點過去的機廠，遊戲會照表跑這些空車。
2. 2 系統照真的直通到鹿兒島站前（決策 1067 的 `through`、`leavesAt`），兩條線在鹿兒島站前一起折返。

先量（兩種規則各兩天）：

```sh
swift build --build-tests -Xswiftc -warnings-as-errors
DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=kagoshima DEPOT_RETURN_STUCK_MIN=3 DEPOT_RETURN_EPISODES=1 \
  swift test --skip-build --filter DepotReturnReportTests/testKagoshimaTram
# 簡單＋管制
DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=kagoshima DEPOT_RETURN_SIMPLE=1 DEPOT_RETURN_CONTROLLED=1 \
  swift test --skip-build --filter DepotReturnReportTests/testKagoshimaTram
```

改時刻表後重排：

```sh
python3 -I tools/fukuoka-map/build_kagoshima_tram.py times /tmp/fk/kgs tools/fukuoka-map/kagoshima-tram
python3 -I tools/fukuoka-map/build_kyushu_shinkansen.py merge tools/fukuoka-map/kagoshima-tram RailwayGameApp/Resources/MapPacks/fukuoka
python3 -I tools/fukuoka-map/extract_fukuoka_runs.py RailwayGameApp/Resources/MapPacks/fukuoka
```

（`/tmp/fk/kgs` 是營運者時刻表頁的快取，沒有就先跑 `build_kagoshima_tram.py fetch /tmp/fk/kgs`。）

車：鹿兒島電車的模型在 #3048（決策 1116，`Map3DKagoshimaTram`），兩張都合了以後把 `Map3DRealTrains` 的 `kagoshimatram` 從熊本替身換成它（小單）。

其他後續（草皮軌道、郡元照真的接、連絡線、車庫照真的）的分數在 assets-2 `docs/priorities/KAGOSHIMA-TRAM.md`。
