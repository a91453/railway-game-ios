# KUMAMOTO-CTL-DEADLOCK-DAY0（2026-12-04）

HEALTH-160 工作單 5 第 2 件，Mac 本機 session。規則與數字在 [決策 1145](../decisions/1145.md)。

## 做完的

- 熊本市電簡化＋管制 09:32、09:37 的死結（HEALTH-159 的 KUMAMOTO-CTL-DEADLOCK 與 HEALTH-160 多出來的第 1 天）：兩天都是 0。讓路空車 48 → 22 趟。

## 沒做完的

1. **熊本市電簡化格的時刻表體檢出庫誤點 8，上限 7（KUMAMOTO-DEPOT-LATE-8）**：`TIMETABLE_CHECKUP=1 swift test --skip-build --filter TimetableCheckupAllBoughtTests/testKumamotoTram` 在 `main` 上就紅（誤點 31、出庫誤點 8、+17 分；A 系統出庫 28 班裡 6 班晚、最晚 20.7 分，B 系統 14 班裡 2 班晚），決策 1145 改前改後一樣。和死結不是同一件事；上限沒有放寬。每晚的五個 `timetable-checkup` 工作沒有跑這個測試，所以每晚沒有紅。還沒評分，請規劃串排。
2. 熊本擬實「最多死結 1 列（38 分）」（HEALTH-160 表裡舊的 🔴）沒有動。
