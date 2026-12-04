# TATENO-ZIGZAG：豐肥本線立野改回真實 Z 字折返（交接）

## 進度

- **2026-12-05 做完了**：決策 1161（`docs/decisions/1161.md`），Mac 本機 session，分支 `claude/max-tateno-zigzag`。一般收購在折返處摺疊鋪軌；以下是交出時的紀錄，留著對照。

- 做到哪：只查完、沒動程式。號誌站（決策 1153，#3122）已合，立野改 Z 字可以開工；這串壓縮過一次，把它交出去。
- 已驗證：立野的兩處折返（`tools/fukuoka-map/hohi_line_sources.json` 的 `reversalsLaidAsLoops`）一處正好在立野站（130.964709, 32.877958），另一處是西邊約 925 m 的上部尾端線（130.954809, 32.878219）。
- 下一步的第一個指令：`sed -n 2174,2300p Sources/GamePresentation/RealLineAcquisition.swift`（一般收購的 `offer`，看它在哪裡把整條線當成一條 `path`）。

## 背景

- 派工：途中折返第二步的後半（決策 1149 §7、1153 §6）。認領在 #2878（雲端串「讓列車在號誌站折返倒車」，分支 `claude/project-thread-jizgrj`）。目標 162。
- 存檔、golden 都不動（號誌站已在存檔 122）。決策：寫成決策 1153 的後記，或另登記一個新號。
- 現況（決策 1144）：`tools/fukuoka-map/build_hohi_line.py` 的 `turned_round` 把兩處折返換成半徑 60 m 的迴圈（613 m、506 m），列車不倒車。

## 為什麼不是小改

- 阿里山的 Z 字是 `RealLineZigzag.swift` 的 `zigzagOffer` 鋪的，它是給阿里山寫死的：輕軌站型（`RealLineLayout.lightRail`）、全線山岳軌道、`.automatic` 結構、每站最多一條待避線、不蓋機廠、不接已有的線。
- 豐肥本線走一般收購 `RealLineLaying.offer`（`RealLineAcquisition.swift` 約 2174–3611 行，約 1,440 行），用到 `zigzagOffer` 沒有的東西：真實短橋（決策 950，`carried`）、拉直的高度（決策 1045，`taut`）、線的站型與長月台（決策 1032）、熊本的機廠、單線的 `passingLegs` 與 `standingAlternates`（決策 1147）。直接改用 `zigzagOffer` 這些都會掉，也會把 148 km 全鋪成山岳軌道。
- 所以要讓一般收購會分段鋪：整條線的 `path` 在每個折返處切成幾段（leg），每段（除了最後一段）過折返點直線延長成尾端線，下一段從前一段的道岔節點反方向接出去。切段、道岔位置、接回的 Bézier、尾端站的位置都可以照搬 `zigzagOffer`（§3 第 2、3 點）。

## 建議做法

1. `build_hohi_line.py`：不再呼叫 `turned_round`（保留函式給以後用或刪掉），`track_lines.geojson` 照 OSM 的 Z 字；在上部尾端線加一個停點（名字例如「立野折返線」，只給遊戲用，標成號誌站），時刻表在立野與它各停 30 秒換向（照阿里山 `REVERSING_AT` 的做法）。重產 `tools/fukuoka-map/hohi-line/` 後照福岡地圖包的流程併進 `jrkyushu*.json`，重跑 `extract_fukuoka_runs.py`。
2. `RealBranchLine.zigzags` 加 `"jrkyushu:HH"`（`stops: ["立野", "立野折返線"]`、`signals: ["立野折返線"]`）；但它不能走 `zigzagOffer`，要在一般 `offer` 裡分段。可以先只支援「折返處沒有待避線、沒有機廠」的段（立野附近是單線、立野站 2 股要確認），其餘段照舊。
3. 測試：`HohiLineTests`（`intermediateTurnbacks` 正好是立野與上部尾端線，上下行各一次）、`TimetableCheckupAllBoughtTests.testHohiLine` 與每晚時刻體檢（單線上兩列車搶同一條尾端線會死結，決策 1153 §4）。

## 估計

一般收購分段是 1,400 行函式的結構性改動，加上地圖包重產與時刻調整，大約一個完整的困難工作串。建議交給困難單（Fable）。
