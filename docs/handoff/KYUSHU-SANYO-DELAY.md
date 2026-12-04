# KYUSHU-SANYO-DELAY 交接（2026-12-04，Mac 本機 session）

決策 1125：九州＋山陽新幹線寫實整日 1／20／8／+3 → 0／10／3／+3（未發／誤點／出庫誤點／尖峰）。三條 GameCore 規則與量測在 `docs/decisions/1125.md`。

## 還留下什麼

| 項目 | 現況 | 下一步 |
| --- | --- | --- |
| 九州＋山陽還有 10 班誤點 | 九州新幹線 6 班、直通車 4 班（決策 1125 §8） | 逐分看 `DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=sanyo`；直通車那 4 班是熊本那一股有九州新幹線的車要進 |
| `fukuoka kyushushinkansen:KS realistic` 單買 0／11／1／+1 | 併入決策 1120 之後才出現（之前 0／0／0／+0），`main` 上是 0／17／6／+3 | 查是哪一張讓它變差 |
| `testSanyoShinkansen`、`testFukuokaShinkansen` 不在每晚的檢查 | 預算過期沒人看到 | 管 CI 的 session 決定要不要加進 `timetable-checkup` |
| 直通車延到鹿兒島中央（SHINKANSEN-THROUGH-KAGOSHIMA） | 別的 session 在做 | 合併後 `KS+SY` 的預算要重量 |

評分檔（`docs/priorities/`）沒有寫：這個 session 對 `railway-assets-private-2` 只能讀，請規劃 session 代寫。

## 怎麼量

```sh
TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_RULES=realistic TIMETABLE_CHECKUP_RUNS=1 \
  swift test --filter TimetableCheckupAllBoughtTests/testSanyoShinkansen
```

Mac 上一次只跑一個世界：同時跑三個會把記憶體吃滿。
