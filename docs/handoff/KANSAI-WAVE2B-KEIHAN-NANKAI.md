# 京阪神 Wave 2B（京阪・南海，決策 1349）交接

派工單 KANSAI-WAVE2B-KEIHAN-NANKAI，分支 `kansai/1349-wave2b-keihan-nankai`，決策 1349。存檔版本 129、黃金情境格式 78 都不動；`SaveFixtures/`、`GoldenScenarios/`、`ReplayFixtures/`、`Package.swift`、`project.yml` 與 GameCore 沒有改。

## 進度

- 做到哪：四線開賣，地圖包已重產，四線的 GSI 探測點全數對齊 `RailCL`（0 fallback）。合併主線後補齊三個測試類別的完整 CI 分片，尚未推送或開 PR。
- **VERIFIED（macOS）**　Debug 建置、分片選取（6、2、1 項，`rest` 0 項）、地圖合約、文件編號與日文涵蓋率檢查通過。地圖工具 138 項通過、22 項略過。詳見[決策 1349](../decisions/1349.md)。
- 下一步：依序執行京阪南海收購、共站配置與買線組合測試。`KansaiRailwaysTests` 含逐組整日試跑，使用 Release。

## 尚待驗證

2. **`SharedStationLayoutTests.testKansaisInterchangesStackNoPlatforms` 的 `multiLevel`**：加了「京橋、新今宮、難波」三站是預測（兩層的站與一高一低的難波）；淀屋橋、天滿橋、泉佐野、臨空城、關西機場預測為同高、不在表內。實際不同就照測試印出來的清單改，並回頭確認是不是鋪線本身不對。
3. **新今宮的「遙」**：南海在環狀線上方 8 m。「遙」不停新今宮、靠著環狀線走，若它在交叉處比環狀線高，淨空會不足而拒買。調法：`RealLineStoreys.storey` 最後的 `extra`，比照西九條替 `nankai:NK` 的新今宮加 5 m（代價是南海軌面高出既有新今宮站房約 4 m）。
4. **大江橋的深度**：假設御堂筋線在淀屋橋一帶是一般地下站的深度（13 m）。若御堂筋線被解得更深，`KansaiWave2BInterchangeTests` 的「中之島線在御堂筋線下方」會紅。調法：`RealLineStoreys.storey` 裡 `keihan:KHN` 那段的 `depth`。大江橋兩側的渡邊橋（491 m）與浪花橋（612 m）要跟著下到約 −20 m 才接得上，坡度不夠時把 `keihan:KHN` 加進 `risingGrades` 的 35‰。
5. **空港線靠 JR 的車道**（`overseasCorridors["nankai:NKA"] = [("jrwest:S", 25)]`；不放 `overseasLanes`，那張表有香港的測試釘住只能是港鐵的線，也因此共站處不會收成同一座島式月台，兩家月台隔 25 m）：車道的程式裡 `beside == "jrwest:S"` 的方向門檻是替「遙」寫的（0.5），空港線會一起用到。臨空城之前空港線從北側 108 m 靠過來，沒有量過移完之後的曲線半徑。JR 先買與南海先買都要過（`testTheAirportLinesShareRinkuTownAndTheAirport`）。既有的 `KansaiHanwaKankuTests` 只買 JR，不受影響。
6. **泉佐野起點**：空港線前 700 m 畫在本線上，靠共站終點的平移（`sharedEnds`，最遠看 710 m）移到本線旁邊。若移到內陸側，分出去時會橫越本線而拒買。調法：改成 `shares: "nankai:NK"` 加 `leavesAt` 泉佐野與 `leavesToTheRight`（JR 關西機場線在日根野的做法），那時本線泉佐野要有折返用的渡線（`othersTurnBackAt`）。
7. **淀屋橋—北濱只有 351 m**，淀屋橋是五股的終點、軌道停在月台端；沒有量過五股的咽喉放不放得下。調法：`realLoops` 給淀屋橋實際的股數（實站 4 個月台）。
8. **南海本線與 JR 關西機場線在羽倉崎南邊交叉**（兩邊圖資都是橋）：交給既有的交叉淨空重試，沒有寫明誰在上。實際是 JR 在上。
9. **環狀線京橋、新今宮的高度**會因為 `declared` 改成「站區最高地面 +10 m、平到交叉點之後」，單買環狀線也一樣。`OsakaLoopLineTests` 若有釘高度要一起看。
10. **整天試跑**（`KansaiWave2BDayTests`、`KansaiEveryLineTests`）：四線多 60 列車，沒有機廠，夜間照地圖包留置在各站。首末班時刻（05:00／24:00，空港線 05:30／23:30）是從 `metro_runs.json` 讀出來的，派不派得出沒跑過。簡易規則沒有另外的整天測試。
11. **CI 分片**　收購、轉乘、整天試跑已分到 `campaigns-2`、`campaigns-6`、`campaigns-10`。三個權重仍是估計值（300、300、350 秒），`KansaiEveryLineTests`（1250）與 `KansaiEveryLineFlatTests`（450）也要等 CI 計時。系統 Bash 3.2 不支援 `declare -A`，完整分片自測留給 CI。

## 還留下什麼

- 83 個新站名的日英預錄語音（共 166 段）；錄好後把 `CabStationAudioLibraryTests` 的 `newSystems` 例外拿掉 `keihan`、`nankai`。
- 機廠：寢屋川、淀（京阪）、住之江、羽倉崎（南海）。
- 中之島線直通本線、空港線直通難波；特急、快速急行、rapi:t 的停站方式。
- 京阪天滿橋—寢屋川信號所的複複線（等 `QuadTrackSpec.declared`）。
- 連絡橋上南海與 JR 共用軌道（`SharedCorridorSpec`），以及關西機場站南海改回南側。
- 南海本線通勤車與中之島線用車的模型（現在用 50000 系與 8000 系代替）。
- 資料來源頁的路線清單與 `AirRoutes` 的京阪神地圖說明沒有加這四條線（阪和、阪神、近鐵那幾次也沒有加），可以一次補齊，要連日文一起。
