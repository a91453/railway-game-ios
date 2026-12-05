# SANYO-KAGOSHIMA-DAWN-DEADLOCK：鹿兒島中央清晨兩列直通車的死結（決策 1163）

## 進度

- 做完：九州＋山陽新幹線寫實、管制開，第 1 天 06:00 的死結（6 分）修掉，兩天都是 0；誤點 9 → 8/205。成因與規則在決策 1163。
- 預算 `fukuoka kyushushinkansen:KS+sanyoshinkansen:SY realistic` 收緊成 1／7／5／+4。

## 還留下什麼

1. **小倉 11:01 南下直通車每天沒發**（`SHINKANSEN-THROUGH-KAGOSHIMA.md` 第 5 項；18:01、20:41 現在有發）。成因和清晨不同，沒有在這張修。重現（Mac 本機約 5–35 分，看機器忙不忙）：

   ```sh
   swift build --build-tests
   # 先存第 1 天 10:00 的世界，之後每次只要 20 秒
   DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=sanyo DEPOT_RETURN_SAVE=/tmp/d1-1000.json DEPOT_RETURN_SAVE_AT=122400 DEPOT_RETURN_UNTIL=122460 \
     swift test --skip-build --filter DepotReturnReportTests/testSanyoShinkansen
   DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=sanyo DEPOT_RETURN_FROM=/tmp/d1-1000.json DEPOT_RETURN_DAY=1 DEPOT_RETURN_UNTIL=124500 \
     DEPOT_RETURN_WATCH=123900-124500 DEPOT_RETURN_WATCH_AT=小倉 \
     swift test --skip-build --filter DepotReturnReportTests/testSanyoShinkansen
   ```

   看到的（第 1 天）：
   - 10:09 直通車列車 5 到小倉，停進直通車第一順位的待避線（`edge 2050`），等 11:01 的班；小倉另一條待避線空著。
   - 10:21 列車 3 從博多開往小倉（10:38 到，要接 10:45 的班），路排進同一條待避線；10:32 起 `waits for 列車 5`。
   - 10:33 列車 5 被當成擋路（決策 297），空車回 165 km 外的熊本綜合車輛所；決策 1125 的例外不成立，因為有行駛中的車終點就在它那一股。11:01 沒有車。
   
   要修的地方（推測，沒有試）：有月台清單（決策 740）的出發，清單上第一個月台站著「不會在它到站前離開的閒置車」時改排下一個；現在閉塞下把它當成跟得上的前車。這是 GameCore 的月台選擇，香港、機捷也用月台清單，改了要量 `depot-work` skill 第 6 節的格子。修好後把 `ShinkansenThroughRunsTests` 的「最多少 3 班」與這格預算的未發 1 一起收緊。

2. 兩座機廠 15 股收 20 組車（九州新幹線 13、直通 7）：每晚 5 組停在月台，小倉的 2 組直通車每晚回熊本機廠再出來。加股數量過更差（決策 1163 §3），要動得先處理九州新幹線多出的 2 組備用車（`SHINKANSEN-THROUGH-KAGOSHIMA.md` 第 4 項）或讓小倉的車留在小倉過夜。

3. 評分：1、2 兩項請規劃串寫進 assets-2 `docs/priorities/`（這張工作單對 assets-2 只讀）。
