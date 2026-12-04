# FUKUOKA-PLAIN-LATE-40（2026-12-04）

HEALTH-160 工作單 5 第 1 件，Mac 本機 session。規則與量到的數字在 [決策 1129](../decisions/1129.md)。

## 做完的

- 福岡地鐵空港線＋箱崎線、三線一起的簡化格，每晚體檢誤點 23、25 班 → 0 班（決策 1129：進站號誌的距離照區間長度算）。`CheckupBudgets/Fukuoka.swift` 三格收緊。香港南港島綫簡化格誤點 80 → 68，上限也收到 68。

## 沒做完的

1. **七隈線擬實第二天誤點 40／1,160（FUKUOKA-NANAKUMA-LATE）**。工作單寫的「擬實第二天 30 → 40」這張沒有動（決策 1129 只套簡化；兩種都套的第一版量到 38）：誤點全在七隈線，空港線、箱崎線是 0。集中在尖峰剛結束的 09:23–10:47 與 18:50–20:47，每 3–5 分鐘一班，像是尖峰的車在橋本收進橋本車輛基地時擋到進站的車。和決策 1129 修的不是同一個成因（閉塞區間開；橋本一端決策 890 量過）。
   - 重現：`DEPOT_RETURN_REPORT=1 DEPOT_RETURN_LATE=1 DEPOT_RETURN_ONLY=fukuoka swift test --skip-build --filter DepotReturnReportTests/testFukuoka`（約 5 分鐘），看 `late day 1 …` 各行。
   - 先量再改：把世界鋪在 `pack.json` 的 `older[3]` 上跑同一份報告，看 30 是不是也只是那個比例下的運氣（空港線那格就是，決策 1129 §1）；是的話要找的是橋本的容量，不是 #3052。
   - 還沒評分；請規劃串排進優先表（這個 session 不能寫私有庫）。
2. **熊本市電簡化格在 `main` 上是誤點 31、出庫誤點 8**，上限 30／7：和決策 1129 無關（改前改後一樣），是同一張工作單第 2 件 KUMAMOTO-CTL-DEADLOCK-DAY0 的範圍。

3. **進站號誌的新算法沒有套到擬實**：兩種都套時香港南港島綫擬實誤點 11 → 23、東涌綫擬實 4 → 3（決策 1129 §4）。南港島綫為什麼變差沒有查（可能是海怡半島一端的短區間）；查清楚後擬實也可以套。

## 給下一個人

- 福岡這幾格對鋪法的比例很敏感：改規則時不要只看一個數字，把地圖乘 0.998–1.005 幾個比例各跑一次（暫時在 `RealWorldFrame.worldPosition` 乘一個係數即可，不要提交）。
- Mac 上一次跑多個體檢：直接 `xcrun xctest -XCTest GamePresentationTests.<Class>/<method> .build/out/Products/Debug/GamePresentationTests.xctest`，不經 `swift test`（它會排 SwiftPM 的鎖）。
