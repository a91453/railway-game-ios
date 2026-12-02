# NAGASAKI-TRAM（長崎路面電車上架）

## 做了什麼

- 派工：158 規劃串排定，收進 158（原本排 159）；雲端工作串「加入長崎路面電車」，分支 `claude/project-thread-hzqalg`；決策 1102；存檔版本、golden schema 不動。
- 長崎電氣軌道 1、3 號系統在日本地圖一起賣（1 先鋪，3 從長崎站前），機廠用浦上（14 股）與螢茶屋（10 股），標準軌、40 km/h、架空線；時刻表是照首末班與班距排的估計值；車用熊本的低地板車當替身。
- 5 號系統的資料（`nagasakitram:5`、`5 after 3`）在包裡、畫在地圖上，但不賣：它中途走 1 的軌道、在平面穿過 1，遊戲的收購還鋪不出來（決策 1102 §2）。
- 本機（雲端 Linux，Swift 6.4.3）驗證過的測試與一天體檢的數字在決策 1102 §4；iOS 與整個 tier 交給 CI。

## 還留下什麼

- 這個工作串壓縮兩次後停止，下面的事都沒開工，分數在 assets-2 `docs/priorities/NAGASAKI-TRAM.md`：
  - NAGASAKI-ROUTE-5（2.30）：收購時能在路線中途接上別的線的軌道、共軌一段再分出去、在平面穿過別的線。做完把 `nagasakitram:5`（after 3）加回 `OverseasMaps.overseasLines`、`RealBranchLine.japaneseNames` 的 `nagasakitram|5`，`NagasakiTramTests`、`RealLineBundleTests`、`FukuokaRailwaysTests` 的清單跟著改。試過的路（自己鋪會改立體交叉、8 m 高低差爬不上；放寬坡度到 3.8 % 也不行）寫在決策 1102 §2，別再走一次。
  - 工作室的 3000／5000／6000 形模型（3.30）、真的時刻表、5 從螢茶屋直通、4 號系統復駛、昭和町通單向不停、浦上車庫照真的引線。
