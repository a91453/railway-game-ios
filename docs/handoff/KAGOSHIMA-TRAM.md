# KAGOSHIMA-TRAM 交接（決策 1119）

2026-12-02／03，雲端工作串「上架鹿兒島市電」。鹿兒島市電 1、2 系統上架，一起賣；細節在 `docs/decisions/1119.md`。

## 做完的

- 地圖包：`kagoshimatram`（1、2 系統），營運者各電停的真時刻表，標準軌，路面電車。
- 收購：1 先鋪、2 從高見馬場到郡元（郡元縮 200 m）；機廠是 2 的交通局車庫（接點中洲通南 130 m、場東移 140 m）與 1 的谷山車庫（遊戲自己的）。
- 新局規則（簡單＋管制）：兩天 0 死結；第二天 598 班沒發 6 班：1 晚上回谷山的空車 5 班找不到車（車已經先回庫），2 的 06:42 中洲通出庫班 1 班。體檢額度在 `CheckupBudgets/Fukuoka.swift`。

## 沒做完的（第一個就是 bug）

**KAGOSHIMA-REALISTIC**：1 系統的部分修好了（決策 1119「後來」，2026-12-03）：排班工具把 1 在鹿兒島站前多出來的車一沒用就送回谷山（`extract_metro_runs.BACK_EARLY`）。
第二天沒發：簡單 6 → 1、寫實 12 → 10，1 系統兩種規則都 0 沒發。

**KAGOSHIMA-REALISTIC-2**：修好了（決策 1119「後來」，2026-12-05，依據 Duet 第 16 題研究 assets-2 #1070）：2 系統在高見馬場與晚上在郡元多出來的車，
一沒用就排空車回神田車庫（`BACK_EARLY` 開給 `kagoshimatram:2`，郡元直接回神田），遊戲保留這些空車（`RealBranchLine.keepsRunsAwayFromItsEnds`）。
一天體檢：簡單 1／12／10／+1 → 0／5／3／+1；寫實 10／8／8／+5 → 8／20／6／+0（多算 18 班空車；main 沒發的 7 班清晨乘客班都發了）。

**KAGOSHIMA-DEPOT-LEAD**（bug，還沒做，main 一樣有）：寫實規則下每晚 21:51 遊戲自己排的出庫空車（交通局車庫→中郡，接 22:00 中郡發的班）
進了單線入出庫線後等市立病院前的車；神田上下行月台各站著一輛要回庫的閒車，入出庫線被出庫車占著，21:57 起互卡到清晨 05:43（最多 7 輛），
清晨 2 系統的班因此晚 6–28 分。可以試的：

1. 寫實規則下出庫車要等前面的閉塞空了才進入出庫線（GameCore；先讀 `depot-work` 第 5 節，量機捷三個世界與香港）。
2. 讓 22:00 中郡那班改由郡元站著的車接（工具：郡元的空車先去中郡，再看遊戲會不會照用）。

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

車：做完（決策 1119「後來」）：鹿兒島市電照車號跑 1000／7000／7500 形（`Map3DKagoshimaTram.unit(number:)`）。

其他後續（草皮軌道、郡元照真的接、連絡線、車庫照真的）的分數在 assets-2 `docs/priorities/KAGOSHIMA-TRAM.md`。
