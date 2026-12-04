# STUDIO-WIRE-1203：接回工作室 12-03 交件的車輛與地標

## 進度

- 做到哪：第一張 #3086（決策 1130：普悠瑪 r5、藍皮解憂號客車＋R200、EMU900 EP／EMU700 EMC 遠景）已合；第二張（決策 1131：E1000、PPT1000、R100，加 EMU900 駕駛車減面 revision-3）就是放這個檔的 PR。這個串壓縮第 2 次，照規則停在第二張，下面兩張交下一串。
- 已驗證：第二張在 Linux `swift build --build-tests -Xswiftc -warnings-as-errors` 乾淨，PR 內文列了跑過的測試類別。
- 下一步的第一個指令：在 #2878 認領下面「還留下的」一張（決策號 1132、1133 已由 STUDIO-WIRE-1203 保留，接手的串直接用），再照下面的 GLB 路徑跑 `tools/train-models/glb_to_swift.py`。

## 派工單與範圍

- 串：雲端「接回工作室交件的車輛與地標」，分支 `claude/project-thread-r5kfed`。
- 不動 `GameCore`、存檔版本、golden schema、`GoldenScenarios/`、`SaveFixtures/`、`ReplayFixtures/`。
- 鳴日號照 assets-2 `docs/priorities/MINGRI-E500.md` 等 E500 接回，不在這裡做。

## 還留下的

1. **高雄輕軌兩款（決策 1132，assets-2 #982）**：`railway-assets-private-2` `game-art-previews/docs/art/klrt-caf-citadis-2026-12/revision-2/` 的 `klrt-caf-urbos3(-far).glb`、`klrt-alstom-citadis305(-far).glb`；經驗 `docs/studio/lessons/klrt-caf-citadis.md`。現在遊戲裡的高雄輕軌是決策 496 的半列車（`Map3DTrainSetTests` 的 `lightRails`，7,000–25,200 個三角形），換成工作室的要改那條範圍與 `hashes.lock.json`、`pack.lock.txt`。
2. **山口地標（決策 1133）**：錦帯橋與瑠璃光寺五重塔（#977，`yamaguchi-landmarks-kintai-rurikoji-2026-12/revision-2/`）、赤間神宮水天門（#996，`yamaguchi-landmarks-akama-2026-12/revision-1/`）、狛犬與石燈籠（#995，`jp-shrine-props-komainu-lantern-2026-12/revision-1/`）。狛犬是 Meshy 產生再減面的，PR 與決策要寫明。經驗檔：`yamaguchi-landmarks-kintai-rurikoji.md`、`yamaguchi-landmarks-akama.md`、`jp-shrine-props-komainu-lantern.md`。放的位置照 `landmark-survey` skill 量。
3. **assets-2 `docs/studio/MODEL-INVENTORY.md`**：#994、#985、#984、#999、#1006 已接回遊戲（決策 1130、1131）；第 1、2 項接完的人同一個 assets PR 再補。

## UNVERIFIED

真機 Metal 畫面（三款新車頭、EMU900 新車頭的夜燈）沒看過，等 TestFlight。
