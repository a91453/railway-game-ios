# BEITUN-MAIN-STATION-RETURN 臺中捷運北屯總站接回遊戲

派工簡報 #329，決策 2298，PR #4378，分支 `claude/project-thread-uvnu3l`。存檔（131）、golden schema（79）與 `GameCore` 都不動。實作串已經壓縮兩次，不接新工作，只把這張 PR 的 CI 顧到綠。

## 進度

- 做到哪：模型、資料更正、線端規則、機廠引線走法都做完；兩張 Draft PR（遊戲 #4378 與素材庫配對 PR）已開。
- 已驗證：見 `docs/decisions/2298.md` §3 與 §7。
- 下一步：等 #4378 的 CI 全綠，由總控審查合併。

## 還留下什麼

- **基隆不能單買**（改前就是這樣）。要賣，`RealStationPurchase.swift` 的 `secondTrack` 得能把第二股道鋪在內側（靠真實月台那側），再從 `terminalsNotSoldAlone` 拿掉它。香港中環要先弄清楚 OpenStreetMap 哪一組月台是它的。
- 已經買了綠線的存檔不會重鋪，車站仍在高處。
- 示範的綠線從舊社開始，不鋪北屯總站。
- `extract_structures.py`、`extract_tracks.py` 沒有整支重跑；下次重抽時確認 `osm_corrections.py` 有套用。

## UNVERIFIED

iPhone 與 Android 實機畫面、幀數。
