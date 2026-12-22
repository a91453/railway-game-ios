# Golden Scenarios

可移植的行為 fixture：每個 JSON 檔是一個完整情境，包含起始世界、依序執行的指令與每個指令應有的結果、在指令之間進行的唯讀觀察與應有的答案，以及最後應該得到的世界狀態。預期結果是**手寫並經過 review 的**，測試只讀取、從不寫回。

Swift 參考實作：`Tests/GameCoreTests/GoldenScenario.swift`（讀取與執行）、`GoldenScenarioTests.swift`（`swift test` 會跑這個目錄下所有 `*.json`）。未來其他語言的 GameCore 移植版必須從**同一批檔案**得到同樣的結果。架構背景見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 13。

## 執行一個情境

1. 以 `initialState` 建立世界。
2. 依序執行 `steps`：
   - 指令步驟：實際結果必須等於 `expect`；被拒絕的指令不得改變世界的任何狀態。
   - 觀察步驟：向執行到這一步為止的世界提出唯讀查詢，答案必須等於 `expect`。觀察不是指令，不會改變世界。
3. 全部執行完後，世界必須等於 `expectedFinalState`。

## V1：單線交會（`single-track-meet.json`）

49 步、7 遊戲分鐘的短情境（schema 30，決策 57）：W — M — E 的單線，M 有主線 e2 與交會線 e5 的兩個月台，e4 / e6 是兩端的曲線轉轍器支線。兩車都是兩節（車間距 1024），從兩端向 M 出發，無占用時都選 e2。第 42 秒先出發的 Eastbound 整條取得 e2，14336 單位；同一秒 Westbound 避開其持有，整條取得 e6 → e5，14972 單位，兩車都用原排定的 120 秒段間曲線。第 3 分鐘都停妥在 M，之後各自開到對面，第 7 分鐘都完成服務。

新 fixture 的值先由 GameCore 取得，再由 `ReferenceWorldGoldenTests` 的獨立鬆弛選路與逐秒推進確認。沒有修改任何既有 golden 預期值，也沒有修改 SaveFixtures 或 ReplayFixtures；golden schema 維持 30，存檔版本維持 7。既有 `train-following.json` 繼續驗證沒有替代路時的 U2 跟車。

## V2：對向快車在待避站錯開（`single-track-passing.json`）

47 步、10 遊戲分鐘的短情境（schema 30，決策 58），路網、車站與月台同 `single-track-meet.json`。兩列兩節的快車都不停 M：Eastbound 從 W 開往 E、Westbound 從 E 開往 W，各自的路都要用到對方停著的終點月台，第 42 秒兩車都等對方：死結。下一個整分鐘（第 1 分鐘）調度把編號較小的 Eastbound 送到 M 主線月台待避：W 到 M 主線 14336 單位，再到 E 14336，總長和原本的路一樣，而且它停在那裡時 Westbound 能走待避線（V1）到 W。第 2 分鐘 Eastbound 停在 M（`stationStops` 是 M，執行狀態仍是開往 E），Westbound 正經過 e6 → e5 → e4 → e1；第 10 分鐘兩車都在對面終點完成服務。

值先由 GameCore 取得，再由 `ReferenceWorldGoldenTests` 的獨立模型確認（它逐秒推進，死結以「回合」找出）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改；golden schema 維持 30。

## V3：排定交會與待避

新增 `single-track-scheduled-meet.json` 與 `scheduled-overtake.json`（schema 31，決策 59）：計畫、實際誤點、待避月台／通過正線與精確解除秒；值先由 GameCore 取得，再由 ReferenceWorldGoldenTests 的獨立模型確認。31 新增 `{"observe":{"type":"scheduledWaits"},"expect":{"scheduledWaits":[...]}}`；每一列寫 train、station、stop、cycle、other、otherStop、otherCycle、kind、departureSeconds、clearanceSeconds。讀取端仍接受 schema 30，所有既有 JSON 原字節保留。

## 真實建蔽率（`real-coverage.json`）

12 步、不推進時間的情境（schema 56，決策 147）。32 × 24 格、經營模式、城市建物、依密度的方塊與依面積收購開啟。第 5 列第 3、5、6 行都是 48 位居民、8 個就業的 D1 住宅，地價每 m² 2,000。

- (5, 5) 的建蔽率是 0（停車場），收購價 0。
- (5, 6) 是 50%：城市建物站在 2,048 m² 上，(2,048 × 2 層 × 4,000 + 2,048 × 2,000) × 120% = 24,576,000。
- (5, 3) 不知道，照舊是 15,705,600。

辦公大樓蓋在 (5, 5)、(5, 6) 的交界，各八分之一：付 0 與 3,072,000，土地 2,048,000，土地費 5,120,000；各搬走 6 位居民、1 個就業，兩格都保留建蔽率。住宅整棟在 (5, 3) 裡，付 15,705,600 / 16 = 981,600。餘額 366,762,400。

每個值都是手算的。schema 56 起，`setLand` 的格與 `landCell` 觀察可以有 `"coverage"`（整數百分比，0 到 100，不知道時省略）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 國定假日（`holidays.json`）

schema 57（決策 154）：

- 新指令 `setDisruptions`（`level`：`"light"`、`"standard"`，或 `null` 表示關閉；有 level 時 `country` 是 `HolidayCalendar` 有的 ISO 代碼）。
- 新觀察 `holiday`（`day`）：那一天放的假日，`{"found": true, "holiday": {"kind", "start", "end", "boost"}}`（`end` 是最後一天的隔天，`boost` 千分比），沒有是 `{"found": false}`。
- 最終狀態在開啟時多一個 `disruptions`：`{"country", "level"}`。
- 參考模型不放假，所以用到它們的 fixture 不在 `ReferenceWorldGoldenTests` 裡重播，由 `HolidayTests` 驗證。

情境：Home（住宅 1000 人次）與 Office（辦公）在路線 Main 上，時鐘在第 0 天，不推進時間。

- 關閉時沒有假日。Home 往 Office 的 1000 人次照 `dayShape` × 早上尖峰 × 早上尖峰的權重，以最大餘數法分到各小時。
- 台灣、標準（決策 211 起每年照規則算；遊戲第 0 年是 2026 年，星期用遊戲自己的，第 0 天是星期一）：
  - 第 0 天是元旦（1 月 1 日，+50‰），接上前面的週末：第 −2 到 0 天。
  - 春節（2026 年 2 月 17 日，第 47 天，星期六）從第 45 天到第 51 天，+200‰：除夕前一日到初三，加上星期六、星期日在後面補的兩天；第 52 天不是假日。
  - 國慶日（10 月 10 日，第 282 天）是星期三：放 1 天，+100‰。
  - 別的年份照各自的日子：2027 年的春節（2 月 6 日，星期三）從前面的星期六第 397 天到後面的星期日第 405 天；第 −83 天是 2025 年的國慶日，星期二，放 1 天。
  - 決策 1107 改成真實公曆（之前每月 30 天）後，觀察的日子跟著移到同一個節日：第 44、50、51 天改看第 45、51、52 天，第 279 天改看第 282 天，第 395 天改看第 401 天，第 −81 天改看第 −83 天；中國的國慶第 270 天改看第 273 天，第 279 天改看第 282 天；「輕」的春節第 44 天改看第 45 天。加成、需求與最終狀態不變。
  - 今天的需求乘上今天假日的倍數：1000 × 1.050 = 1050，照同樣的權重分到各小時。
- 中國：元旦 3 天；國慶從第 273 天（10 月 1 日）起 7 天；第 282 天不是假日。
- 關閉後又沒有假日，需求回到 1000。
- 「輕」：加成是一半、無條件捨去，春節 +100、元旦 +25，今天的需求 1025。
- 各小時的人次另以獨立的 Python 照規則重算，與 GameCore 一致；最終狀態取自 GameCore（只有兩站、一條線與 `disruptions`）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 天氣、颱風與油電價格（`weather.json`）

schema 62（決策 162）：

- `setDisruptions` 有 level 時可以有 `"seed"`（`UInt32`），沒有就只有假日（schema 57 的行為）。
- 新觀察 `weather`（`day`）：`{"weather": "clear" | "rain" | "thunderstorm"}`。
- 新觀察 `typhoons`（`day`）：那天已預警、還沒結束的颱風，`{"typhoons": [{"announced", "start", "end", "x", "y", "radius", "drop"}]}`。
- 新觀察 `fuel`（`day`）：`{"found": true, "fuel": {"start", "end", "index"}}` 或 `{"found": false}`。
- 最終狀態的 `disruptions` 有種子時多 `"seed"`。
- 參考模型不放假也沒有天氣，這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `WeatherTests` 驗證。

情境：`holidays.json` 的 Home 與 Office，時鐘在第 33 天，不推進時間。

颱風天各對起訖站的旅次見下面的 `typhoon-demand.json`（決策 162 的修正）。

- 沒有種子時第 33 天是晴天、沒有颱風、油電價格不變，需求 1000。
- 種子 7、台灣、標準：
  - 第 29 天以前平靜；第 33 天（2 月，下雨 300‰）的 `weather.33` 抽到 300 以下，下雨；第 71 天（3 月，雷雨 20‰）抽到 20 以下，雷雨。
  - 今天下雨，全網需求 −100‰：1000 × 0.9 = 900，照同樣的權重分到各小時。
  - 第 0 年只有第 0 個颱風來（抽到 500 以下）：第 194 天起吹 2 天，前一天預警，中心 (2865, 1399)，半徑 12288 × 442 ÷ 1000 = 5431，需求 −800‰。
  - 第 5 個月的油電價格從第 151 天起 11 天，指數 1.186（漲）。
- 「輕」：颱風 −400‰，油電 1.093（離 1 減半），下雨 −50‰，今天需求 950。
- 英國：同一個種子天氣相同，但沒有颱風。
- 每個值另以獨立的 Python 重寫 FNV-1a 與抽籤算出，與 GameCore 一致；最終狀態取自 GameCore。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 依面積收購（`area-buyout.json`）

12 步、不推進時間的情境（schema 55，決策 146）。32 × 24 格、經營模式、城市建物與依密度的方塊開啟；第 5 列第 5、6 行都是 48 位居民、8 個就業的住宅（D1，地價每 m² 2,000），整格收購價 (12,288,000 + 400 × 2,000) × 120% = 15,705,600。`setAreaBuyOut` 開啟後：

- 辦公大樓（32 m，2,048 單位）中心在兩格的交界 (24576, 22528)，兩格各蓋到 1,024 × 2,048 = 2,097,152 平方單位，一格的八分之一。不拆任何一格，付每格收購價的八分之一 1,963,200，兩格 3,926,400，加上中心那一格的土地 1,024 m² × 2,000 = 2,048,000：土地費 5,974,400，建物 24,576,000。兩格各有八分之一的人搬進來（無條件捨去）：各 6 位居民、1 個就業，辦公大樓 12 與 2，兩格各剩 42 與 7。
- 住宅（16 m）中心在 (20992, 22528)，整棟在 (5, 5) 裡，是那格的十六分之一：收購 15,705,600 / 16 = 981,600，土地 256 m² × 2,000 = 512,000，建物 2,048,000；人按辦公大樓留下的地算（決策 146 之後的修正）：一格的十六分之一是剩下八分之七的十四分之一，42 的十四分之一是 3、7 的是 0，那格剩 39 與 7。

兩格與它們的 D1 建物都還在，餘額 400,000,000 − 30,550,400 − 3,541,600 = 365,908,000。

每個值都是手算的。schema 55 新增指令 `{"type": "setAreaBuyOut", "enabled": true}`，最終狀態可以有 `"areaBuyOut": true`（關著時省略）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

2026-10-11 改了三個值（作者把 #366 留下的這一項交給 session 決定）：住宅的居民 2 → 3、(5, 5) 的居民 40 → 39、土地的居民合計 82 → 81。原本每棟取的是格子裡「剩下的人」的比例，同一格有好幾棟時，四棟各蓋四分之一、整格蓋滿也付了整格的價錢，格子裡仍留人；現在取的是「剩下的地」的比例，和價錢一致，蓋滿最後一塊地的那一棟帶走其餘的人，那格土地與城市建物一起移除。價錢、辦公大樓、(5, 6) 與餘額都不變。

## 城市建物依密度的建地（`city-footprints.json`）

15 步、不推進時間的情境（schema 54，決策 142）。32 × 24 格、經營模式、城市建物開啟；第 5 列第 5、13 行是 4 位居民的住宅（D1），第 9 行是 1000 位居民、3 個就業的住宅（D4）。`setCityFootprints` 開啟後城市建物的方塊依密度：D1 20 m（1,280 單位）、D4 40 m。辦公大樓（32 m）中心在 (24320, 22528)，離 (5, 5) 的 D1 方塊剛好 2 m 間距，不收購，住宅留下；中心在 (5, 13) 的辦公大樓收購 D1 住宅，收購價只算 20 × 20 m 的土地：(12,288,000 + 400 × 2,000) × 120% = 15,705,600。關掉之後方塊照舊 40 m，(20992, 22528) 的商店（24 m）碰到 (5, 5) 的 40 m 方塊而收購它：(12,288,000 + 1,600 × 2,000) × 120% = 18,585,600。最後再打開，最終狀態有 `"cityFootprints": true`。

每個值都是手算的。schema 54 新增指令 `{"type": "setCityFootprints", "enabled": true}`，最終狀態可以有 `"cityFootprints": true`（關著時省略）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 城市的住商工需求（`city-demand.json`）

12 步、不推進時間的情境（schema 53，決策 139）。32 × 24 格、經營模式、城市建物開啟；土地是第 5 列第 5 行 1000 位居民的住宅、第 6 行 400 個就業的商店、第 7 行 600 個就業的辦公。關著時沒有需求；`setCityDemand` 開啟後城市記下它現在的比例（每百萬居民 400,000 個商店就業、600,000 個辦公與工業就業），三種需求都是 0。在商店那一格（26624, 22528）蓋辦公大樓收購了商店：城市剩 1000 位居民、0 個商店就業、600 個辦公就業。商店 10 × 1000 × 400,000 / 400,000，超過上限，1000；住宅：每位居民的就業 600,000 比 1,000,000，10 × 1000 × (−400,000) / 1,000,000，超過上限，−1000；辦公照舊，0。關掉再開，城市記下那時的比例（0、600,000），需求又都是 0。

需求的值是手算的；最終狀態的建物、地價與收購費是既有的規則，由 GameCore 取得。schema 53 新增指令 `{"type": "setCityDemand", "enabled": true}`、觀察 `{"observe": {"type": "cityDemand"}, "expect": {"cityDemand": {"homes", "shops", "work"}}}`（千分之一，−1000 到 1000），最終狀態可以有 `"cityDemand"`（`{}` 或 `{"baseline": {"shopJobs", "workJobs"}}`，關著時省略）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 需求隨距離與外地連絡（`distance-demand.json`）

32 步、不推進時間的情境（schema 52，決策 137）。A 在 (100352, 100352)，B 在東邊 400 m、D 1.75 km、C 3 km，路線 A–B–D–C；A 每天 1000 旅次，B、C、D 各 1000。關著時 A 的 1000 平分給三站：334、333、333。`setDistanceDemand` 開啟後每一對依直線距離保留：500 m 以內一成、2 km 以上全部、中間直線內插，334 × 100‰ = 33、333 × 1000‰ = 333、333 × 850‰ = 283。之後公司改成經營模式，A 那一格 1000 位居民的土地決定運量：A、B 依距離分（1000 : 750），571 與 429 人，228 與 172 旅次；C、D 沒有土地。E 在東邊邊緣內 20000 單位，路線 Out 從 A 到 E。沒有外地連絡時 E 沒有運量，A 的 228 都往 B，400 m 留 23；`setOutsideConnections` 開啟後 E 是外地連絡站，地圖外的 6000 旅次都是它的，A 的 228 分 6 給 B（留 1）、222 給 E（不打折），E 的 6000 都往 A；往來 E 的票價是標準的 500 加城市基準 75：575。

每日旅次是手算的；每小時的分配（既有的形狀與曲線，沒有改變）由 GameCore 取得。schema 52 新增指令 `{"type": "setDistanceDemand", "enabled": true}`、`{"type": "setOutsideConnections", "enabled": true}`，最終狀態可以有 `"distanceDemand": true`、`"outsideConnections": true`（關著時省略）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## Schema（`schemaVersion: 30`／`31`）

除了每個步驟在 `command` 與 `observe` 之間擇一，路線指令與觀察可以省略的 `pattern`（見下面「服務模式」），`buildTrackEdge` 可以省略的 `profile` 與 `structure`（見下面「立體鐵路」），`setTrainPath`、列車移動與路徑可以省略的 `end`、`pathToStation` 可以省略的 `cars`（見下面「路網上的營運」），時鐘的 `gameMinutes` 與 `gameSeconds` 二擇一、最終狀態可以省略的 `pendingTenths`、時刻表停靠的 `arrival` 與 `arrivalSeconds`、`departure` 與 `departureSeconds` 各二擇一（見下面「時間」），列車沒有服務時省略的 `times`（見下面「服務時刻」），以及標準性能時省略的列車與路線的 `performance`、沒有行駛曲線時省略的服務時刻 `run`（見下面「行駛曲線」），不是環線時省略的路線 `ring`、`outerLastDispatch` 與行程的 `ring`（見下面「環線」），所有欄位都必填。讀取端遇到不認得的 `schemaVersion`、指令、觀察、結果或名稱必須報錯，不可猜測。不要加入 schema 沒有定義的欄位，同一個物件裡也不要重複 key：目前的 Swift 讀取端會忽略多出的欄位、各語言對重複 key 保留的值也不同，兩者都還沒有自動檢查。

| 欄位 | 內容 |
| --- | --- |
| `schemaVersion` | `30` |
| `description` | 這個情境驗證什麼（給人看） |
| `initialState` | `worldWidth`、`worldHeight`（世界的範圍，世界單位，每邊 1 到 `WorldBounds.maximumSide`：schema 30 時是 2^20，決策 88 起 2^25；現有的 golden 都在 2^20 以內）、`balance`、`costs`（`track` / `station` / `train`）、`gameMinutes` 或 `gameSeconds`、`speed` |
| `steps` | 依序執行的陣列；每一步是指令 `{ "command": {...}, "expect": {...} }` 或觀察 `{ "observe": {...}, "expect": {...} }`，恰好擇一 |
| `expectedFinalState` | `gameMinutes` 或 `gameSeconds`、`pendingTenths`（可以省略）、`speed`、`balance`、`stations`、`trains`、`lines`、`serviceDay`、`network`、`trafficControl`、`passengers`、`riders`、`accounts` |

### 值的表示

- **整數**：所有數字都是整數，寫成純十進位（不寫 `1.0`、`1e3`），絕對值不超過 2^53 − 1。有些語言的 JSON 讀取器把數字一律讀成 double，這個範圍內才保證精確；`testFixturesUsePortableJSON` 會檢查。
- **金額**（`balance`、`costs`、`required`、`available`）：整數遊戲貨幣單位（GameCore 的 `Money`），沒有小數；`costs` 不可為負數。
- **時間**（schema 23，Stage W2a 起 GameCore 的時鐘以秒計，決策 37；schema 24 起時刻表與服務時刻可以落在兩分鐘之間，決策 39）：
  - 時鐘寫成 `gameMinutes`（開局以來的整分鐘）或 `gameSeconds`（開局以來的秒），恰好其中一個。整分鐘一律寫成 `gameMinutes`，`gameSeconds` 只用在落在兩分鐘之間的時刻，所以每個時刻只有一種寫法。
  - 其他時間欄位仍然是分鐘：時刻表的 `arrival`、`departure` 與重複的 `minutes`、`lastDispatch`、`since`、`openedAt`、帳本列的 `time`、`serviceLevel` 的 `gameMinutes`。GameCore 以秒保存它們（分鐘 × 60）。
  - 時刻表停靠的時間（schema 24，Stage W2b）可以落在兩分鐘之間：路線的時刻表在派車 42 秒後才離開第一站。這樣的時間寫成 `arrivalSeconds`、`departureSeconds`（開局以來的秒），取代 `arrival`、`departure`；和時鐘一樣，整分鐘一律寫成分鐘，每一站的到達與離開各恰好一種寫法。
  - 服務時刻（`times`，schema 24）一律是開局以來的秒。
  - `ticks` 是模擬 tick 數。每個 tick 在 `paused` / `x1` / `x10` / `x60` / `normal` / `double` 下推進 0 / 0.1 / 1 / 6 / 60 / 120 秒（宿主每 100 ms 一個 tick，所以 `x1` 是真實時間）。不到一秒的部分累積在 `pendingTenths`（十分之一秒，1 到 9），跨過速度的改變與暫停；是 0 時不寫這個 key。
- **被拒絕的點**（`outOfBounds` 的結果，schema 30）：`x`、`y`，指令裡那一點的世界座標（`x` 向東、`y` 向南，`(0, 0)` 是西北角）。點在世界裡是 `0 <= x < worldWidth`、`0 <= y < worldHeight`；世界沒有格子（Stage F3d）。
- **速度**：`"paused"`、`"x1"`、`"x10"`、`"x60"`（schema 23）、`"normal"`、`"double"`。
- **布林值**：JSON 的 `true` / `false`（用在觀察的答案、停靠的 `reverse`、`setTrafficControl` 的 `enabled` 與最終狀態的 `trafficControl`）。
- **ID**：車站、列車 ID 是世界依序配發的整數，從 1 開始、失敗的指令不消耗 ID。列車指令與結果以 `train` 欄位寫列車 ID；車站觀察、時刻表的停靠與 `unknownStation` 結果以 `station` 欄位寫車站 ID。
- **列車位置**：以 `type` 區分兩種，只能出現該種類的欄位，多出別種的欄位必須報錯：
  - `{ "type": "unplaced" }`：未放置（出現在最終狀態與 `train` 觀察的答案；放置指令不能用它）。
  - `{ "type": "edge", "edge", "direction", "offset" }`（schema 16）：在連續路網第 `edge` 條邊上，`direction` 是 `"forward"`（從邊的 `from` 節點往 `to`）或 `"backward"`，`offset` 是從這個方向的起點量起的距離，`0 <= offset <=` 邊長。有車身的列車（2 節以上）`offset` 必須大於 0：在節點時寫成「沿著剛走完的邊到達終點」（`offset` 等於邊長）。
  - 指令裡的位置照原樣讀取、不檢查也不正規化，是否合法由 GameCore 判定，所以 fixture 可以預期超出邊長的放置被拒絕。
- **列車移動**：`{ "rate", "cursor", "edges" }`，三個欄位都必填；路停在最後一條邊的中段時另有 `end`（schema 18）。
  - `rate`：每遊戲分鐘可走的單位數，非負整數；Stage W2a 起分到這一分鐘的每一秒（見下面「列車移動規則」）。
  - `cursor`：`edges` 裡已開始進入的項數。恰好走到邊的終點不算進入下一項。全部項目都進入後存成 `[]`、`cursor` 0。
  - `edges`（schema 16）：列車之後依序要進入的邊（邊的編號），完整列出（包含已進入的項）。
  - `end`（schema 18）：路網上的列車在路的最後一條邊（`edges` 的最後一項；用完時就是車頭所在的邊）上停下的位置，沿行進方向從它的起點量起；走到那條邊的終點時**不寫**這個 key（不可寫 `null`）。
  - 未放置或從未設定過的列車是 `{ "rate": 0, "cursor": 0, "edges": [] }`。
- **時刻表**：依序的停靠陣列 `[{ "station", "arrival", "departure", "reverse" }, ...]`，四個欄位都必填（落在兩分鐘之間的時間改寫成 `arrivalSeconds` 或 `departureSeconds`，見上面「時間」）：前三個是整數，`reverse` 是布林值（服務離開這一站時是否先讓列車折返）；**順序有意義**（陣列順序就是停靠順序）。沒有時刻表是 `[]`。指令裡的停靠照原樣讀取、不檢查，是否合法由 GameCore 判定，所以 fixture 可以預期負數時間被拒絕。
- **重複（repeat）**：以 `type` 區分兩種，只能出現該種類的欄位：
  - `{ "type": "once" }`：時刻表只跑一次（新購列車與 Stage Q1 之前的行為）。
  - `{ "type": "every", "minutes" }`：時刻表每 `minutes` 分鐘重複一次；整數，指令裡照原樣讀取，是否合法由 GameCore 判定。
- **服務（execution）**：以 `type` 區分三種，只能出現該種類的欄位：
  - `{ "type": "inactive" }`：沒有執行中的服務。
  - `{ "type": "waiting", "stop", "cycle" }`：停在時刻表第 `stop` 站（第 `cycle` 輪），停站到可以離開為止（Stage W2b：開門、上下車、等排定出發、關門，見下面「服務時刻」）。
  - `{ "type": "travelling", "stop", "cycle" }`：已離開前一站（`stop` 為 0 時是上一輪的最後一站），正前往第 `cycle` 輪的第 `stop` 站。
  - `stop` 是從 0 開始的**時刻表索引**，不是車站 ID（時刻表可以重複同一個車站）。
  - `cycle` 是重複的時刻表已經重新開始的次數，從 0 起；第 `k` 輪的每個時刻是時刻表記錄的時刻加上 `k × minutes`。只跑一次的時刻表永遠是 0。
- **服務時刻（times）**（schema 24，Stage W2b，決策 39）：`{ "arrival", "exchangeEnd", "closing", "departure", "run" }`，時刻都是開局以來的秒；`arrival` 必填，另外四個只在有值時寫（不可寫 `null`）。
  - `arrival`：到達正在等待的這一站（行駛中則是上一個等待過的站）的時刻；啟動服務與路線派車算是在那一刻到達第一站。
  - `exchangeEnd`：只在等待時、車門開好之後才有：乘客上下車到哪一刻為止。
  - `closing`：只在等待時：開始關門的時刻；離開是它的 9 秒後。
  - `departure`：實際離開前一站的時刻；這個服務還沒離開過任何一站時沒有。
  - `run`（schema 25，Stage W2c，決策 40）：只在行駛中、列車跟著行駛曲線時有：`{ "start", "length", "seconds" }`，列車在 `start`（開局以來的秒）出發，用 `seconds` 秒（1 到 4294967）走完 `length` 單位（至少 1）到下一站的停車位置（見下面「行駛曲線」）。
- **服務等級**：`"peak"`、`"offPeak"`、`"low"`（尖峰、離峰、低峰）。
- **路線**：`{ "id", "name", "stops", "performance", "window", "trainsInService", "targetHeadways", "trains", "lastDispatch", "patterns" }`，除了 `performance` 都必填：
  - `id`：路線 ID，世界依序配發，從 1 開始、失敗的指令不消耗 ID、刪除的路線 ID 不再使用。指令、結果與觀察以 `line` 欄位寫路線 ID。
  - `stops`：依序停靠的車站 ID 陣列。列車從第一站開到最後一站再折返回來。
  - `performance`（schema 25，Stage W2c，取代以前的 `rate`）：規劃行程時間用的性能（形式見下面「行駛曲線」）；標準性能時省略，不可寫 `null`。
  - `window`：營運時間，以 `type` 區分：`{ "type": "allDay" }`，或 `{ "type": "hours", "open", "close" }`（一天中的分鐘，`close` 可以超過 1440，也就是隔天清晨）。
  - `trainsInService`：`{ "peak", "offPeak", "low" }`，各服務等級要跑的列車數。
  - `targetHeadways`：`{ "peak", "offPeak", "low" }`，三個 key 都必填；各等級的目標班距（分鐘），沒有目標的等級是 `null`，由 `trainsInService` 決定。
  - `trains`：指派給這條路線的列車 ID，依 ID 遞增；沒有是 `[]`。
  - `lastDispatch`：路線上次從第一站派出列車的遊戲分鐘；從未派車是 `null`。
  - `patterns`：路線的服務模式陣列，順序就是分配容量的順序；沒有是 `[]`。
  - `ring`（schema 27，決策 49）：只有環線有，而且只寫 `true`；不是環線時省略，不可寫 `false`。
  - `outerLastDispatch`（schema 27）：只有環線有而且必填：環線上次往外環方向派車的遊戲分鐘，從未派車是 `null`。`lastDispatch` 在環線上是內環方向的。
  - 指令裡的路線值照原樣讀取、不檢查，是否合法由 GameCore 判定。
- **服務模式（pattern）**：`{ "calls", "trainsInService", "targetHeadways", "trains", "lastDispatch" }`，五個欄位都必填：
  - `calls`：停靠的站，是路線 `stops` 的索引（從 0 起）、嚴格遞增；連續的索引是區間車，跳過的索引是快車通過的站。
  - 其他四個欄位的形式與意義和路線的相同，只是屬於這個模式；`lastDispatch` 是它上次從第一個停靠站派車的分鐘。
  - 模式以在 `patterns` 裡的索引（從 0 起）指定。`setLineTrainsInService`、`setLineTargetHeadways`、`assignTrain` 指令與 `lineJourney`、`lineMaximumTrains`、`lineTrainsInService`、`lineHeadway` 觀察可以加上整數的 `pattern`；沒有這個 key 就是路線自己的服務（停靠每一站），不可寫 `null`。
- **服務日**：`[{ "start", "level" }, ...]`，每一段從一天中的某分鐘開始，到下一段開始為止。
- **軌道資源**（schema 16）：`{ "type": "networkNode", "node" }` 或 `{ "type": "networkSpan", "edge", "start", "end" }`（邊的編號與 span 的里程，從邊的 `from` 節點量起）。邊切成 n = ⌈長度 ÷ 1024⌉ 段，第 k 個分界在 ⌊k × 長度 ÷ n⌋（Stage S3A）。資源的順序是先所有節點、依編號，再所有 span、依邊的編號、同一條邊依里程（見決策 26、29）。
- **連續路網**（schema 16，決策 29）：
  - 世界座標：`x` 向東、`y` 向南、`z` 向上的整數，64 單位一公尺（1024 單位是 16 公尺）；世界沒有格子，只有範圍 `worldWidth` × `worldHeight`（Stage F3d）。
  - 節點與邊依建造順序從 1 編號，失敗的指令不消耗編號，拆除的編號不再使用。指令、結果與觀察以 `node`、`edge` 欄位寫編號。
  - 曲線（`curve`）：`{ "type": "straight" }`，或 `{ "type": "cubic", "control1": { "x", "y" }, "control2": { "x", "y" } }`（兩個平面控制點，世界座標）。
  - 行進方向（traversal）：`{ "edge", "direction" }`，`direction` 是 `"forward"` 或 `"backward"`。
  - 位置與方向（location）：`{ "x", "y", "z", "dx", "dy" }`，`dx`、`dy` 是沒有正規化的方向。點：`{ "x", "y", "z" }`。
- **立體鐵路**（schema 17，決策 30）：
  - 縱斷面（`profile`）：`{ "startTransition", "endTransition" }`，兩端豎曲線的長度（里程，0 是沒有）。`buildTrackEdge` 省略時是兩個 0。
  - 結構物（`structure`）：`"surface"`、`"elevated"`、`"bridge"`、`"tunnel"` 或（schema 48）`"automatic"`。`buildTrackEdge` 省略時是 `"surface"`。自動的邊在最終狀態另有 `sections`（`[{ "kind", "lengths" }]`，由 `from` 起，每段 1024 的倍數，最後一段到邊的終點）。
  - 姿態（pose）：`{ "x", "y", "z", "dx", "dy", "rise", "run" }`，位置、沒有正規化的方向，以及沿這個方向的坡度 `rise / run`（最簡分數，`run` 為正，上坡為正；平坡是 `0 / 1`）。
  - 縱斷面的分段：`{ "kind", "start", "end" }`，`kind` 是 `"level"`、`"up"`、`"down"` 或 `"transition"`，里程從邊的 `from` 端量起。
  - 路網上的月台：`{ "edge", "start", "end" }`（邊的編號、從邊的 `from` 端量起的起訖里程）。
- **路徑**（schema 18，決策 31）：`{ "traversals": [行進方向, ...], "end", "distance" }`：列車在車頭所在的邊之後依序進入的行進方向、車頭停在最後一條（沒有時是車頭所在的那一條）的哪裡（沿行進方向量起；走到終點時不寫 `end`），以及車頭從現在的位置走到那裡的精確距離。
- **路線行程**：`{ "start", "legs", "roundTripSeconds", "roundTripMinutes" }`。`start` 是列車位置（路網上的停車位置，`edge`）；`legs` 是 `[{ "from", "to", "path", "seconds" }, ...]`：`from`、`to` 是路線 `stops` 的索引，`path` 是那一段的路（上面的「路徑」，schema 18），`seconds` 是一段的秒數（schema 25）；`roundTripSeconds` 是整趟的秒數，`roundTripMinutes` 是它無條件進位到整分鐘。環線的行程（schema 27）另外有 `"ring": true`，其他行程沒有這個 key。
- **乘客**（schema 20，決策 34）：
  - 需求（`demand`）：`{ "kind", "dailyTrips" }`，`kind` 是 `"residential"`、`"office"`、`"shopping"`、`"scenic"` 或（schema 40，決策 91）`"civic"`，`dailyTrips` 是整數；指令裡照原樣讀取，是否合法由 GameCore 判定。
  - 沿路線的方向：`"outbound"`（往路線 `stops` 的後面）或 `"inbound"`（往前面）。
  - 旅次（`trip`）：`{ "line", "direction" }`。
  - 等車的一組（`groups` 的一項、最終狀態的 `waiting`）：`{ "line", "direction", "destination", "since", "count" }`：要坐的路線與方向、迄點車站、釋出的遊戲分鐘與人數，依排隊的順序（先來的在前）。
  - 守恆稽核（`ledger`）：`{ "released", "waiting", "riding", "arrived", "overflowed", "abandoned", "refused" }`（`riding`、`arrived`、`refused` 自 schema 21，決策 35），七個欄位都必填。
  - 車上的一組（`riders` 的一項，schema 21）：`{ "origin", "destination", "count" }`：上車的車站、迄點車站與人數，依（起點、迄點）排序。
- **經營**（schema 22，決策 36）：金額都是整數美分。
  - 經營模式：`"free"` 或 `"management"`。
  - 票價規則（`rules`）：`{ "mode": "flat", "fare" }` 或 `{ "mode": "distance", "bands": [{ "fromMeters", "toMeters", "fare" }, ...] }`；`toMeters` 必填，沒有終點時是 `null`。指令裡照原樣讀取，是否合法由 GameCore 判定。
  - 帳（`accounts`）：`{ "mode", "fareRules", "openedAt", "pending", "ledger", "days" }`，六個欄位都必填；`fareRules`（沒有設定過是 `null`）、`openedAt`（遊戲分鐘，從未經營是 `null`）；`pending` 是這一小時的 `{ "fareRevenue", "fareTrips", "departures", "trainDistance", "passengers", "seats" }`；`ledger` 是帳本列 `{ "kind", "time", "amount", "breakdown": [{ "item", "amount" }, ...], "crowding" }`（`kind` 是 `"hourlyNet"`、`"dailyEnergy"` 或 `"dailyStaff"`，`crowding` 必填：小時列是 `{ "crowdedStations", "fullTrains", "maxWaiting", "maxLoad" }`，其他是 `null`），依寫入的順序；`days` 是 `{ "day", "fareRevenue", "operatingCost", "maintenanceCost", "energyCost", "staffCost" }`（成本是正數），依日期遞增。
  - 報表（`report`）：`{ "current": 一期, "previous": 一期 }`，一期是 `{ "index", "fareRevenue", "operatingCost", "maintenanceCost", "energyCost", "staffCost" }`；schema 50（決策 130）起有出售建物時另有 `saleProceeds`、`saleBookValue`（出售收入與賣掉的建物的帳面價值，是 0 時不寫）。

### 指令（`command.type`）

| `type` | 其他欄位 | GameCore 指令 |
| --- | --- | --- |
| `buildStationAt` | `name`、`point`（`{ "x", "y" }`，世界單位） | `buildStation(named:at:)`（`PlanPoint`） |
| `purchaseTrain` | `name` | `purchaseTrain(named:)` |
| `setTrainCars` | `train`、`cars` | `setTrainCars(_:to:)` |
| `placeTrain` | `train`、`position`（`edge`） | `placeTrain(_:at:)` |
| `unplaceTrain` | `train` | `unplaceTrain(_:)` |
| `reverseTrain` | `train` | `reverseTrain(_:)` |
| `setTrainMovementRate` | `train`、`rate` | `setTrainMovementRate(_:to:)` |
| `setTrainPerformance`（schema 25） | `train`、`performance` | `setTrainPerformance(_:to:)` |
| `setTrainTimetable` | `train`、`timetable`（停靠陣列，可為空陣列）、`repeat` | `setTrainTimetable(_:to:repeatingEvery:)`（`once` 傳 `nil`） |
| `startTrainService` | `train` | `startTrainService(_:)` |
| `stopTrainService` | `train` | `stopTrainService(_:)` |
| `createLine` | `name`、`stops` | `createLine(named:stops:)` |
| `removeLine` | `line` | `removeLine(_:)` |
| `setLineStops` | `line`、`stops` | `setLineStops(_:to:)` |
| `setLineRing`（schema 27） | `line`、`ring`（布林） | `setLineRing(_:to:)` |
| `setLinePerformance`（schema 25，取代 `setLineRate`） | `line`、`performance` | `setLinePerformance(_:to:)` |
| `setLineServiceWindow` | `line`、`window` | `setLineServiceWindow(_:to:)` |
| `setLineTrainsInService` | `line`、`trains`（`{ "peak", "offPeak", "low" }`），可加 `pattern` | `setLineTrainsInService(_:to:pattern:)` |
| `setServiceDay` | `bands`（`[{ "start", "level" }, ...]`） | `setServiceDay(_:)` |
| `setLineTargetHeadways` | `line`、`targetHeadways`（`{ "peak", "offPeak", "low" }`，分鐘或 `null`），可加 `pattern` | `setLineTargetHeadways(_:to:pattern:)` |
| `assignTrain` | `train`、`line`，可加 `pattern` | `assignTrain(_:to:pattern:)` |
| `unassignTrain` | `train` | `unassignTrain(_:)` |
| `addLinePattern` | `line`、`calls`（整數陣列） | `addLinePattern(_:calling:)` |
| `removeLinePattern` | `line`、`pattern` | `removeLinePattern(_:at:)` |
| `setSpeed` | `speed` | `setSpeed(_:)` |
| `pause` | — | `pause()` |
| `resume` | — | `resume()` |
| `advance` | `ticks`（≥ 0） | `advance(ticks:)`（可能回傳 `clockOverflow`） |
| `buildTrackNode` | `x`、`y`、`z` | `buildTrackNode(at:)` |
| `buildTrackEdge` | `from`、`to`（節點編號）、`curve` | `buildTrackEdge(from:to:curve:)` |
| `removeTrackEdge` | `edge` | `removeTrackEdge(_:)` |
| `removeTrackNode` | `node` | `removeTrackNode(_:)` |
| `setTrainPath` | `train`、`path`（行進方向的陣列，可為空陣列），可加 `end`（schema 18，整數） | `setTrainContinuation(_:along:stoppingAt:)`（省略 `end` 傳 `nil`） |
| `buildTrackEdge`（schema 17） | 另外可加 `profile`、`structure` | `buildTrackEdge(from:to:curve:profile:structure:)` |
| `addTrackPlatform` | `station`、`edge`、`start`、`end` | `addTrackPlatform(_:on:from:to:)` |
| `removeTrackPlatform` | `station`、`edge`、`start` | `removeTrackPlatform(_:on:from:)` |
| `setTrafficControl`（schema 19） | `enabled`（布林值） | `setTrafficControl(_:)` |
| `setStationDemand`（schema 20） | `station`、`demand`（需求，或 `null` 清除；key 必填） | `setStationDemand(_:to:)` |
| `setEconomyMode`（schema 22） | `mode`（經營模式） | `setEconomyMode(_:)` |
| `setFareRules`（schema 22） | `rules`（票價規則） | `setFareRules(_:)` |
| `setPassengerRoutingMode`（schema 35） | `mode`（`"direct"` 或 `"network"`） | `setPassengerRoutingMode(_:)` |
| `setStationOperationMode`（schema 35） | `station`、`mode`（`"normalFlow"`、`"flowControl"` 或 `"closed"`） | `setStationOperationMode(_:to:)` |
| `foundTowns`（schema 36） | `seed`（0…4294967295） | `foundTowns(seed:)` |
| `setLandDemand`（schema 36） | `enabled`（布林值） | `setLandDemand(_:)` |
| `setDistanceDemand`（schema 52） | `enabled`（布林值） | `setDistanceDemand(_:)`：每一對的旅次依直線距離保留（決策 137） |
| `setOutsideConnections`（schema 52） | `enabled`（布林值） | `setOutsideConnections(_:)`：地圖邊緣 1 km 內的車站是外地連絡站（決策 137） |
| `setCityDemand`（schema 53） | `enabled`（布林值） | `setCityDemand(_:)`：城市的住商工需求（決策 139） |
| `setCityFootprints`（schema 54） | `enabled`（布林值） | `setCityFootprints(_:)`：城市建物的方塊依密度大小（決策 142） |
| `setAreaBuyOut`（schema 55） | `enabled`（布林值） | `setAreaBuyOut(_:)`：公司的建物依蓋到的面積收購城市建物（決策 146） |
| `setLand`（schema 36） | `cells`：`[{ "row", "column", "use", "residents", "jobs" }, ...]`，順序不拘；`use` 是 `"residential"`、`"commercial"` 或 `"office"`，schema 40（決策 91）起也可以是 `"industrial"`、`"civic"`、`"leisure"`、`"agricultural"`、`"park"`（`landCell` 與 `building` 觀察的 `use` 也一樣） | `setLand(_:)` |
| `setCityBuildings`（schema 37） | `enabled`（布林值） | `setCityBuildings(_:)` |
| `setTownGrowth`（schema 37） | `enabled`（布林值） | `setTownGrowth(_:)` |
| `placeBuilding`（schema 41） | `kind`（`"house"`、`"shop"` 或 `"office"`）、`point`（`{ "x", "y" }`，建物的中心） | `placeBuilding(_:at:)` |
| `setZone`（schema 43） | `zone`（必填：`"residential"`、`"commercial"`、`"office"`、`"industrial"`、`"civic"`、`"leisure"`、`"noDevelopment"`、`"reserved"`，或 `null` 清除）、`rows`、`columns`（各是 `[first, last]`，含兩端） | `setZone(_:rows:columns:)` |
| `setWater`（schema 44） | `runs`（`[{ "row", "column", "count" }]`，水域的格，同一列連續的一段；每段 1 到 65,536 格） | `setWater(_:)`（每段展開成格） |
| `setGround`（schema 47） | `blocks`（`[{ "row", "column", "heights" }]`，1 km 區塊與它 17 × 17 個 64 m 角點的高度，公尺，逐列由北而南） | `setGround(_:)` |
| `mapGround`（schema 48） | — | `mapGround()`：世界有地面，還沒讀任何區塊；已有地面或已有軌道是 `invalidGround` |
| `sellPlacedBuilding`（schema 50） | `building`（建物的 ID） | `sellPlacedBuilding(_:)`：把公司的建物賣給城市（決策 130）；不存在是 `unknownPlacedBuilding` |
| `setLineRuns`（schema 51） | `line`、`lineRuns`（`[{ "from", "to", "times": [[到, 開], …], "days" }]`：起訖兩站在路線停站中的位置、每站當天的秒數、星期幾開（位元 0 是星期日，省略是每天）） | `setLineRuns(_:to:)`：路線照真實班次發車（決策 133）；不合的班次是 `invalidLineRuns`，路線有列車在跑是 `trainServiceActive` |

### 結果（`expect.result`）

| `result` | 其他欄位 | 意義 |
| --- | --- | --- |
| `ok` | — | 指令成功 |
| `outOfBounds` | `x`、`y` | 點在世界的範圍外；`x`、`y` 是那一點（schema 30 之前是底下的格） |
| `invalidName` | — | 名稱是空白 |
| `insufficientFunds` | `required`、`available` | 資金不足 |
| `unknownTrain` | `train` | 沒有這個 ID 的列車 |
| `trainAlreadyPlaced` | `train` | 列車已經在鐵軌上；放置不會移動列車，要先取下 |
| `trainNotPlaced` | `train` | 列車不在鐵軌上，無法取下、反向、設定 rate 或路，也無法啟動服務 |
| `invalidTrainPosition` | — | 位置不在路網的邊上（沒有這條邊，或 `offset` 不在 0…邊長），或多節列車在 `offset` 0、後方沒有足夠的鐵軌放下車身 |
| `invalidMovementRate` | — | rate 是負數 |
| `invalidContinuation` | — | 路的某一條邊不能從前一條（第一條是車頭所在的邊）進入，或 `end` 不合法（見下面「路網上的營運規則」） |
| `clockOverflow` | — | 推進後的遊戲秒超出時鐘上限（`Int64`），整批不執行。可移植整數（≤ 2^53 − 1）無法表達這個情境，目前只在 Swift 單元測試驗證 |
| `idsExhausted` | — | 這類 ID（車站或列車）已配發到最後一個（`Int.max − 1`），建造或購買整個不執行、不扣款。fixture 只能從 1 開始配發，無法走到這裡，目前只在 Swift 單元測試驗證 |
| `invalidMapSize` | `width`、`height` | 世界的範圍不支援（世界單位；目前指令不會產生） |
| `invalidTimetable` | — | 時刻表的時間倒流：某站 `arrival` 為負數或晚於 `departure`，或某站 `arrival` 早於前一站的 `departure`；或重複的週期不合法：時刻表是空的、週期小於 1，或最後一站的 `departure` 晚於下一輪第一站的 `arrival` |
| `unknownStation` | `station` | 時刻表的這一站不是存在的車站（依時刻表順序的第一個） |
| `trainServiceActive` | `train` | 列車正在執行時刻表服務：不能再啟動、設定路、反向、取下或替換時刻表，要先停止服務 |
| `trainServiceNotActive` | `train` | 列車沒有執行中的服務可以停止 |
| `noTimetable` | `train` | 列車沒有時刻表，無法啟動服務 |
| `trainNotAtFirstStop` | `train` | 列車沒有停在時刻表第一站的車站，無法啟動服務 |
| `unknownLine` | `line` | 沒有這個 ID 的路線 |
| `invalidLineStops` | — | 路線少於兩站，或同一個車站連續出現兩次 |
| `invalidTrainPerformance`（schema 25，取代 `invalidLineRate`） | — | 列車或路線的性能不合法（見下面「行駛曲線」） |
| `invalidLineDwell`（決策 207；還沒有 fixture 用到，schema 不動） | — | 路線的停站秒數不在 36…600 |
| `invalidServiceWindow` | — | 營運時間不合法：`open` 不在 0…1439，`close` 不晚於 `open`，或晚於 1800（隔天 06:00） |
| `invalidTrainsInService` | — | 某個服務等級的列車數是負數 |
| `invalidServiceDay` | — | 服務日不從分鐘 0 開始，或各段的開始時間沒有在一天內嚴格遞增 |
| `invalidHeadway` | — | 某個等級的目標班距不在 2…1440 分鐘 |
| `trainOnLine` | `train` | 列車屬於一條路線：由路線設定它的時刻表、啟動它的服務，不能手動設定時刻表、啟動或停止服務，也不能再指派一次，要先取回 |
| `trainNotOnLine` | `train` | 列車不屬於任何路線，沒有可以取回的 |
| `invalidLinePattern` | — | 服務模式的 `calls` 少於兩個、沒有嚴格遞增，或不是路線的站的索引；或新的站數會讓某個模式停靠超出最後一站 |
| `unknownLinePattern` | `pattern` | 路線沒有這個索引的服務模式 |
| `invalidTrainLength` | — | 節數不在 1…16 |
| `unknownTrackNode` | `node` | 連續路網沒有這個編號的節點 |
| `unknownTrackEdge` | `edge` | 連續路網沒有這個編號的邊 |
| `invalidTrackGeometry` | — | 點不在地圖內或高度超出 −4096…4096（schema 16 時 `z` 必須是 0），該點已有節點，邊的兩端是同一個節點（或平面上同一點），控制點在地圖外，曲線不能成為一條邊（控制點與端點重合、取樣後折返），或縱斷面不成立（負的豎曲線、兩段合計超過邊長、平坡上有豎曲線） |
| `trackNodeInUse` | `node` | 還有邊接在這個節點上，要先拆邊 |
| `trackEdgeInUse` | `edge` | 有已放置列車的車頭或車身在這條邊上，要先取下列車 |
| `trackTooSteep` | — | 邊的固定坡度超過 40‰（schema 17） |
| `invalidTrackStructure` | — | 結構物不能在兩端的高度承載鐵軌（schema 17） |
| `trackConflict` | `edge` | 新邊會在平面上與這條邊相遇（不在共用節點附近），高度差不到 512；是編號最小的一條（schema 17） |
| `trackTooClose` | `edge` | 新邊會在高度差不到 512 的地方離這條邊不到 256（4 公尺），而且不是從共用的節點分開的那一段；是編號最小的一條（schema 29，見下面「線間距」） |
| `tracksWouldBeTooClose` | `edges`（`[a, b]`） | 拆掉這條邊會留下兩條太近的邊（下面「線間距」）：依序第一對，編號小的在前（schema 29） |
| `trackEdgeHasPlatform` | `edge` | 有車站的月台在這條邊上，要先移除月台（schema 17） |
| `invalidPlatform` | — | 月台不在邊內、不是平的、長度不為正、與同一條邊上的月台重疊，或要移除的月台不存在（schema 17） |
| `trackReserved` | `train` | 交通控制開啟時，這台列車（編號最小的一台）持有指令需要的軌道：新的路或放置要取得的預約範圍，或要拆除、改變的鐵軌（schema 19） |
| `trainsShareTrack` | `trains`（`[a, b]`） | 開啟交通控制時，兩台列車需要同一段軌道：`b` 是依 ID 第一台與前面某台相交的列車，`a` 是與它相交的最小編號（schema 19） |
| `invalidStationDemand` | — | 車站每天的旅次不在 0…1,000,000（schema 20） |
| `stationDemandFromLand` | — | 土地決定經營模式的運量時不能設定車站的需求（schema 36，決策 73） |
| `invalidLand` | — | 土地有一格在世界外、重複、數量為負或超過 100,000，或居民與就業都是 0（schema 36）；schema 40 起公園以外的格才是這樣，公園則是有居民或就業（決策 91） |
| `buildingOverlaps` | `building` | 新建物會和這棟玩家建物重疊（schema 41，決策 92） |
| `buildingOnTrack` | `edge` | 新建物離這條邊的軌道中心線不到 128（2 m）（schema 41） |
| `buildingOnStation` | `station` | 新建物離這座車站的點不到 128（schema 41） |
| `invalidZoneArea` | — | 要劃分區的矩形超出世界，或一邊超過 128 格（schema 43，決策 98） |
| `invalidTerrain` | — | 水域的格在世界外、列了兩次、上面有土地，或世界的土地是按需展開的（schema 44，決策 105） |
| `invalidGround` | — | 地面高度沒有區塊，或區塊在世界外、列了兩次、已經讀過（schema 47，決策 124） |
| `groundNotLoaded` | — | 有地面的世界在沒讀過的區塊蓋節點或邊（schema 48，決策 124） |
| `trackOverWater` | — | 強制的地面或高架經過水，或自動的邊某一段在水上卻當不了橋（離水 4 m 以上）或隧道（水下 10 m 以下）（schema 48） |
| `structureTooHigh` | — | 高架或橋高於地面超過 64 m（schema 48） |
| `onWater` | `row`、`column` | 玩家建物蓋在水上，或要劃分區的矩形每一格都是水（schema 44，決策 105）；指名第一格水（依列、行） |
| `needsShore` | — | 漁人碼頭（`wharf`）或遊艇港（`marina`）沒有蓋在岸邊：正方形下面要同時有水和陸地（schema 45，決策 111） |
| `onSteepSlope` | `row`、`column` | 玩家建物蓋在陡坡上，或要劃分區的矩形沒有能劃的格而第一格是陡坡（schema 46，決策 115）；指名那一格 |
| `invalidFareRules` | — | 票價規則不成立：票價不在 0…1e9、沒有段或超過 64 段、第一段不從 0 起、段之間有缺口、`to` 小於 `from`、最後一段之外沒有終點、最後一段有終點，或距離超過 1e7 m（schema 22） |

### 觀察（`observe.type`）

觀察透過 GameCore 的公開唯讀查詢回答，不屬於指令，也不能寫在 `command.type`。`expect` 的形式由觀察種類決定，種類不符或同時寫了兩種答案（例如 `conflicts` 配 `tracks`，或 `conflicts` 與 `tracks` 並列）必須報錯。

| `type` | 其他欄位 | `expect` | GameCore 查詢 |
| --- | --- | --- | --- |
| `train` | `train` | `{ "position": {...}, "movement": {...} }`（形式同最終狀態） | `train(id:)` |
| `stationStops` | `train` | `{ "stations": [id, ...] }` | `stationsStoppedAt(by:)` |
| `wholeTrainStops` | `train` | `{ "stations": [id, ...] }` | `stationsBesideWholeTrain(_:)` |
| `timetable` | `train` | `{ "timetable": [{ "station", "arrival", "departure" }, ...] }` | `train(id:)?.timetable` |
| `execution` | `train` | `{ "execution": { "type", ... } }`（見上面「服務」） | `train(id:)?.execution` |
| `serviceLevel` | `line`、`gameMinutes` | `{ "level": "peak" }`，停止營運或沒有這條路線時是 `"closed"` | `serviceLevel(of:at:)` |
| `lineJourney` | `line`，可加 `pattern` | `{ "found": true, "journey": {...} }` 或 `{ "found": false }` | `lineJourney(_:pattern:)` |
| `lineMaximumTrains` | `line`，可加 `pattern` | `{ "found": true, "trains": n }` 或 `{ "found": false }` | `lineMaximumTrains(_:pattern:)` |
| `lineTrainsInService` | `line`、`level`，可加 `pattern` | 與 `lineMaximumTrains` 相同 | `lineTrainsInService(_:at:pattern:)` |
| `lineHeadway` | `line`、`level`，可加 `pattern` | `{ "found": true, "minutes": n }` 或 `{ "found": false }` | `lineHeadway(_:at:pattern:)` |
| `lineSegmentLoads` | `line`、`level` | `{ "found": true, "loads": [n, ...] }` 或 `{ "found": false }` | `lineSegmentLoads(_:at:)` |
| `occupancy` | `train` | `{ "resources": [資源, ...] }` | `occupiedResources(of:)` |
| `conflicts` | — | `{ "conflicts": [{ "resource", "trains": [id, ...] }, ...] }` | `occupancyConflicts()` |
| `parallelTracks` | `from`、`to`（車站 ID） | `{ "tracks": n }` | `parallelTracks(between:and:)` |
| `trackEdge` | `edge` | `{ "found": true, "edge": { "from", "to", "length" } }` 或 `{ "found": false }` | `trackEdge(_:)` |
| `edgeLocation` | `edge`、`direction`、`distance` | `{ "found": true, "location": { "x", "y", "z", "dx", "dy" } }`，沒有這條邊或距離不在 0…邊長時是 `{ "found": false }` | `trackGeometry(of:)` 的 `location(at:going:)` |
| `transitions` | `edge`、`direction` | `{ "transitions": [行進方向, ...] }`，依邊的編號遞增 | `transitions(after:)` |
| `pathToNode` | `from`（列車位置）、`node` | `{ "found": true, "path": [行進方向, ...] }` 或 `{ "found": false }` | `route(from:to:)`（以 `TrackNodeID` 為目的地） |
| `bodyPath` | `train` | `{ "points": [點, ...] }`，從車頭到車尾 | `bodyPath(of:)` |
| `edgePose` | `edge`、`direction`、`distance` | `{ "found": true, "pose": 姿態 }`，與 `edgeLocation` 相同的條件下是 `{ "found": false }` | `trackGeometry(of:)` 的 `location(at:going:)` |
| `edgeAlignment` | `edge` | `{ "found": true, "alignment": { "structure", "segments": [分段, ...], "steepest": { "rise", "run" } } }` 或 `{ "found": false }`；`steepest` 是朝 `to` 端的最陡坡度 | `trackAlignment(of:)` |
| `tunnelPortals` | — | `{ "nodes": [編號, ...] }`，依編號遞增 | `isTunnelPortal(_:)` |
| `trackPlatformsAlongTrain` | `train` | `{ "trackPlatforms": [{ "station", "edge", "start", "end" }, ...] }`，沿鐵軌的順序 | `trackPlatformsAlongWholeTrain(_:)` |
| `platformLevels` | `station` | `{ "levels": [{ "edge", "start", "end", "height", "structure" }, ...] }`，依該站的順序 | `railwaySnapshot()` 的 `platforms` |
| `pathToStation`（schema 18） | `from`（列車位置）、`station`，可加 `cars`（1…16，省略是 1） | `{ "found": true, "trainPath": 路徑 }` 或 `{ "found": false }` | `path(from:toStation:length:)`（`length` = (`cars` − 1) × 1024） |
| `reservation`（schema 19） | `train` | `{ "resources": [資源, ...] }` | `reservedResources(of:)` |
| `heldResources`（schema 19） | `train` | `{ "resources": [資源, ...] }` | `heldResources(of:)` |
| `routeHolder`（schema 19） | `train` | `{ "found": true, "train": id }` 或 `{ "found": false }` | `trainHoldingRoute(of:)` |
| `passengerTrip`（schema 20） | `from`、`to`（車站 ID） | `{ "found": true, "trip": 旅次 }` 或 `{ "found": false }` | `passengerTrip(from:to:)` |
| `demand`（schema 20） | `from`、`to`（車站 ID） | `{ "daily": n, "hourly": [24 個整數，0 時起] }` | `dailyDemand(from:to:)`、`hourlyDemand(from:to:)` |
| `waitingPassengers`（schema 20） | `station` | `{ "groups": [等車的一組, ...] }` | `waitingPassengers(at:)` |
| `passengerLedger`（schema 20） | `station` | `{ "ledger": 守恆稽核 }` | `passengerLedger(of:)` |
| `riders`（schema 21） | `train` | `{ "riders": [車上的一組, ...] }` | `riders(of:)` |
| `tripFare`（schema 22） | `from`、`to`（車站 ID） | `{ "found": true, "fare": n }` 或 `{ "found": false }` | `tripFare(from:to:)` |
| `accounts`（schema 22） | — | `{ "accounts": 帳 }` | `accounts` |
| `financeReport`（schema 22） | `period`（`"day"`、`"week"`、`"month"`、`"year"`） | `{ "report": 報表 }` | `financeReport(_:)` |
| `serviceTimes`（schema 24） | `train` | `{ "found": true, "times": 服務時刻 }`，沒有服務（或沒有這台列車）時 `{ "found": false }` | `train(id:)?.times` |
| `lateness`（schema 24） | `train` | `{ "found": true, "lateness": 秒 }`（負數是早到），沒有服務（或沒有這台列車）時 `{ "found": false }` | `lateness(of:)` |
| `landCatchment`（schema 36） | `station` | `{ "found": true, "landTotals": { "residents", "jobs" } }`，沒有這座車站時 `{ "found": false }` | `landCatchment(of:)` |
| `landCell`（schema 36） | `row`、`column` | `{ "found": true, "landCell": { "row", "column", "use", "residents", "jobs" } }`，那一格沒有人住或工作時 `{ "found": false }` | `land.cell(row:column:)` |
| `landValue`（schema 39） | `row`、`column` | `{ "found": true, "landValue": { "value", "base", "servicePremium", "accessPremium", "station" } }`：那一格的地價（美分／m²）、三個分項與決定價格的車站（沒有時 `null`）；世界外的格 `{ "found": false }` | `landValue(row:column:)` |
| `townGrowth`（schema 38） | `station` | `{ "found": true, "townGrowth": { "base", "lastGrowth", "lastService", "lastReached" } }`：城鎮成長的起點、上次成長（千分比）、上一天的服務比例（千分比）與可達車站數；成長沒看過這一站時 `{ "found": false }` | `townGrowth(of:)` |
| `placedBuilding`（schema 41） | `building` | `{ "found": true, "placedBuilding": { "id", "kind", "x", "y" } }`：玩家建物的種類與中心；沒有這棟時 `{ "found": false }` | `placedBuilding(id:)` |
| `buildingSale`（schema 50） | `building` | `{ "found": true, "buildingSale": { "landRight", "land", "buildingBookValue", "occupants", "capacity", "building", "price", "bookValue" } }`：現在出售這棟的售價與它的每一步（決策 130），美分；沒有這棟時 `{ "found": false }` | `saleQuote(of:)` |
| `zone`（schema 43） | `row`、`column` | `{ "found": true, "zone": "commercial" }`：那一格的分區；沒有分區時 `{ "found": false }` | `zones.zone(row:column:)` |
| `water`（schema 44） | `row`、`column` | `{ "water": true }`：那一格是不是水 | `isWater(row:column:)` |
| `groundHeight`（schema 47） | `point`（`{ "x", "y" }`） | `{ "found": true, "groundHeight": n }`：那一點的地面高度（世界單位）；沒有讀過任何地面的世界處處是 0；世界外或沒有讀過的區塊 `{ "found": false }` | `groundHeight(at:)` |
| `building`（schema 37） | `row`、`column` | `{ "found": true, "building": { "id", "kind", "use", "density", "residents", "jobs" } }`：那一格的建物（`kind` 是 `"city"` 或 `"existingStock"`，`density` 1 到 4）與它在那一格容納的居民、就業；沒有建物時 `{ "found": false }` | `buildings.building(row:column:)`、`buildingCapacity(row:column:)` |

列車規則（完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 14、29）：

- 新購列車是 `unplaced`。放置、取下、反向都免費。
- `placeTrain` 的檢查順序：`unknownTrain` → `trainAlreadyPlaced` → `invalidTrainPosition`。`unplaceTrain`、`reverseTrain`：`unknownTrain` → `trainNotPlaced`。
- `advance` 推進時間；rate 為 0 的列車不會移動。每一秒（一個基本步長）依列車 ID 順序讓每台列車走它這一秒的份：一分鐘裡的第 `s` 秒（從 0 起）走 `⌊rate·(s + 1)/60⌋ − ⌊rate·s/60⌋` 單位，整分鐘加起來正好是 `rate`（決策 15、37）。
- `setTrainMovementRate` 的檢查順序：`unknownTrain` → `trainNotPlaced` → `invalidMovementRate`。`reverseTrain` 清空路、保留 rate；`unplaceTrain` 把 movement 重設為 idle。
- 列車有 1 到 16 節，新購的是 1 節，車身長 (節數 − 1) × 1024。`setTrainCars` 只能在列車不在軌道上時設定：`unknownTrain` → `invalidTrainLength` → `trainAlreadyPlaced`（決策 27）。

連續軌道規則（完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 29）：

- `buildTrackNode`：點必須在地圖內（`0 <= x < 寬 × 1024`、`0 <= y < 高 × 1024`）、在地面（`z` 為 0），而且那裡還沒有節點；否則是 `invalidTrackGeometry`，接著才是 `idsExhausted`。免費。
- `buildTrackEdge` 的檢查順序：`unknownTrackNode`（先 `from` 再 `to`）→ `invalidTrackGeometry` → `idsExhausted` → `insufficientFunds`。費用是鐵軌的費用乘上邊長的格數（除以 1024 無條件進位，至少 1）。
- 長度：直線是 `round(√(dx² + dy²))`。三次曲線取樣 N 段，N 是 8…1024 之間最小的 2 的冪次，使 64N 不小於控制多邊形的長度（`|c1 − p0| + |c2 − c1| + |p3 − c2|`，各自四捨五入）；第 i 點是 `((N−i)³·p0 + 3(N−i)²i·c1 + 3(N−i)i²·c2 + i³·p3) ÷ N³` 四捨五入（一半進位）；去掉連續重複的點；長度是每段 `round(√(dx² + dy²))` 的總和。相鄰兩段的夾角達 90° 以上（尖點）時拒絕。
- 位置：`edgeLocation` 找到距離所在的一段，在段內以 `(b − a) × 段內距離 ÷ 段長` 四捨五入（一半進位）內插；方向是那一段的方向（恰好在取樣點時取之後那一段，終點取最後一段）；`backward` 從 `to` 端量起、方向相反。
- 相接：只有共用節點的邊才會相接。在一個節點上，兩個邊端離開節點的方向相反、而且叉積的絕對值不超過負內積的 1/16 時，列車可以從一邊通往另一邊；`transitions` 依邊的編號遞增列出。在平面上交叉、但沒有共用節點的邊，不相接也不共用資源。
- 列車沿 `edges` 移動，每條邊有自己的長度：恰好走到邊的終點時停下、不看下一項；還有距離時，下一條邊要在當下存在並與剛走完的邊相接才進入，否則停在終點等待，剩下的距離作廢，下一項不消耗；之後每一步重新嘗試，鐵軌補回後自動續行。在路的最後一條邊上走到 `end`（schema 18）就停。`setTrainPath` 整份檢查後替換（`cursor` 歸 0，`end` 一起替換），檢查順序：`unknownTrain` → `trainNotPlaced` → `trainServiceActive` → `invalidContinuation`；空陣列是清除（包括 `end`）；`reverseTrain` 也清除 `end`。
- `pathToNode`：從列車所在邊的終點出發、第一次到達 `node` 為止，總長最短；同樣最短時，在每個節點依邊的編號從起點逐步比較，取最先的一條。不會立即折返。
- 車身：`trailEdges` 由放置時從車頭所在邊的起點往回走（分岔時選編號最小、而且能通往前一條邊的邊）得到，移動時跟著車頭走過的邊，反向時車頭移到車尾、車身沿同一段鐵軌往原車頭延伸。
- 佔用：車頭與車尾之間經過或到達的每個節點，以及車身有一部分嚴格落在其中的每條邊；1 節的列車在節點時是那個節點，在邊的中間時是那條邊。
- `removeTrackEdge`：`unknownTrackEdge` → `trackEdgeInUse` → `trackEdgeHasPlatform`（schema 17）→ `trackReserved`（交通控制下，schema 19）→ `tracksWouldBeTooClose`（schema 29）；`removeTrackNode`：`unknownTrackNode` → `trackNodeInUse`。拆除免費、不退款。

立體鐵路規則（schema 17，完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 30）：

- 節點的高度 `z` 在 −4096…4096；地面是 0。邊的長度仍是水平里程，移動、路徑與佔用都不讀高度。
- 高度：R 是兩端的高差、L 是長度、T₀、T₁ 是兩端的豎曲線、D = 2L − T₀ − T₁。從 `from` 端量起 s 處比 `from` 高：`s < T₀` 時 `R·s² / (T₀·D)`；`s > L − T₁` 時 `R·(T₁·D − (L − s)²) / (T₁·D)`；其他 `R·(2s − T₀) / D`；各自四捨五入（一半進位）一次。坡度是這條規則的精確斜率：`2R·s / (T₀·D)`、`2R·(L − s) / (T₁·D)` 或 `2R / D`，約成最簡分數。`edgePose` 的高度與坡度不在取樣點之間內插。
- `buildTrackEdge` 的檢查順序：`unknownTrackNode` → `invalidTrackGeometry` → `trackTooSteep`（`2|R| × 1000 > 40 × D`）→ `invalidTrackStructure` → `trackConflict` → `trackTooClose`（schema 29）→ `idsExhausted` → `insufficientFunds`。費用是鐵軌的費用乘上結構物的係數（地面 1、高架 3、橋 4、隧道 5）再乘上格數。
- 結構物的高度帶（只看兩端，高度沿邊單調）：`surface` 是 |z| ≤ 128，`elevated`、`bridge` 是 z ≥ 0，`tunnel` 是 z ≤ 0。
- 淨空：兩條邊在平面上相交、端點落在另一條上或共線重疊的每一處，除了兩條邊共用的節點 1024 以內（兩端各自從那個節點量起），一條邊在相遇點的最低高度必須比另一條的最高高度高至少 512；否則是 `trackConflict`。相遇點在每一段上的里程是那一段兩端里程之間的線性內插，四捨五入（一半進位）。同一高度的交叉要共用節點（平面交叉），那個節點是兩方共用的資源。
- 線間距（schema 29，Stage F2，ARCHITECTURE 決策 52）：兩條邊在高度差不到 512 的地方，中心線在平面上至少相距 256（4 公尺），比這近的兩點沿著軌道必須相距不超過 32768（同一個交會點分開的軌道）。檢查點是每條邊從 `from` 端起每 64 一個，加上 `to` 端（位置是取樣折線上的內插，四捨五入；高度照縱斷面）。一個檢查點離另一條邊的某一段取樣折線不到 256（到那一段最近的點：端點，或垂足），而且另一條邊在那個最近點（垂足的里程是那一段兩端里程的內插，四捨五入）的高度和檢查點的高度差不到 512，這兩點就「太近」。兩點沿軌道的距離是從檢查點沿它的邊到一端、沿路網最短的路（不管邊相不相接、往哪個方向）到另一條邊的一端、再沿那條邊到最近點；共用的節點距離是 0。兩條邊互相檢查；太近而沿軌道超過 32768（或沒有軌道相連）就是 `trackTooClose`，`trackConflict` 先檢查。拆邊會讓兩條留下的邊變成這樣時是 `tracksWouldBeTooClose`（在 `trackReserved` 之後）。F2 之前的存檔可以留著太近的邊對（`spacingExemptions`，見 ARCHITECTURE 決策 52）；golden 的世界都是指令蓋出來的，不會有，所以最終狀態沒有這個欄位。
- 隧道口：同時有隧道的邊與非隧道的邊接在上面的節點。
- 月台：`addTrackPlatform` 的檢查順序 `unknownStation` → `unknownTrackEdge` → `invalidPlatform`（`0 <= start < end <=` 邊長、兩端高度相同、與同一條邊上任何車站的月台不重疊，端點相接可以）；`removeTrackPlatform`：`unknownStation` → `invalidPlatform`。免費。車頭在月台的邊上、車身不離開那條邊，而且車頭到車尾都在月台的起訖之間（含端點）時，`trackPlatformsAlongTrain` 列出它。月台的兩端也是那條邊的 span 分界（Stage S3A 的等分再切開），所以整列停在月台上的列車只佔用月台內的 span。

路網上的營運規則（schema 18，完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 31）：

- 停車位置：車頭停在行進方向上月台的末端，車身向後。沿 `forward` 是 `offset = end`，沿 `backward` 是 `offset = 邊長 − start`。只有不比列車短的月台（`end − start >=` 列車長度，(`cars` − 1) × 1024）才算，所以走到停車位置時整列車都在那個月台上。
- `pathToStation`：從車頭所在的位置到該站某個停車位置、總距離最短的路；距離是 `(邊長 − offset) +` 中間每條邊的長度 `+` 最後一條上的 `end`（只在車頭所在的邊上時是 `end − offset`）。同樣短時逐步比較選擇：同一條行進方向上前方的停車位置在前（依里程），轉向在後、依邊的編號遞增。不立即折返。起點不在路網上、車站不存在、沒有夠長的月台或到不了時是 `{ "found": false }`；已在停車位置時是沒有 `traversals`、距離 0 的路。
- 停站（`stationStops`）：路走完（沒有剩下的邊，車頭在 `end`；沒有 `end` 時在邊的終點），而且車頭所在的邊上有該站的月台、車頭的里程在它的起訖之間（含兩端）。只看車頭所在的那一條邊。`wholeTrainStops` 另外要求整列車都在同一個月台內。要讓放在月台上的列車停站，給它一條在原地結束的路：`setTrainPath` 以 `path: []` 與 `end` 為目前的 `offset`（在邊的終點時省略 `end`）。
- `setTrainPath` 的 `end`：在最後一條邊上 `0 <= end <` 邊長；有剩下的邊時 `end >= 1`；沒有剩下的邊時不能在車頭後面（`end >= offset`）。否則是 `invalidContinuation`。
- 服務與路線出發時的路就是 `pathToStation` 的結果，寫成 `edges` 與 `end`；距離 0 表示已停在那一站。`reverse` 的停靠先原地折返（與 `reverseTrain` 相同），再讓列車的路在原地結束（`end` 是新的車頭位置），之後照常求路。
- `lineJourney` 從路網的停車位置出發時，每一段是 `pathToStation` 的路，秒數是路線的性能走完 `distance` 的最少整秒（schema 25）；每段之後列車在停車位置，車身沿走過的路；到最後一站原地折返。
- `removeTrackPlatform`：在 `invalidPlatform` 之後，有服務正在用這個月台時是 `trainServiceActive`（編號最小的列車）：等待中的服務停在這一站、車頭在這個月台上，或行駛中的服務前往這一站、路的最後一條邊就是這個月台的邊。

交通控制與進路預約規則（schema 19，完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 32）：

- 新世界的交通控制是關閉的，行為與 schema 18 完全相同，沒有列車有預約。
- 列車的路：之後能進入的邊，停在最後一條的 `end`（沒有 `end` 或路斷掉時是那條邊的終點；沒有剩下的邊時是自己那條邊的 `end` 或終點）。路的長度為 0 時列車站著。
- 預約範圍：從車尾現在的位置沿車身與路一直到路的終點，這一整段依佔用的規則碰到的資源（碰到的每個節點；和這一段有一個嚴格落在邊的兩端之間的共同點的每個 span，所以落在 span 分界上時兩邊都算），再加上它的限界節點。
- 限界：節點上一條邊的端點，若這個節點上還有另一條邊的端點不和它相通，就是限界端；列車（車身或預約範圍）在這條邊上有一點離這個節點不到 1024 時，也持有這個節點。只存在於路網。
- 持有 = 佔用 ∪ 限界 ∪ 預約（`heldResources`）。取得預約時和其他列車的持有有交集就被拒絕或等待，阻擋者是編號最小的一台。
- 取得：`placeTrain`、`reverseTrain`、`setTrainContinuation`、`setTrainPath`、服務的出發、路線的派車與開啟交通控制，一次取得整個預約範圍，取代舊的預約；路的長度為 0 時預約是 `[]`。被拒絕的指令回報 `trackReserved`，錯誤順序排在既有的檢查之後。服務的出發被擋時什麼都不改（也不折返），下一個基本步長再試；路線的列車取不到時不就緒，不派出、不改 `lastDispatch`。派出的列車在同一段立刻出發。
- 解除：列車走到路的終點的那一步移動之後、`unplaceTrain`、關閉交通控制。`setTrainMovementRate`（包括 0）與 `stopTrainService` 不動預約。
- 通過後釋放（Stage U，ARCHITECTURE 決策 55，schema 不變）：列車每次移動之後，預約只留下它從現在的位置還需要的那一段（也就是上面的預約範圍），車尾離開的軌道在同一步釋放，下一個基本步長起別的列車就能取得；等待中的出發在它需要的軌道空出來的那一秒重試，所以以分鐘推進和逐秒推進結果相同。
- 基礎設施：交通控制開啟時，`removeTrackEdge`（預約了那條邊的 span）、`addTrackPlatform` 與 `removeTrackPlatform`（持有那條邊的 span）、`buildTrackEdge`（持有新邊一端的節點，或那個節點上某條邊離它不到 1024 的 span，檢查排在 `idsExhausted` 之後、扣款之前）回報 `trackReserved`。
- `setTrafficControl` 開啟時依 ID 為每台已放置的列車算出它應有的持有，任兩台相交（或互相妨礙，見下）就是 `trainsShareTrack`，世界不變；關閉一定成功並清除所有預約。
- 妨礙（Stage F2b，ARCHITECTURE 決策 53，schema 不變）：兩條不同的邊上，同一高度（高差不到 512）、平面上不到 256 的兩點，沿軌道相距超過 512（或沒有軌道相連）時，兩點所在的 span 互相妨礙（量法同上面「線間距」，點落在 span 分界上時兩邊的 span 都算）。交通控制下，需要的軌道與別台持有的軌道相同或互相妨礙時就是 `trackReserved` / `trainsShareTrack`；`heldResources`、`reservation`、`occupancy` 只列列車自己的軌道。交通控制下拆邊會讓兩台已持有的軌道變成互相妨礙時是 `trackReserved`（依 ID 第一對的較小編號），在 `trackReserved`（預約了那條邊）之後、`tracksWouldBeTooClose` 之前。
- `routeHolder`：服務停在某站、排定出發已到時，或路線的列車就緒只差預約、路線該派車時，第一個出發的預約範圍被哪台列車持有（編號最小的一台）；其他情況（包括交通控制關閉）是 `{ "found": false }`。

車站需求與乘客規則（schema 20，完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 34）：

- 新世界的車站都沒有需求，行為與 schema 19 完全相同。`setStationDemand` 免費，檢查順序 `unknownStation` → `invalidStationDemand`；`null` 清除需求，已經在等的人留下。
- 旅次（`passengerTrip`）：編號最小、同時停起點與迄點的路線；方向依兩站在它的 `stops` 裡第一次出現的索引（迄點在後是 `outbound`）。同一站或沒有這樣的路線是 `{ "found": false }`。
- 每天的旅次（`daily`）：起點的 `dailyTrips` 分給它有旅次可到、而且 `dailyTrips` 大於 0 的車站，比例是那些車站的 `dailyTrips`，用最大餘數法（整數部分，剩下的依餘數由大到小各加 1，平手給站號小的）。
- 每小時的旅次（`hourly`）：一天的旅次依權重 `P[h] × D_o[h] × A_d[h]` 以最大餘數法分到 24 小時（平手給較早的小時）。`P` 是 `100, 100, 100, 100, 100, 100, 720, 1500, 1800, 1500, 800, 820, 840, 860, 880, 900, 1500, 1500, 1800, 1500, 1000, 1020, 1040, 100`；`D_o` 是起點類型的出發曲線、`A_d` 是迄點類型的到達曲線，都是 `1 + a·exp(−½((h − μ)/σ)²)` 乘上 24 ÷ 一天的合計、再乘 1000 四捨五入（`Math.round`）：住宅出發與辦公到達 `a = 0.6, μ = 8, σ = 1.15`；住宅到達與辦公出發 `μ = 18`；商業出發 `0.42·g(14, 2.4) + 0.5·g(19, 1.8)`、到達 `0.42·g(13, 2.4) + 0.5·g(18, 1.8)`；景點出發 `0.75·g(16, 2.1)`、到達 `0.75·g(11, 2.1)`。
- 釋出：每個基本步長（從分鐘 `T` 到 `T + 1`）一開始、在派車之前，每一對依起點、再依迄點的順序，把 `(60 − m)·R_h + m·R_{h+1}` 加到自己的餘數（`h`、`m` 是 `T` 在一天中的小時與分，`R_{h+1}` 在 23 時是 0 時的），餘數整除 3600 的人數在這一分鐘釋出，其餘留下。
- 排隊：釋出的人在起點成為一組（這一分鐘、這個迄點、坐的路線與方向），排在最後；車站等車的總數最多 4000，放不下的離開（`overflowed`）。
- 路線刪除或改停靠後，路線不再以那個方向載去迄點的組離開（`abandoned`），其他組的順序不變。
- 每一站 `released = waiting + overflowed + abandoned`。

時刻表規則（完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 19）：

- 新購列車的時刻表是 `[]`。`setTrainTimetable` 整份替換，`[]` 清除；免費，列車放置與否都可以。
- 時間從 0 起不倒流：每一站 `0 <= arrival <= departure`，而且 `departure <= 下一站的 arrival`。允許相等（停留 0 分鐘、在前一站離開的同一分鐘到達）、重複的車站、沒有月台的車站與已經過去的時間。不檢查路線、行駛時間或列車位置。
- 重複的時刻表（決策 21）：`repeat` 為 `every` 時，時刻表至少要有一站、週期至少 1 分鐘，而且重新開始時時間不倒流：最後一站的 `departure` 不晚於第一站的 `arrival` 加上週期（兩者可以相等）。`once` 的時刻表沒有這些限制。設定時刻表同時設定它的重複方式，`[]` 與 `once` 清除兩者。
- 檢查順序：`unknownTrain` → `invalidTimetable`（時間與週期）→ `unknownStation`（依時刻表順序第一個不存在的車站）。被拒絕時時刻表、週期與世界完全不變。
- 時刻表不影響任何其他狀態：放置、取下、反向、`setTrainMovementRate`、`setTrainPath` 與 `advance` 都保留它；沒有啟動服務時，它不會讓列車出發、停留、求路或改變 rate。`train` 觀察只回答位置與 movement；時刻表以 `timetable` 觀察讀取。服務執行中，`setTrainTimetable` 在 `unknownTrain` 之後先檢查 `trainServiceActive`。

服務規則（完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 20、21）：

- `startTrainService` 的檢查順序：`unknownTrain` → `trainServiceActive` → `noTimetable` → `trainNotPlaced` → `trainNotAtFirstStop`（列車必須依上面的停站規則停在第一站的車站；共用月台時包含即可）。成功後是第 0 站的 `waiting`，其他都不變；從第 0 站開始，不跳站。`once` 的時刻表在第 0 輪（即使時間都已過去）；`every` 的時刻表在第一站出發時刻不早於目前時間的第一輪（剛好等於也算），若連最後一個時刻放得下的一輪都已過去，就是那一輪。`stopTrainService`：`unknownTrain` → `trainServiceNotActive`，只把服務變成 `inactive`，時刻表、週期、位置、rate 與 continuation 都保留。
- 服務依時刻表順序執行：`once` 跑一次；`every` 跑完最後一站後接著跑下一輪的第 0 站，直到某一輪的時刻超出遊戲分鐘的上限（`Int64`）為止。服務不改 rate，只在 `reverse` 為 `true` 的站折返。
- 每個基本步長（分鐘 `T` → `T + 1`）依序是：出發（`T`）→ 移動 → 時間 +1 → 到達（`T + 1`），每一段都依列車 ID 順序處理。
  - 出發：`waiting` 且該站在該輪的 `departure <= T` 的服務離開。`reverse` 為 `true` 的站先讓列車在原地折返（與 `reverseTrain` 相同），之後的處理從折返後的位置開始。下一個停靠是同一輪的下一站；最後一站之後，`every` 的時刻表是下一輪的第 0 站（那一輪的時刻放得下時）。沒有下一個停靠（`once` 的最後一站，或最後一輪的最後一站）：服務變成 `inactive`，列車留在原地（有 `reverse` 時已折返）。否則以 `routeToStation` 的同一個規則求路到下一個停靠的車站：空路徑表示已停在那一站（重複的車站、共用月台、回到起點的重複時刻表），立即成為那一站的 `waiting`，若它的出發也已到就在同一段繼續；非空路徑成為 continuation（`cursor` 0），服務成為 `travelling`；沒有路就維持 `waiting`，**也不折返**，之後的步長再試（屆時再折返一次）。每台列車在一個出發段最多離開時刻表站數那麼多站：`once` 的時刻表全部，`every` 的最多一整輪，剩下的在下一步繼續。
  - 到達：`travelling` 的列車若停在該站的車站，就成為該站的 `waiting`。
  - 因此列車不會早於排定出發時刻離開，也不另加停留：早到的等到出發時刻，晚到的下一個步長就走；在某一步到達的列車最早在下一步離開。Stage W2c 起，排定的 `arrival` 決定這一段行駛的時間（見下面「行駛曲線」），所以準時出發的列車準時到達，不會早到。
- 服務執行中，`setTrainPath`、`reverseTrain`、`unplaceTrain` 在 `unknownTrain` → `trainNotPlaced` 之後是 `trainServiceActive`（`setTrainPath` 早於 `invalidContinuation`）；`setTrainMovementRate` 照常可用。行駛中前方鐵軌被拆時照移動規則等待，不重新求路。
- 一次 `advance` 推進多個 tick 與逐 tick 推進的結果相同，也不會跳過任何出發時刻。

行駛曲線（schema 25，Stage W2c，完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 40）：

- **性能（performance）**：寫成預設的名稱 `"standard"`、`"metro"`、`"local"`、`"express"`、`"semiExpress"`、`"ordinary"`、`"highSpeed"`、`"dieselRailcar"`、`"dieselExpress"`、`"forestRailway"`、`"tiltingTaroko"`、`"tiltingPuyuma"`、`"pushPull"`、`"emu3000"`（值見 `TrainPerformance`），或物件 `{ "acceleration", "braking", "topSpeed" }`，另外可以有 `"alternativeAcceleration"`、`"alternativeBraking"` 與 `"coast": { "deceleration", "speedRatio" }`。加速度、減速度、惰行的減速度以千分之一 km/h／秒計，最高速度以 km/h 計，速度比以千分之一計。等於某個預設時，寫入端寫成它的名稱（同值時取上面清單裡最先的）；讀取端兩種都接受，指令裡照原樣讀取，是否合法由 GameCore 判定。
- 合法的性能：每個加速度、減速度與最高速度都在 1 到 2^20；有惰行時，它的減速度在 1 到 2^20 且小於 `braking`，速度比在 0 到 999。新購的列車與新路線是標準性能（`standard`：1500、2500、110）。
- `setTrainPerformance` 的檢查順序：`unknownTrain` → `trainServiceActive`（服務執行中不能換）→ `invalidTrainPerformance`。`setLinePerformance`：`unknownLine` → `invalidTrainPerformance`。
- 單位：64 單位一公尺（1024 單位是 16 公尺），1 km/h 是每秒 160/9 單位。曲線是 Railway 參考的 `buildProfile`（Stage W1，`RunningCurve`）：加速、等速、有惰行時惰行、減速到停；位置是曲線在那一刻的距離，無條件捨去到整數單位。
- 列車離開一站（`travelling` 開始）時得到一段行駛（`run`）：排定的時間 T 是下一站在該輪的 `arrival` 減這一站的 `departure`（秒）。T 在 1 到 4294967 而且列車的性能做得出 T 秒的曲線時，這一段走 T 秒；否則走性能做得出曲線的最少整秒（盡快跑）；連最少的也沒有時沒有行駛曲線，列車照 rate 移動。所以晚出發的列車整段往後移、晚到同樣多；排得太緊的一段以最少的秒數跑完而晚到。
- 跟著行駛曲線時，每一秒走曲線在這一秒結束與開始時的距離差（rate 只要大於 0；rate 為 0 不動）。被擋住（rate 為 0，或前方鐵軌被拆）而在這一步結束時剩下的路比曲線剩下的長時，丟掉這段行駛；之後 rate 大於 0、還有路、而且能往前走 1 單位時，從停止狀態以最少的整秒重新出發，走剩下的路。
- 路線的性能決定路線的時刻表給每一段的時間；列車的性能決定它跑不跑得完：做得到時照時刻表的時間跑，做不到時以自己的最少秒數跑而晚到。

路線規則（完整說明見 [docs/ARCHITECTURE.md](../docs/ARCHITECTURE.md) 決策 22）：

- 路線是計畫資料：不移動、不求路、不排班任何列車。新路線的營運時間是 06:00–24:00（`{ "type": "hours", "open": 360, "close": 1440 }`），性能是標準性能，各等級都是 0 台。
- 檢查順序：`createLine` 是 `invalidName` → `invalidLineStops` → `unknownStation`（第一個不存在的車站）→ `idsExhausted`；其他路線指令先檢查 `unknownLine`，再檢查自己的值；`setLineStops` 的 `unknownStation` 在 `invalidLineStops` 之後。
- 新世界的服務日：0 起低峰、420 起尖峰、600 起離峰、960 起尖峰、1200 起離峰、1260 起低峰。
- `serviceLevel`：營運時間內是服務日在那一分鐘的等級，否則是 `"closed"`。一天中的分鐘是 `gameMinutes` 除以 1440 的非負餘數。營運時間從 `open` 到 `close`，`open` 之前的分鐘算作隔天的（加 1440）。
- `lineJourney`：從第一站的一個停車位置出發，依序以 `pathToStation` 的規則（1 節的列車）求路到每一站；到最後一站原地折返，再依相反順序回到第一站。
  - 起點會試遍路網上第一站的每個月台（依 `network.platforms` 的順序）的前進、後退兩個停車位置（schema 18），取來回時間最短的，同樣時取最先的。
  - 每一段的秒數是路線的性能走完距離的最少整秒（schema 25，見下面「行駛曲線」）；距離是路徑的 `distance`（見上面「路網上的營運」）。整趟（各段加上停站）無條件進位到整分鐘，路線以這個分鐘數規劃列車數與班距。
  - 來回時間是各段加上停留：兩端之間的每一站去回各 1 分鐘，兩端各 2 分鐘。
  - 任何一段沒有路時是 `{ "found": false }`。
- `lineMaximumTrains`：來回時間 ÷ 2（最短班距 2 分鐘），無條件捨去，至少 1。
- `lineTrainsInService`：該等級設定的列車數，但不超過 `lineMaximumTrains`。該等級有目標班距時，是來回時間 ÷ 目標班距（無條件進位），同樣不超過 `lineMaximumTrains`。
- `lineHeadway`：來回時間 ÷ 該等級的列車數，無條件進位；有目標班距時是目標班距，但不短於前者。沒有列車時是 `{ "found": false }`。
- 服務模式（完整說明見決策 24）：
  - 模式的行程和路線相同，只是依 `calls` 停靠：從第一個停靠站出發、在最後一個折返；`legs` 的 `from`、`to` 仍是路線 `stops` 的索引。兩端之間的停靠站去回各停 1 分鐘，兩端各 2 分鐘，通過的站不停。
  - 區段 `i` 是路線第 `i` 站到第 `i + 1` 站，每天每個方向最多 720 班。一個服務以 `⌈1440 ÷ 班距⌉` 佔用它從第一個停靠站到最後一個停靠站之間的每一段。
  - 各服務依序取得容量：路線自己的服務最先，再依 `patterns` 的順序。每個服務先照上面的規則算出單獨時的列車數，再取不超過它、而且每一段加上前面服務的負載都不超過 720 的最多列車數；一台都放不下時是 0。班距用減少後的列車數重算。
  - `lineSegmentLoads`：每一段的負載，依區段順序；為 0 的區段在該等級沒有列車經過。
  - 派車時，每條路線依序處理自己的服務與每個模式；模式的列車從它的第一個停靠站派出，時刻表只列出停靠的車站。
- 環線（schema 27，完整說明見決策 49，`Ci/` 的 `isRing`）：
  - `setLineRing` 的檢查順序：`unknownLine` → 設為環線時，少於三站或第一站與最後一站相同是 `invalidLineStops` → 有服務模式是 `invalidLinePattern`。設為環線時各等級的列車數變成偶數（無條件捨去）；設回一般路線時忘掉 `outerLastDispatch`，列車數不變。不花錢。
  - 環線上：`setLineStops` 也要至少三站、第一站與最後一站不同（否則 `invalidLineStops`，在 `unknownStation` 之前）；`addLinePattern` 一律是 `invalidLinePattern`；`setLineTrainsInService` 把各等級的數字變成偶數（無條件捨去）後保存。
  - 列車依 ID 遞增的順序輪流分到兩個方向：第 1、3、5…台走內環（依 `stops` 的順序），第 2、4、6…台走外環（反過來）。
  - `lineJourney`：內環方向繞一圈：從第一站出發（起點的試法和一般路線相同），依序到每一站，最後一段從最後一站回到第一站，從不折返；`legs` 有 `stops` 個。整圈的秒數是各段加上每一站 1 分鐘，沒有端點的 2 分鐘。
  - 每個方向是一條以整圈為來回時間的路線：`lineMaximumTrains` 是 2 ×（整圈分鐘 ÷ 2，無條件捨去，至少 1）；`lineTrainsInService` 是 2 × 每個方向的列車數，每個方向是該等級列車數的一半（有目標班距時是整圈 ÷ 目標班距，無條件進位），不超過每個方向的最多列車數；`lineHeadway` 是每個方向的班距：整圈 ÷ 每個方向的列車數，無條件進位，有目標班距時不短於目標。
  - `lineSegmentLoads` 有 `stops` 個區段，最後一個是最後一站回到第一站；每一段都是 `⌈1440 ÷ 班距⌉`（每個方向各自的量）。
  - 派車：每個方向各自派車，內環先：方向的列車從第一站派出、班距從該方向自己的上次派車（`lastDispatch` 或 `outerLastDispatch`）算起、執行服務的該方向列車少於列車數的一半時才派。時刻表：派車那一刻到達第一站，36 秒後離開（先折返時 42 秒），之後每一站是前一站離開加上該段秒數到達、停 1 分鐘再離開，最後回到第一站結束；只有先折返時第一站的 `reverse` 是 `true`。
  - 停站：環線列車的第一站與最後一站不算端點，最少停 36 秒；折返的站仍是 42 秒。
  - 乘客：環線列車在一站接走該路線兩個方向排隊的乘客，只要目的地在這一圈結束前會停靠；不坐過第一站。

### 最終狀態

- `stations`：`{ "id", "name", "point": { "x", "y" } }`（建在一個點上，世界單位，決策 44），依 ID 遞增。車站在路網上的月台屬於鐵路網，寫在 `network` 的 `platforms`。
- `trains`：`{ "id", "name", "position", "movement", "timetable", "repeat", "execution", "times", "cars", "trailEdges", "reservation", "performance" }`，依 ID 遞增（`performance` 只在不是標準性能時有，schema 25；`movement` 只在路網上的路停在邊的中段時有 `end`，schema 18；`times` 只在列車執行服務時有，形式見上面「服務時刻」，schema 24）；`position`、`movement`、`timetable`、`repeat`、`execution` 的形式見上面「列車位置」「列車移動」「時刻表」「重複」「服務」；`cars` 是節數，`trail` 是方格上的車身（`[{ "x", "y" }, ...]`，見上面「車站設施」），`trailEdges` 是連續路網上車頭所在邊之後車身經過的邊（編號，由近到遠，到車尾所在的那一條為止）；1 節的列車是 `1`、`[]` 與 `[]`。`reservation`（schema 19）是列車在交通控制下預約的資源（形式見上面「軌道資源」，依資源的順序），沒有預約是 `[]`。
- `lines`：路線（形式見上面「路線」），依 ID 遞增；沒有路線是 `[]`。
- `serviceDay`：服務日（形式見上面「服務日」）。
- `network`（schema 16）：`{ "nodes": [{ "id", "x", "y", "z" }, ...], "edges": [{ "id", "from", "to", "curve", "length", "profile", "structure" }, ...] }`，各自依編號遞增；`length` 是 GameCore 由兩端與曲線推導出的長度，fixture 以它釘住長度的整數規則；`profile` 與 `structure`（schema 17）必填；`platforms`（schema 17）必填：`[{ "station", "edge", "start", "end" }, ...]`，沿鐵軌的順序（依邊的編號、再依起點）。沒有路網是 `{ "nodes": [], "edges": [], "platforms": [] }`。
- `trafficControl`（schema 19）：交通控制是否開啟，布林值。
- `passengers`（schema 20）：有需求、或曾經釋出過乘客的車站，依車站 ID 遞增：`{ "station", "demand", "waiting", "released", "arrived", "overflowed", "abandoned", "refused" }`（`arrived`、`refused` 自 schema 21），八個欄位都必填；`demand` 沒有時是 `null`，`waiting` 是等車的各組（依排隊的順序）。還沒有乘客時是 `[]`。尚未釋出的不到一人的餘數是內部狀態，不列入。
- `riders`（schema 21）：每台載客的列車，依列車 ID 遞增：`{ "train", "groups": [車上的一組, ...] }`。沒有列車載客時是 `[]`。
- `accounts`（schema 22）：帳（形式見上面「經營」）。從未經營、也沒有設定票價時是 `{ "mode": "free", "fareRules": null, "openedAt": null, "pending": 全部是 0, "ledger": [], "days": [] }`。
- `land`（schema 36，選填）：`{ "cells", "residents", "jobs" }`，土地列出的格數與全部的居民、就業；沒有土地時不寫。
- `landDemand`（schema 36，選填）：土地需求開啟時是 `true`；關閉時不寫。
- `cityBuildings`（schema 37，選填）：城市建物開啟時是 `{ "buildings", "d1", "d2", "d3", "d4", "existingStock" }`，建物總數、各密度的一般建物數與既有存量數；關閉時不寫。
- `placedBuildings`（schema 41，選填）：玩家建物 `[{ "id", "kind", "x", "y" }, ...]`，依編號；沒有時不寫。
- `zones`（schema 43，選填）：`{ "cells": n, "<zone>": n, ... }`，劃了分區的格數與每種有格的分區的格數；沒有分區時不寫。
- `water`（schema 44，選填）：水域的格數；沒有水時不寫。

只比對有意義的遊戲狀態；不包含存檔格式、內部欄位（例如下一個 ID）或任何畫面狀態。

## 修改 fixture

- **改 fixture 就是改遊戲行為。** PR 說明必須逐一解釋每個改變的值為什麼改變；不可為了讓測試變綠而修改預期值。
- 測試失敗時會印出實際結果的 JSON 以便對照；確認差異是預期中的行為改變後，才手動更新 fixture。沒有自動 regenerate 的工具，也不要做一個。
- 新情境的預期值從遊戲規則推算，而不是先執行一次再貼上輸出。
- 新增欄位、指令、觀察或結果種類時，提升 `schemaVersion` 並同步更新所有讀取端、所有 fixture 與本文件。
- Fixture 檔案只使用 ASCII（名稱與說明都是），`testFixturesUsePortableJSON` 會檢查：Unicode 正規化與空白判斷在各語言之間可能不同，目前不屬於契約範圍。

## Schema 版本紀錄

- **1**：起始狀態、指令與結果、最終狀態。
- **2**（Phase 3 Stage I）：新增觀察步驟（`observe` + `expect`）與 `connectedNeighbors`、`isConnected` 兩種觀察，以及 `track-connectivity.json`。既有的兩個 fixture 只把 `schemaVersion` 從 1 改成 2，指令、結果與最終狀態的預期值都沒有改變。
- **3**（Phase 3 Stage J）：新增 `placeTrain`、`unplaceTrain`、`reverseTrain` 指令，`trackInUse`、`unknownTrain`、`trainAlreadyPlaced`、`trainNotPlaced`、`invalidTrainPosition` 結果，最終狀態每台列車新增必填的 `position`，以及 `train-position.json`。既有的三個 fixture 把 `schemaVersion` 從 2 改成 3；`build-starter-line.json` 唯一的列車（`Local 1`，從未放置）加上 `"position": { "type": "unplaced" }`。它們的指令、結果、時間、金額、軌道、車站與 ID 預期值都沒有改變。
- **4**（Phase 3 Stage K）：新增 `setTrainMovementRate`、`setTrainContinuation` 指令，`invalidMovementRate`、`invalidContinuation`、`clockOverflow` 結果，`train` 觀察，最終狀態每台列車新增必填的 `movement`，以及 `train-movement.json`。既有的四個 fixture 把 `schemaVersion` 從 3 改成 4，並為 `build-starter-line.json` 的 1 台與 `train-position.json` 的 4 台列車加上 `"movement": { "rate": 0, "continuation": [], "cursor": 0 }`：這些列車從未設定 rate，Stage K 的規則下也保持 idle，所以時間推進時仍不移動。它們的指令、結果、時間、金額、軌道、車站、ID 與位置預期值都沒有改變。
- **5**（Phase 3 Stage L）：新增 `route` 觀察與 `train-route.json`。既有的五個 fixture 只把 `schemaVersion` 從 4 改成 5，其他預期值都沒有改變。
- **6**（ID 用盡）：新增 `idsExhausted` 結果。既有的六個 fixture 只把 `schemaVersion` 從 5 改成 6，其他預期值都沒有改變。
- **7**（Phase 3 Stage N）：新增 `platforms`、`routeToStation`、`stationStops` 觀察與 `station-stop.json`。既有的六個 fixture 只把 `schemaVersion` 從 6 改成 7，其他預期值都沒有改變。
- **8**（Phase 4 Stage O）：新增 `setTrainTimetable` 指令，`invalidTimetable`、`unknownStation` 結果，`timetable` 觀察，最終狀態每台列車新增必填的 `timetable`，以及 `train-timetable.json`。既有的七個 fixture 把 `schemaVersion` 從 7 改成 8，並為最終狀態的 12 台列車（`build-starter-line.json` 1 台、`station-stop.json` 2 台、`train-movement.json` 3 台、`train-position.json` 4 台、`train-route.json` 2 台）加上 `"timetable": []`：這些列車從未設定時刻表，新購列車的時刻表是空的。它們的指令、結果、觀察、時間、金額、軌道、車站、ID、位置與 movement 預期值都沒有改變（`train` 觀察沒有加入時刻表）。
- **9**（Phase 4 Stage P）：新增 `startTrainService`、`stopTrainService` 指令，`trainServiceActive`、`trainServiceNotActive`、`noTimetable`、`trainNotAtFirstStop` 結果，`execution` 觀察，最終狀態每台列車新增必填的 `execution`，以及 `train-service.json`。既有的八個 fixture 把 `schemaVersion` 從 8 改成 9，並為最終狀態的 14 台列車（`build-starter-line.json` 1 台、`station-stop.json` 2 台、`train-movement.json` 3 台、`train-position.json` 4 台、`train-route.json` 2 台、`train-timetable.json` 2 台）加上 `"execution": { "type": "inactive" }`：這些列車從未啟動服務，新購列車沒有服務。它們的指令、結果、觀察、時間、金額、軌道、車站、ID、位置、movement 與時刻表預期值都沒有改變（`train-timetable.json` 裡停在排定車站、時間超過出發時刻仍不動的列車，因為沒有啟動服務，行為不變）。
- **10**（Phase 4 Stage Q1）：時刻表的每一站新增必填的 `reverse`，`setTrainTimetable` 指令與最終狀態每台列車新增必填的 `repeat`，`waiting`、`travelling` 服務新增必填的 `cycle`，`invalidTimetable` 也涵蓋不合法的週期，以及 `train-repeat.json`。既有的九個 fixture 把 `schemaVersion` 從 9 改成 10，並只加上中性的值：`train-service.json` 與 `train-timetable.json` 裡每個停靠（指令、`timetable` 觀察與最終狀態）加上 `"reverse": false`，22 個 `setTrainTimetable` 指令加上 `"repeat": { "type": "once" }`，最終狀態的 16 台列車加上 `"repeat": { "type": "once" }`，`train-service.json` 裡 15 個 `waiting` / `travelling` 服務（觀察與最終狀態）加上 `"cycle": 0`。這些值就是 Stage Q1 之前唯一的行為（不折返、只跑一次、第 0 輪），所以其他預期值都沒有改變。
- **11**（Phase 4 Stage Q2a）：新增 `createLine`、`removeLine`、`setLineStops`、`setLineRate`、`setLineServiceWindow`、`setLineTrainsInService`、`setServiceDay` 指令，`unknownLine`、`invalidLineStops`、`invalidLineRate`、`invalidServiceWindow`、`invalidTrainsInService`、`invalidServiceDay` 結果，`serviceLevel`、`lineJourney`、`lineMaximumTrains`、`lineTrainsInService`、`lineHeadway` 觀察，最終狀態必填的 `lines` 與 `serviceDay`，以及 `service-line.json`。既有的十個 fixture 把 `schemaVersion` 從 10 改成 11，並在最終狀態加上 `"lines": []` 與新世界的服務日：它們從未建立路線，也沒有改變服務日。其他預期值都沒有改變。
- **12**（Phase 4 Stage Q2b）：新增 `setLineTargetHeadways`、`assignTrain`、`unassignTrain` 指令，`invalidHeadway`、`trainOnLine`、`trainNotOnLine` 結果，路線必填的 `targetHeadways`、`trains`、`lastDispatch`，以及 `line-dispatch.json`。`advance` 在每個基本步長的出發之前讓路線派車，但只派指派給路線的列車。既有的十一個 fixture 把 `schemaVersion` 從 11 改成 12；`service-line.json` 最終狀態的兩條路線加上 `"targetHeadways": { "peak": null, "offPeak": null, "low": null }`、`"trains": []`、`"lastDispatch": null`：它們沒有目標班距、沒有列車，所以從未派車。其他預期值都沒有改變。
- **13**（Phase 4 Stage Q3）：新增 `addLinePattern`、`removeLinePattern` 指令，`invalidLinePattern`、`unknownLinePattern` 結果，`lineSegmentLoads` 觀察，`setLineTrainsInService`、`setLineTargetHeadways`、`assignTrain` 指令與 `lineJourney`、`lineMaximumTrains`、`lineTrainsInService`、`lineHeadway` 觀察可以省略的 `pattern`，路線必填的 `patterns`，以及 `line-patterns.json`。既有的十二個 fixture 把 `schemaVersion` 從 12 改成 13；`service-line.json` 與 `line-dispatch.json` 最終狀態的三條路線加上 `"patterns": []`：它們沒有服務模式，所以派車與推導都和之前相同。其他預期值都沒有改變。
- **14**（Phase 4.5 Stage S1）：新增 `buildTurnout`、`buildCrossing` 指令，`exits`、`occupancy`、`conflicts`、`trackSections`、`parallelTracks` 觀察，最終狀態每條鐵軌必填的 `layout`，以及 `track-resources.json`。既有的十三個 fixture 把 `schemaVersion` 從 13 改成 14，並為最終狀態的 85 條鐵軌加上 `"layout": { "type": "open" }`：它們都是一般鐵軌，轉向與路徑規則不變。其他預期值都沒有改變。
- **15**（Phase 4.5 Stage S2）：新增 `extendStation`、`setTrainCars` 指令，`invalidStationTile`、`invalidTrainLength` 結果，`wholeTrainStops`、`platformTracks` 觀察，`routeToStation` 可以省略的 `cars`，最終狀態每座車站必填的 `annexes`、每台列車必填的 `cars` 與 `trail`，以及 `station-facilities.json`。既有的十四個 fixture 把 `schemaVersion` 從 14 改成 15，並為最終狀態的車站加上 `"annexes": []`、列車加上 `"cars": 1, "trail": []`：它們的車站都只有一格，列車都是 1 節（沒有車身），行為不變。其他預期值都沒有改變。讀取端只接受 15。
- **16**（Phase 4.5 Stage S3）：新增連續路網：`buildTrackNode`、`buildTrackEdge`、`removeTrackEdge`、`removeTrackNode`、`setTrainPath` 指令，`unknownTrackNode`、`unknownTrackEdge`、`invalidTrackGeometry`、`trackNodeInUse`、`trackEdgeInUse` 結果，`trackEdge`、`edgeLocation`、`transitions`、`pathToNode`、`bodyPath` 觀察，`edge` 列車位置，`networkNode`、`networkSpan` 資源（Stage S3A 把整條邊的資源改成 span，這個 schema 還沒有合併，所以不另加版本），列車移動必填的 `edges`、最終狀態每台列車必填的 `trailEdges` 與必填的 `network`，以及手算的 `continuous-track.json`（曲線的取樣另以獨立的精確分數計算核對）。既有的十五個 fixture 把 `schemaVersion` 從 15 改成 16，並只加上中性的值：86 個列車移動（最終狀態與 `train` 觀察）加上 `"edges": []`，最終狀態的 30 台列車加上 `"trailEdges": []`，最終狀態加上 `"network": { "nodes": [], "edges": [] }`：它們都沒有連續路網，行為不變。其他預期值都沒有改變。
- **17**（Phase 4.5 Stage S4）：新增立體鐵路：`buildTrackEdge` 可加的 `profile` 與 `structure`，`addTrackPlatform`、`removeTrackPlatform` 指令，`trackTooSteep`、`invalidTrackStructure`、`trackConflict`、`trackEdgeHasPlatform`、`invalidPlatform` 結果，`edgePose`、`edgeAlignment`、`tunnelPortals`、`trackPlatformsAlongTrain`、`platformLevels` 觀察，最終狀態 `network` 必填的 `platforms`（月台屬於鐵路網，見決策 30）與每條邊必填的 `profile`、`structure`，以及手算的 `vertical-railway.json`（高度與坡度另以獨立的精確分數計算核對）。既有的十六個 fixture 把 `schemaVersion` 從 16 改成 17，並只加上中性的值：最終狀態的 `network` 加上 `"platforms": []`，`continuous-track.json` 最終狀態的 6 條邊加上 `"profile": { "startTransition": 0, "endTransition": 0 }, "structure": "surface"`。**一個刻意的行為改變**：`continuous-track.json` 的第 7 步原本以 `z: 5` 驗證 S3 的「節點一律在地面」，S4 取消這條規則（5 是合法的高度），所以這一步改成 `z: 5000`（超出 ±4096），預期結果仍是 `invalidTrackGeometry`，說明文字同步更新；其他預期值都沒有改變。
- **18**（Phase 4.5 Stage S5）：路網上的營運：`setTrainPath` 可加的 `end`，列車移動只在有值時出現的 `end`，`pathToStation` 觀察（回答 `trainPath`），路網出發的 `lineJourney` 每一段以 `path` 取代 `route`，`removeTrackPlatform` 的 `trainServiceActive`，以及手算的 `network-service.json`（彎道、隧道與地下月台的距離另以獨立的精確分數計算核對）。既有的十七個 fixture 只把 `schemaVersion` 從 17 改成 18：它們的路網上沒有服務、沒有停在邊中段的路，所以沒有 `end`，方格的行程仍以 `route` 表示；其他預期值都沒有改變。
- **19**（Phase 4.6 Stage T）：交通控制與進路預約：`setTrafficControl` 指令，`trackReserved`、`trainsShareTrack` 結果，`reservation`、`heldResources`、`routeHolder` 觀察，最終狀態每台列車必填的 `reservation` 與必填的 `trafficControl`，以及手算的 `traffic-reservation.json`（轉轍器的限界、單線上的等待與放行、span 分界上的車尾與停車位置、立體交叉互不衝突、預約中的邊不能加月台或拆除）。既有的十八個 fixture 把 `schemaVersion` 從 18 改成 19，並只加上中性的值：最終狀態的 37 台列車加上 `"reservation": []`，最終狀態加上 `"trafficControl": false`：它們從未開啟交通控制，新世界的交通控制是關閉的，所以行為不變。其他預期值都沒有改變。
- **20**（G1a）：車站需求與乘客：`setStationDemand` 指令，`invalidStationDemand` 結果，`passengerTrip`、`demand`、`waitingPassengers`、`passengerLedger` 觀察，最終狀態必填的 `passengers`，以及手算的 `station-demand.json`（一天一個旅次在 08:59 釋出、百萬旅次在兩分鐘內讓車站滿、溢出、路線改停靠後放棄等車，每一站都守恆；預期值另以獨立的 Python 實作依規則計算）。既有的十九個 fixture 把 `schemaVersion` 從 19 改成 20，並只在最終狀態加上 `"passengers": []`：它們的車站都沒有需求，新世界的車站沒有需求，所以沒有人被釋出。其他預期值都沒有改變。
- **21**（G1b）：上下車與容量：`riders` 觀察，守恆稽核加上必填的 `riding`、`arrived`、`refused`，最終狀態車站的乘客加上必填的 `arrived`、`refused`、最終狀態必填的 `riders`，以及手算的 `boarding.json`（1 節列車 352 人的容量、下車站遠的先上、被拒絕的人數、下車、在遠端折返後載回程的人、路線的列車不能停止服務、離開路線後停止服務而放棄車上的人；預期值另以獨立的 Python 實作依規則計算）。既有的二十個 fixture 把 `schemaVersion` 從 20 改成 21，最終狀態加上 `"riders": []`，`station-demand.json` 的守恆稽核與最終狀態的乘客加上值為 0 的新欄位：它們都沒有列車載客。其他預期值都沒有改變。
- **22**（G1c）：票價、帳本與經營：`setEconomyMode`、`setFareRules` 指令，`invalidFareRules` 結果，`tripFare`、`accounts`、`financeReport` 觀察，最終狀態必填的 `accounts`，以及 `economy.json`（從 23:00 開始經營，被拒絕與接受的距離票價、兩段票價的邊界、需求受票價影響、午夜的小時列與能源、人事列、日報表的本期與上期、跨日後的下一個小時；預期值另以獨立的 Python 實作依規則計算）。既有的二十一個 fixture 把 `schemaVersion` 從 21 改成 22，並只在最終狀態加上初始的 `accounts`：新的世界是自由模式，什麼都不收、不記，所以行為不變。其他預期值都沒有改變。
- **23**（Stage W2a）：GameCore 的時鐘改以秒計（決策 37）：時鐘可以寫成 `gameSeconds`（只用在兩分鐘之間的時刻），最終狀態可以有 `pendingTenths`，新的速度 `x1`、`x10`、`x60`，以及 `clock-seconds.json`（真實時間累積十分之一秒、跨過速度的改變，列車每秒走它這一秒的份，跨過整分鐘時和以前一步一分鐘走到同一個地方，最後停在兩分鐘之間）。其他時間欄位仍然寫分鐘，GameCore 以秒保存，讀取端換算。既有的二十二個 fixture 只把 `schemaVersion` 從 22 改成 23：它們都以 `paused`、`normal` 或 `double` 推進整分鐘，Stage W2a 在整分鐘的行為不變（發車、派車、乘客與帳都還在整分鐘處理，到站在分鐘之內記下也不改變整分鐘看到的結果，列車在整分鐘時的位置與以前一步一分鐘相同），所以其他預期值都沒有改變。
- **24**（Stage W2b）：停站、上下車與實際時刻（決策 39）：時刻表停靠可以寫成 `arrivalSeconds`、`departureSeconds`（只用在兩分鐘之間的時間），最終狀態執行服務的列車必有的 `times`，`serviceTimes`、`lateness` 觀察，以及手算的 `station-dwell.json`（開門 8 秒的那一步才上下車、端點最短停站 42 秒、早到的列車等到排定出發前 9 秒才關門、晚到的列車只停最短的 36 秒、在最後一站停完才結束服務、每一刻的誤點秒數）。既有的二十三個 fixture 把 `schemaVersion` 從 23 改成 24。**刻意的行為改變**，每個改變的值都另以獨立的參考模型（`ReferenceWorld` 逐秒依規則執行）核對：
  - 服務在每一站停站才離開：啟動服務與派車算是在那一刻到達第一站，至少停 42 秒（端點與折返的站）或 36 秒（中間的站），所以列車比以前晚離開，之後的位置、服務與停在哪些車站也跟著晚：`train-repeat.json`、`train-service.json`、`line-dispatch.json`、`line-patterns.json`、`network-service.json`、`economy.json` 的位置、`execution`、`stationStops` 觀察與最終狀態。晚 42 秒、每分鐘 1024 的列車在整分鐘時還差一段的 308（= 1024 − ⌊1024 × 42 ÷ 60⌋）才到節點，晚 36 秒時差 410；每分鐘 2048 的路網列車少走 1433（= ⌊2048 × 42 ÷ 60⌋）。
  - 路線的時刻表在派車 42 秒後才離開第一站，之後的時間都晚 42 秒（寫成 `arrivalSeconds`、`departureSeconds`）：`line-dispatch.json`、`line-patterns.json`、`network-service.json`、`boarding.json`、`economy.json` 的 `timetable` 觀察與最終狀態。`line-patterns.json` 的 Shuttle 一趟因此要 8 分鐘（以前 7 分鐘），最後一次派車從 599 變成 600。
  - 被拒絕的人數改在客滿的列車離開時才計（等車中、可以上這班車卻沒上的人）：`boarding.json` 第一趟在 481:01 離開時記 4000（以前在 480 派車時記 3648），第二趟離開前已經取回路線，不再記；`economy.json` 最終狀態 Alpha 的 `refused` 18678 → 19192。
  - 車門開著的時候每個整分鐘釋出的人也會上車，票價依每次上車的人數各自四捨五入到整美元：`economy.json` 第 1 個小時的票價收入 65600 → 65500（帳本列、日帳、報表與餘額跟著少 100）。
  - 執行服務的列車加上 `times`。其他預期值都沒有改變。
- **25**（Stage W2c）：行駛曲線（決策 40）：列車與路線的 `performance`（取代路線的 `rate`），`setTrainPerformance`、`setLinePerformance` 指令（取代 `setLineRate`），`invalidTrainPerformance` 結果（取代 `invalidLineRate`），服務時刻的 `run`，路線行程每段的 `seconds`（取代 `minutes`）與整趟的 `roundTripSeconds`，以及手算的 `service-run.json`（性能指令的檢查順序、路線以性能規劃的秒數、時刻表給的時間、排得太緊時的最少秒數、加速段的位置 a·t²/2、被擋住時丟掉行駛、放行後從停止重新出發、晚到的誤點秒數）。既有的二十四個 fixture 把 `schemaVersion` 從 24 改成 25，路線去掉 `rate`、行程的 `minutes` 改名 `seconds`。**刻意的行為改變**，每個改變的值都另以獨立的參考模型（`ReferenceWorld` 逐秒依規則執行，自己寫的最少秒數與行駛規則）核對：
  - 列車照時刻表給的時間跑完一段，不再照 rate：準時出發就準時到達，不早到；兩站之間的位置是曲線的距離（例如 240 秒走 4 個連結，出發 18 秒後在 302，以前 308）。`train-service.json`、`train-repeat.json`、`station-dwell.json`、`traffic-reservation.json`、`network-service.json` 的位置、`execution`、`stationStops`、服務時刻與最終狀態跟著改變。
  - 為了保留原來要驗證的情境，幾個 fixture 改了指令（只改輸入，不改規則）：`boarding.json`、`economy.json`、`line-patterns.json`、`service-line.json` 的路線用 1 km/h 的慢速性能 `{ 250, 250, 1 }`（兩個連結 120 秒，和以前一樣）；`line-dispatch.json` 用 `{ 125, 100, 1 }`（四個連結 240 秒）；`network-service.json` 的 Tube 用 2 km/h 的 `{ 25, 25, 2 }`（往返 52 分鐘，和以前一樣），Mole 的時刻表改成 Deep 22/30、Harbour 53/62、每 63 分鐘（和以前照 rate 跑到的時間相近）；`traffic-reservation.json` 的時刻表 East 11 → 10、West 12 → 9（和以前到達的時間相同）；`station-dwell.json` 的列車用 `{ 250, 250, 1 }`，第一段排得太緊（60 秒）而以最少的 120 秒跑完、第二段從晚出發整段後移，最後一次 `advance` 119 → 179；`train-service.json` 的 Local 2 手動開到 Beta 多一個 tick（3 → 4），時刻表 Beta 29 → 30、Gamma 到達 45 → 44；`service-line.json` 的第二個性能 700 → 慢速性能（`setLineRate` 的 0 改成加速度 0 的性能）。
  - 路線的行程以秒計：`service-line.json` 的標準性能一段 16 秒（以前 2 分鐘），整趟 424 秒、8 分鐘，最多 4 台、班距 2、3、8 分鐘。
  - 執行服務、行駛中的列車加上 `run`；不是標準性能的列車與路線加上 `performance`。其他預期值都沒有改變。
- **26**（Stage F1）：建在任意座標的車站（決策 44）：`buildStationAt` 指令，最終狀態車站的 `point` 形式，以及手算的 `free-station.json`（點上的車站不占格：同一格可以有兩個點上的車站，土地、方格軌道與方格車站的規則不變，旁邊的方格軌道不是它的月台；沒有名字、點在地圖外時拒絕，地圖外報點所在的格（向下取整）；一樣花一個車站的錢；不能長到格上；路網上的月台、往車站的路徑與停靠和其他車站相同）。既有的二十五個 fixture 只把 `schemaVersion` 從 25 改成 26，其他預期值都沒有改變。
- **27**（環線，決策 49）：`setLineRing` 指令，路線的 `ring` 與 `outerLastDispatch`、環線行程的 `ring`，以及手算的 `ring-line.json`（方格上的一圈軌道與四站：設定環線的檢查與偶數化、整圈的行程與規劃、兩個方向各自派車與各自的時刻表）。既有的二十六個 fixture 只把 `schemaVersion` 從 26 改成 27，其他預期值都沒有改變：它們沒有環線。
- **28**（Stage F3c，ARCHITECTURE 決策 51）：GameCore 拿掉方格。最終狀態不再有 `tracks`、列車的 `trail` 與移動的 `continuation`（schema 27 時它們只能是 `[]`）；方格的指令、觀察與結果，`node`／`link` 位置與資源，`{ "x", "y", "annexes" }` 的車站都不屬於 schema（讀取端拒絕並說明方格已經移除）；路線行程的一段只有 `path`。二十五個 fixture 把 `schemaVersion` 從 27 改成 28，並拿掉這三個一律是空陣列的 key（`tracks` 25 處、`trail` 44 處、`continuation` 134 處，共 203 處；逐檔以 JSON 比對確認其餘內容不變），其他預期值都沒有改變。
- **29**（Stage F2，ARCHITECTURE 決策 52）：新增線間距（上面「線間距」）與 `trackTooClose`、`tracksWouldBeTooClose` 結果，以及手算的 `track-spacing.json`（最終狀態、長度、餘額與每一個沿軌道的距離都照規則手算）。二十五個既有 fixture 把 `schemaVersion` 從 28 改成 29，其他預期值都沒有改變：唯一在平面上不到 256 的地方是 `network-construction.json` 的 c 離支線 b–d 約 255.5，沿軌道約 8200，是轉轍器分開的那一段。

- **30**（Stage F3d，ARCHITECTURE 決策 54）：世界沒有格子。`initialState` 的 `mapWidth`、`mapHeight`（格）改成 `worldWidth`、`worldHeight`（世界單位）；`outOfBounds` 的結果帶被拒絕的那一點（以前是底下的格）。票價從兩站的點之間精確的距離算（以前從底下的格），但每份 fixture 的車站都在格子中心，所以距離一樣：**沒有任何指令的結果、觀察的答案或最終狀態改變**。逐檔見下面「F3d」。

## F3d：拿掉殘留的方格語意（schema 30）

ARCHITECTURE 決策 54。二十七份 fixture 都把 `schemaVersion` 從 29 改成 30，起始的範圍換成世界單位（格數 × 1024，世界一樣大）：

| fixture | `mapWidth` × `mapHeight`（格） | `worldWidth` × `worldHeight`（單位） | 其他 |
| --- | --- | --- | --- |
| `boarding.json` | 8 × 4 | 8192 × 4096 | 說明文字：「a tile」→「1024 units」、「half tile」→「512 units」 |
| `clock-seconds.json` | 8 × 3 | 8192 × 3072 | 說明文字 |
| `clock-speed-and-pause.json` | 1 × 1 | 1024 × 1024 | — |
| `continuous-track.json` | 16 × 16 | 16384 × 16384 | 說明文字（一公尺 64 單位、世界的範圍） |
| `economy.json` | 8 × 4 | 8192 × 4096 | 說明文字。Alpha (1536, 512)、Beta (3584, 512)、Gamma (5632, 512) 都在格子中心：Alpha–Beta 2048、Alpha–Gamma 4096，和格算的一樣，票價 40、90、500 與帳都不變 |
| `free-station.json` | 8 × 4 | 8192 × 4096 | `outOfBounds`：East (8192, 0) 的結果 `x` 8 → **8192**、`y` 0 → 0；West (−1, 4095) 的結果 `x` −1 → **−1**、`y` 3 → **4095**。說明文字：Central 與 Annex 相距約 640（不再說「在同一格上」） |
| `line-dispatch.json` | 8 × 4 | 8192 × 4096 | 說明文字 |
| `line-patterns.json` | 9 × 2 | 9216 × 2048 | 說明文字 |
| `network-construction.json` | 12 × 8 | 12288 × 8192 | `outOfBounds`：East (12288, 512) 的結果 `x` 12 → **12288**、`y` 0 → **512**。說明文字 |
| `network-junctions.json` | 18 × 8 | 18432 × 8192 | 說明文字 |
| `network-route.json` | 16 × 8 | 16384 × 8192 | 說明文字 |
| `network-service.json` | 64 × 64 | 65536 × 65536 | — |
| `network-station-stop.json` | 9 × 5 | 9216 × 5120 | 說明文字（「(cars - 1) times 1024」，只用 ASCII） |
| `network-train-movement.json` | 10 × 4 | 10240 × 4096 | 說明文字 |
| `network-train-position.json` | 8 × 5 | 8192 × 5120 | 說明文字 |
| `ring-line.json` | 7 × 5 | 7168 × 5120 | — |
| `service-line.json` | 8 × 4 | 8192 × 4096 | 說明文字 |
| `service-run.json` | 8 × 3 | 8192 × 3072 | 說明文字 |
| `station-demand.json` | 12 × 3 | 12288 × 3072 | — |
| `station-dwell.json` | 8 × 3 | 8192 × 3072 | 說明文字 |
| `track-fouling.json` | 16 × 6 | 16384 × 6144 | 說明文字 |
| `track-spacing.json` | 28 × 8 | 28672 × 8192 | 說明文字（「lengths of 1024」） |
| `traffic-reservation.json` | 20 × 16 | 20480 × 16384 | — |
| `train-repeat.json` | 8 × 4 | 8192 × 4096 | 說明文字 |
| `train-service.json` | 8 × 4 | 8192 × 4096 | — |
| `train-timetable.json` | 6 × 3 | 6144 × 3072 | 說明文字 |
| `vertical-railway.json` | 32 × 32 | 32768 × 32768 | 說明文字 |

- 只有 `free-station.json` 與 `network-construction.json` 的三個 `outOfBounds` 結果改了寫法（底下的格 → 指令裡那一點）；被拒絕的指令、順序與世界都一樣。
- 每一份的票價、需求、帳、最終狀態與觀察的答案都沒有改變（`GoldenScenarioTests` 與獨立的參考模型 `ReferenceWorldGoldenTests` 都通過）。票價改用點的距離只在車站不在格子中心時看得出來，由單元測試釘住（`EconomyAccountsTests.testFaresMeasureTheExactDistanceBetweenThePoints`：同一格上相距 20 公尺的兩站以前算 0、跨一條格線相距 1 單位的兩站以前算 16 公尺，參考模型另算一次）。
- 執行器（`Tests/GameCoreTests/GoldenScenario.swift`）只讀 schema 30；schema 29 的 fixture 以 `unsupportedSchemaVersion(29)` 拒絕。

## F2b：太近的軌道互相妨礙（schema 不變）

ARCHITECTURE 決策 53。schema 仍是 29（沒有新的指令、觀察或結果名稱）。

- 新增手算的 `track-fouling.json`：1/16 的支線分開之前，停在支線上的列車讓沿主線的路被拒絕（`trackReserved`），停在分開之後的列車不會；放置與開啟交通控制同樣被拒絕。
- **刻意的行為改變**：`traffic-reservation.json`。South 的月台原本在 e3 的 3875–5813，Down 停在它靠 J 的一端（e3 的 3875，backward offset 4845），那裡 e3 離 e2 約 235（3875 × 528 ÷ 8704 ≈ 235，不到 256），沿軌道離 e2 旁邊的點約 7700：Down 佔用的 span 2906–3875 與 3875–4844 妨礙 e2。新規則下 Up 在第 1 分鐘無法取得到 East 的路（要經過整條 e2），Down 要等 Up 讓出 e1 與 J，兩台從此互相等待，fixture 要測的「單線輪流使用」就不成立了。所以：
  - 第 18 步：South 的月台改成 e3 的 **5813–7751**（同樣 1938 長、兩端都是既有的 span 分界）。e3 在 4844 之後離 e2 超過 294，Down 佔用的 span 4844–5813 與 5813–6782 都不妨礙 e2。
  - 第 25、32 步：Down 改放在 backward offset **2907**（8720 − 5813，也就是 e3 的 5813），路停在 2907。
  - 第 66 步：Down 在第 10 分鐘出發後的第一分鐘，從 2907 走到 **4139**（原本從 4845 走到 5837）：它的路是 5813 + 4096 = 9909（原本 7971），時刻表一樣給 8 分鐘，所以跑得比較快。
  - 第 67 步：Down 的預約多了 e3 的 4844–5813 與 5813–6782 兩個 span（車尾到出發點的那一段，現在在 5813 之後）。
  - 最終狀態：South 的月台是 5813–7751。其他預期值（Up 在第 1 分鐘取得路、Down 晚 9 分鐘在第 10 分鐘出發、第 18 分鐘到 West、每台列車最後的位置與時刻）都沒有改變；說明文字同步更新。

## U1：通過後釋放（schema 不變）

ARCHITECTURE 決策 55（Stage U 的第一步）：交通控制下，列車每次移動之後，它的預約只留下它還需要的軌道（佔用、車頭還要走過的路與這些碰到的限界），車尾離開的軌道立刻釋放；走完路時全部釋放（決策 32）。schema 不變（U1 寫成時是 29，F3d 之後是 30）。只有 `traffic-reservation.json` 的預期值改變（另外 26 份沒有在交通控制下移動的列車）；改變的五個值都由 GameCore 與 `ReferenceWorld` 各自獨立得到：

- 第 51 步（Up 在第 2 分鐘的預約）：少了 e1 的 **1024–2048**。Up 有兩節（車長 1024），車頭在 e1 的 4091，車尾在 3067，已經離開 1024–2048，還在 2048–3072 上。
- 第 63 步（第 10 分鐘）：Down 已經是 `travelling`（原本還在 `waiting`）。Down 的路要用 e3 的 3875–4844，它在 e2 的 4096–5120 旁邊（F2b 的妨礙）：Up 的車尾一離開 e2 的 5120，Down 就能取得整條路。第 540 秒（9:00）Up 的車頭在 e2 的 6146、車尾在 5122，Down 在那一秒出發，晚 8 分鐘（原本第 10 分鐘 Up 到站時才出發，晚 9 分鐘）。
- 第 66 步（第 11 分鐘）：Down 在 e3 backward **5379**（原本 4139）：同樣 9909 的路、同樣照時刻表給的 8 分鐘（480 秒），早一分鐘出發，所以多走了一分鐘。
- 第 67 步（第 11 分鐘 Down 的預約）：少了 e3 的 **3875–4844、4844–5813、5813–6782**。Down 只有一節，在 e3 的 8720 − 5379 = 3341（2906–3875 之中），這三個 span 都在它後面。
- 最終狀態：Down 的 `times` 是到達 **1020**、開門到 1028、出發 **540**（原本 1080、1088、600）：540 + 480 = 1020，第 17 分鐘到 West（原本第 18 分鐘）。其他預期值（Up 在第 1 分鐘取得路、Freight 的預約、基礎設施的拒絕、每台列車最後的位置）都沒有改變；說明文字同步更新。

## U2：跟車（schema 不變）

ARCHITECTURE 決策 56（Stage U 的第二步）：交通控制下，服務出發時如果路被前面行駛中的服務持有，可以跟在它後面出發，只取得到前車持有的軌道之前 400 m（25,600 單位，Railway 參考的 `BLOCK_GAP_KM`）為止的路，之後每一秒在任何列車出發之前取得前車讓出的部分。schema 仍是 30（沒有新的指令、觀察或結果名稱）。

- 新增 `train-following.json`：四條 32768 的直線邊上的 A、M、N、B 四站。Leader 從 M 慢慢開到 B，Follower 從 A 經過 M（不停）開到 N。Follower 在 M 有站著的 Leader 時等待（站著的列車不是可以跟的車）；1:00 Leader 先出發，Follower 同一秒跟車出發，預約到 e1 的 21504（前車持有的軌道從 e2 的 14336 開始，往前 400 m 是 e1 的 21503，取到那個 span 的終點）；4:01 停在離前車持有的 span 400 m 的地方（e2 的 1023）；9:01 預約到 e2 的 21504、車頭在 20599；前車離開它的路之後取得剩下的全部，10:40 到 N（比時刻表晚 220 秒），到站後只持有它站的地方。每一個預期值都由 GameCore 與獨立的參考模型 `ReferenceWorld`（逐秒依規則、斷點掃描的寫法，`ReferenceWorldGoldenTests`）各自得到。
- 既有的二十七份 fixture 都沒有改變：只有 `traffic-reservation.json` 有服務在別的列車持有它的路時出發，而 Down 的路上被 Up 持有的第一段（e3 的 3875–4844，在 e2 旁邊）離它的車頭不到 400 m，沒有可以跟車的距離，所以照樣等 Up 讓出整條路（U1 的結果）。

## F3：fixture 搬到路網（schema 不變）

ARCHITECTURE 決策 51：GameCore 要拿掉方格，所以 fixture 先改用路網的指令（點車站、節點、邊、邊上的月台與路徑）重寫同一個情境，schema 仍是 27。規則沒有改；改變的預期值都只因為路網的配置和方格不同，逐一記在下面。

- **F3a-1**：`network-service.json`、`traffic-reservation.json`、`vertical-railway.json`、`station-demand.json` 的方格車站改成在同一格中心的點車站（`buildStationAt`），最終狀態的車站改寫成 `point`。其他預期值都沒有改變。
- **F3a-2**：十二份規則和軌道無關的 fixture 在路網上重寫。共同的配置：方格的每一格軌道換成格中心的一個節點，相鄰兩格之間一條 1024 長的直線邊（邊 k 連接第 k、k+1 個節點）；車站是原來那一格中心的點車站，在它的節點兩側各有半格月台（西邊那條邊的 [512, 1024]、東邊那條邊的 [0, 512]），列車往哪個方向都停在節點上，兩站之間跑的距離和方格一樣。方格上停在節點的列車寫成停在邊的端點（往東是西邊那條邊的 forward 1024，往西是東邊那條邊的 backward 1024）。路網的列車沒有路徑時會跑到所在邊的盡頭（方格上會停在原地），折返後在新方向月台的近端，路徑完全走進之後記成 `edges: []`、`cursor: 0`。預期值的變化：
  - 每份的餘額：軌道的錢照邊算（每條邊 `ceil(長度 / 1024)` 格的價錢），N 格軌道是 N − 1 條邊，所以多一格的錢：`clock-seconds.json` 4400 → 4500，其他每份多 1000（`ring-line.json` 不變：四條直線各 1 格、四個彎道各 2 格，和方格的 12 格一樣）。
  - 路線規劃的行程（`lineJourney`）從讓來回最短的停車點出發：第一站節點東側月台往東的那一端，在節點東邊 512，所以第一段少 512。`service-run.json`、`line-patterns.json`、`service-line.json` 的 `lineJourney` 起點、路徑、第一段的秒數與來回秒數因此改變（例如 `service-line.json` 標準性能 424 → 422 秒、慢速 840 → 811 秒，`line-patterns.json` 1200 → 1171、480 → 451、940 → 911 秒）；整數分鐘、可派的車數與班距都沒有改變。列車實際的時刻表從它停的節點出發，和方格一樣。
  - `economy.json`：路線長度也是照這個行程算（3584，以前 4096），每天的路線能源 round(220 × 0.056) = 12 美元（以前 14）：`dailyEnergy` −37400 → −37200（`routeEnergy` −1400 → −1200）、日報表與週報表的 `energyCost` 37400 → 37200，最終餘額再多 200。
  - `service-line.json`：Gamma 與 Delta 在路網上不能共用月台，Delta 的月台接在 Gamma 東側月台後面（`e6` [512, 1024]）；`Shared` 從不用移動（0 秒、240 秒、4 分鐘）變成去程 512（8 秒）、回程 1024（12 秒），260 秒、5 分鐘，最多仍是 2 台。拆掉 e 那一格改成先拆 Beta 東側的月台、再拆 `e4`（有月台的邊不能拆）。
  - `train-service.json`：Gamma 與 Delta 的月台相接（`e5` [0, 512] 與 [512, 1024]），停在 512 的列車同時在兩站（`stationStops` [3, 4]）；Beta 到 Gamma 是 1536（以前 2048），同樣 60 秒，11 分時在 `e4` 609（以前 d 之後 811）；Gamma 到 Delta 變成 512 的一段，晚 72 秒出發，13 分時還在路上、13:12 到。Echo 的月台在蓋 g 時一起蓋。到終點後掉頭的列車沒有路徑，跑回 f（`e6` backward 1024）。
  - `line-dispatch.json`、`line-patterns.json`：在第一站掉頭的列車停在節點東側月台的 forward 0，所以之後的路徑不含它所在的那條邊（例如 `[3, 4, 5]`、`cursor: 0`，以前四格、`cursor: 1`），最終狀態路徑的 `end` 是 0。`line-dispatch.json` 的 Delta 沒有月台（沒有路線停它）。
  - `ring-line.json`：路網的邊只在節點反向離開時才相接，所以四個角各是一條三次曲線（把手 1338），長度剛好 2048，和方格繞過角的兩個連結一樣；每站一個月台，在順時針進站那條邊的最後 512，所以兩個方向站與站之間都是 3072。行程、時刻表與規劃的值都沒有改變；Outer 放好後給一條空路徑停在月台的另一端（不然它會跑到邊的盡頭），最終狀態它的路徑 `end` 是 512。
  - `train-timetable.json`：Alpha 的月台是整條 e1、Beta 的是整條 e4，Gamma 沒有月台；`platforms` 觀察改成 `pathToStation`（到 Gamma 找不到路）；往 b 的 continuation 改成停在 e1 的 512、Alpha 的月台上的空路徑（`end: 512`）。
  - `train-repeat.json`：路網上在車站掉頭的列車停在新方向月台的近端，不是原來的停車點，所以 Shuttle 改成從東邊到 b 的方向放置（`e2` backward 1024），時刻表在每一圈開始的 Alpha 掉頭（`reverse` 從 [false, true, true]，在最後一站掉頭，改成 [true, true, false]）：每一圈離開 Alpha、到 Gamma 與回 Alpha 的時刻和距離都和以前一樣。
  - `service-run.json`：`lineJourney` 的起點與第一段如上（去程 3584），來回 286 → 284 秒、快車 282 → 281 秒，分鐘數不變。
  - `boarding.json`、`clock-seconds.json`、`station-dwell.json`：除了餘額與位置、路徑的寫法，旅客、時刻與帳都沒有改變。
- **F3a-3**：只有一部分能搬或只屬於方格的九份（`build-starter-line`、`free-station`、`station-facilities`、`station-stop`、`track-connectivity`、`track-resources`、`train-movement`、`train-position`、`train-route`），把路網能表達的規則寫成六份新的手算 fixture；方格的原檔留到 F3c 和方格一起刪除。
  - `network-construction.json`（← `build-starter-line`）：錢、檢查順序、被拒絕的指令不改變世界也不用掉 ID、拆除免費不退錢、ID 不重用、月台的範圍與重疊。
  - `network-train-position.json`（← `train-position`）：邊上 0 到邊長都能放（端點也可以）、放置與反向的檢查順序、反向與反向兩次、有列車的邊不能拆、停在節點的列車只在它所在的那條邊上。
  - `network-train-movement.json`（← `train-movement`）：每秒的距離、恰好到邊的盡頭不看下一項、走完的路徑記成 `[]`、拆掉的邊讓列車停在前一條邊的盡頭等（重建的邊是新 ID，舊路徑不會恢復）、rate 0 與暫停、2 倍速一個 tick 兩分鐘、反向與取下清掉路徑。
  - `network-route.json`（← `train-route`）：`pathToNode` 的最短長度、同長時每個節點依邊的編號遞增、不立即折返、經由折返線（balloon loop）到列車後方的節點、面對盡頭沒有路、空路徑、找不到的情形，以及列車照路徑走。
  - `network-station-stop.json`（← `station-stop` 與 `station-facilities` 的車長規則）：`pathToStation` 到列車放得下的月台的停車點、停車的條件（路徑走完、車頭在月台上）、相接的兩個月台都算、經過或還沒到路徑終點不算、反向會清掉路徑與 `end`、加在停著的列車下的月台立刻算、兩節車在月台上與車尾超出月台。
  - `network-junctions.json`（← `track-connectivity`、`track-resources`）：節點上兩個邊端反向（1/16 以內，整數判斷，剛好 1/16 也算）才相接的轉轍器、菱形交叉、占用的節點與 span、衝突。
  - `free-station.json` 的點車站部分本來就在路網上；方格的部分在 F3c 一起拿掉。
  - 路網沒有對應、F3c 會和方格一起消失的規則：格子的出口與相接（`connectedNeighbors`、`isConnected`、`exits`）、四鄰格自動成為月台（`platforms`、`platformTracks`、`routeToStation`）、方格車站與 `extendStation`、格內的轉轍器與平交道（`buildTurnout`、`buildCrossing`）、`trackSections`、`parallelTracks`、`node`／`link` 位置與 heading、北東南西的平手規則，以及拆掉再蓋回同一格會沿原來的路徑繼續（路網的 ID 不重用）。

### F3a 之後暫時沒有改的地方

以下不是遺漏，而是排在 F3b、F3c 的工作；F3a 只動 fixture 與文件。

- **GameCore 完全沒有改**：方格的鐵軌、`node`／`link` 位置、方格車站、格內的轉轍器與平交道、方格的尋路與停站都還在，行為、存檔格式與 golden schema（27）都不變。→ F3c。
- **九份方格 fixture 一個值都沒動**（`build-starter-line`、`free-station`、`station-facilities`、`station-stop`、`track-connectivity`、`track-resources`、`train-movement`、`train-position`、`train-route`），照常執行，和新的 `network-*.json` 並存。→ F3c 刪除。
- **Golden 執行器**（`Tests/GameCoreTests/GoldenScenario.swift`）的方格指令、觀察與最終狀態的寫法（`tracks`、車站的 `x`／`y`／`annexes`、`node`／`link` 位置）還在。→ F3c（schema 28）。
- **單元測試、property／差分／mutation campaign 與獨立參考模型**（`ReferenceWorld` 等）的方格部分還在方格上，campaign 的 digest 不變。→ F3b。
- **GamePresentation 與 App** 的方格相容層；`TrackInfoText` 用的 `parallelTracks`、`lineTrackCounts` 只算方格月台，路網上的車站一律是 0。→ F3c 照參考的做法改成路網版（單線／雙線照 `tra_track_sections.json` 的規則，區段照 `topology.js` 的 `trackGroups`；見 [RAILWAY_REFERENCE_MAPPING](../docs/RAILWAY_REFERENCE_MAPPING.md) 的 Stage F3）。
- **`Web/WasmProbe`**：跑的是同一批 fixture；決策 598 已連同 Wasm 探針刪除。
- **`SaveFixtures/` 沒改**：四份存檔都只有路網與點車站（v1 還帶著空地的 `map.tiles`），F3c 之後也必須照常載入。
- **刻意保留、F3 之後也不改的**（決策 51）：一格 1024 單位、`GridMap`／`GridPosition`（地圖的大小、邊界與 `outOfBounds`）、票價照舊從點車站所在的那一格算、存檔裡 `"continuation": []` 這個 key。（F3d，決策 54，把這些都拿掉了：見上面「F3d」。）

## F3c-3b：刪掉方格的 fixture（schema 不變）

GameCore 與 golden 執行器沒有改，schema 仍是 27。方格的規則都已經有路網的 fixture（F3a-3）或單元測試（F3c-3a），所以：

- **刪掉八份方格 fixture**：`build-starter-line`、`station-facilities`、`station-stop`、`track-connectivity`、`track-resources`、`train-movement`、`train-position`、`train-route`。它們的路網版本見上面 F3a-3 的對照。
- **`free-station.json` 拿掉方格的部分**：方格軌道 (2,1)、(3,1) 兩格、在那裡被拒絕的方格車站（`tileOccupied`）、`platforms` 觀察（點車站沒有方格月台）與長到格上（`extendStation` 的 `invalidStationTile`）。點車站與路網月台的步驟一個都沒動。唯一改變的預期值：**最終餘額 2200 → 2400**，因為不再買兩格方格軌道（每格 100）；最終狀態的 `tracks` 變成 `[]`。
- **`network-station-stop.json` 補上 `station-facilities.json` 原本獨有的檢查**：`setTrainCars` 的 17 節與 0 節（`invalidTrainLength`）、不存在的列車（`unknownTrain`），以及放上軌道之後再設定（`trainAlreadyPlaced`）。四步都是被拒絕的指令，世界不變，其他預期值與最終狀態都沒有改變；描述加上這條檢查順序。

### F3c-3b 之後暫時沒有改的地方

- **Golden 執行器的方格指令、觀察與寫法**（`buildTrack`、`buildStation`、`extendStation`、`setTrainContinuation`、`node`／`link` 位置、`platforms`、`route`、`trackSections`……與最終狀態的 `tracks`）：已經沒有 fixture 用它們，和 GameCore 的方格一起在 F3c-3c 拿掉；fixture 仍是 schema 27（最終狀態的 `tracks`、列車的 `trail` 與 `continuation` 照寫，但只能是 `[]`），F3c-4 的 schema 28 才把這些鍵刪掉。

## F3c-3c：GameCore 與執行器拿掉方格（schema 仍是 27）

fixture 一個位元組都沒動。執行器（`Tests/GameCoreTests/GoldenScenario.swift`）不再有方格的指令、觀察與寫法，遇到時拒絕並說明方格在 Stage F3c 移除：

- 指令 `buildTrack`、`buildTurnout`、`buildCrossing`、`removeTrack`、`buildStation`、`extendStation`、`setTrainContinuation`；觀察 `connectedNeighbors`、`isConnected`、`route`、`routeToStation`、`platforms`、`platformTracks`、`exits`、`trackSections`；結果 `tileOccupied`、`invalidTrackConnections`、`noTrackToRemove`、`trackInUse`、`invalidStationTile`。
- `node`／`link` 位置、`node`／`link` 資源、`{x, y, annexes}` 的車站。
- schema 27 還寫的最終狀態 `tracks`、列車的 `trail` 與 `movement.continuation`：照舊讀寫，但只能是 `[]`。路線行程的一段只有 `path`（方格的 `route` 拿掉）。

這三個 key 在 schema 28（F3c-4）拿掉，見上面的「Schema 版本紀錄」。

## Phase 5F：跨路線的乘客（schema 35）

- 新指令 `setPassengerRoutingMode`、`setStationOperationMode`；最終狀態可以有 `passengerRoutingMode`（只在 `"network"` 時寫出）與車站的 `operationMode`（只在不是 `normalFlow` 時寫出）；等車群組在兩個整分鐘之間下車轉乘時寫成 `sinceSeconds`（取代 `since`），並帶可上車的 `readyAtSeconds`。三者都是選填，舊的 fixture 不必改，schema 30 到 34 照樣讀取：**沒有任何既有 fixture 的預期值改變**。
- `network-passengers.json`：兩條相距 100 m 的軌道、四站、兩線，A 與 C 之間只能步行轉乘（passage 級，Ci 參考的 15 分 × 1.2 轉乘懲罰、5 km/h 步行、最小轉乘 120 秒），接著關閉、重開 B' 並讓 A 進站管制。預期值由 GameCore 記錄後逐項依規則人工核對（守恆、旅程、轉乘時刻），沒有獨立的計算器；`ReferenceWorld` 只實作直達路徑，所以 `ReferenceWorldGoldenTests` 跳過用到這兩個指令的 fixture。

## Phase 6a：土地（schema 36）

- 新指令 `foundTowns`、`setLand`，新結果 `invalidLand`，新觀察 `landCatchment`、`landCell`，最終狀態選填的 `land`（ARCHITECTURE 決策 72）。沒有土地的世界不寫 `land`，舊的 fixture 不必改，schema 30 到 35 照樣讀取：**沒有任何既有 fixture 的預期值改變**。
- `land-towns.json`：32 × 24 格（2048 × 1536 m）的世界，先以 `setLand` 驗證順序不拘、世界外與重複的格被拒絕且土地不變，再以種子 1 建立城鎮（只有第一座落在這個世界裡）。每一格的居民、就業與 800 m 腹地的總數都依規則手算，並另以獨立的 Python 實作（含 FNV-1a 抽籤）核對；`LandTests` 另有一份逐格重算的參考實作。`ReferenceWorld` 沒有土地，所以 `ReferenceWorldGoldenTests` 跳過用到土地的 fixture。
- `land-demand.json`（決策 73）：三格土地與三站，經營模式。開啟土地需求之前車站沒有需求；開啟後 West 單獨分到住宅與辦公兩格，之後蓋的 Annex 依距離權重 1000 與 975 以最大餘數法分走一部分，Market 單獨分到商店格；土地決定運量時設定需求被拒絕（`stationDemandFromLand`），自由模式可以設定，切回經營模式時土地重新決定。每個數值都手算，並另以獨立的 Python 實作核對。
- `land-towns.json` 的城鎮數值是決策 73 加倍後的密度（中心格 260 人）；這份 fixture 和密度的改變在同一個尚未合併的 PR 裡。

## Phase 6c-1：城市建物（schema 37）

- 新指令 `setCityBuildings`、`setTownGrowth`，新觀察 `building`，最終狀態選填的 `cityBuildings`（ARCHITECTURE 決策 74）。城市建物關閉的世界不寫 `cityBuildings`，舊的 fixture 不必改，schema 30 到 36 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有土地與建物，`ReferenceWorldGoldenTests` 跳過這兩份；`BuildingTests` 另有逐格重算的參考實作。
- `city-buildings.json`：32 × 24 格的世界。容量表（每層 1536 m²、居民 48 m²、就業 32 m²、2／6／18／40 層、住宅占樓板 7／2／1 八分之一）、依主要用途選最低足夠的密度（住宅格看居民、商辦格看就業，另一項取表上的值與現有人數較大者）、四級都放不下的既有存量、以列與行編號、拒絕的土地不改建物、關閉再開啟得到同樣的建物，以及種子 1 的第一座城鎮的 437 棟（88 D1、188 D2、134 D3、27 D4）。
- `city-buildings-growth.json`：2 × 2 格的世界、economy.json 的路線與列車，經營模式、土地需求、城鎮成長與城市建物都開啟。第二個午夜三站各以 12‰ 成長，各加 1 位居民與 1 個就業；Alpha、Beta 各在離它最近的空格蓋 4 人住宅，同時建立住宅 D1 建物（編號 3、4），Gamma 沒有空格可蓋。土地仍長到每格 400／1200，建物在 6c-1 不升級。土地與建物的值手算；鐵路、乘客與帳的值取自 GameCore（同 economy.json），成長率由它們的抵達數推得。
- 兩份的建物與土地都另以獨立的 Python 實作核對：`python3 -I tools/golden-checks/city_buildings.py --check`。

## Phase 6c-2：容量接上成長與自動升級（schema 38）

- 新觀察 `townGrowth`（ARCHITECTURE 決策 75）。沒有用到它的 fixture 不必改，schema 30 到 37 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`city-buildings-growth.json`（schema 37）的格在那一晚都沒有滿、也沒有碰到容量，所以在 6c-2 的規則下結果相同。`ReferenceWorldGoldenTests` 跳過用到它的 fixture；`CityGrowthTests` 另有逐格重算的參考實作。
- `city-buildings-raise.json`：8 × 2 格的世界、economy.json 的路線與列車。第二個午夜三站都服務 1000‰、可達 2 站：依車站編號，Alpha 升 1、2 號，Beta 略過它們、升 5、7 號，Gamma 升 8、9 號，10 號是 Gamma 的第三格不升；D4（3 號）、既有存量（4 號）不升；差一人的 503 人住宅當晚長滿 504 但不升；之後的成長每格停在建物容量，放不下的捨棄。三站各在最近的空格蓋 4 人住宅與 D1 建物。土地與建物的值由獨立的 Python 實作（`python3 -I tools/golden-checks/city_growth.py`）從規則與觀察到的服務量測算出；鐵路、乘客與帳的值取自 GameCore（同 economy.json）。

## Phase 6c-3：地價（schema 39）

- 新觀察 `landValue`（ARCHITECTURE 決策 76）。沒有用到它的 fixture 不必改，schema 30 到 38 照樣讀取：**沒有任何既有 fixture 的預期值改變**。地價只是查詢，不在最終狀態裡。`ReferenceWorldGoldenTests` 跳過用到它的 fixture；`LandValueTests` 另有逐格的參考實作。
- `land-value.json`：8 × 2 格的世界、economy.json 的路線與列車。量測之前每格只有基準（住宅 D2 2500、商業 D2 3750、辦公 D4 7000、既有存量 4000、空格 1000），世界外的格沒有；第二個午夜三站都量到 1000‰、可達 2 站之後，每格依最近（w 最高）的站加上服務與可達溢價，兩站同分時取編號小的；自由模式又只剩基準。每個地價都依規則手算，並以獨立的 Python 實作（`python3 -I tools/golden-checks/land_value.py`）從觀察到的建物與量測核對；鐵路、乘客與帳的值取自 GameCore（同 economy.json）。

## 決策 91：八種土地用途（schema 40）

- 土地與建物的 `use` 多了 `"industrial"`（工業物流）、`"civic"`（學校與公共設施）、`"leisure"`（觀光休閒）、`"agricultural"`（農業）、`"park"`（公園，沒有人），車站需求的 `kind` 多了 `"civic"`；公園有人、或其他用途沒有人時是 `invalidLand`。只讀 schema 39 的讀取端不認得這些名稱，所以用到它們的 fixture 是 schema 40；沒有用到的 fixture 不必改，schema 30 到 39 照樣讀取。地價的觀察沒有改：公園的 600 溢價只在 `value` 裡（`value` − `base` − 兩個溢價）。
- `land-uses.json`（新）：32 × 24 格、經營模式、城市建物開啟。公園有人與工廠沒有人都被拒絕；六格新用途的建物（工廠 D2 0／288、學校 D2 50／252、觀光 D4 160／1680、農地 D1 16／72、公園 D1 沒有人、第二所學校 D4）；School 只分到第二所學校，1000 個就業 → 400 旅次、`civic`；Works 分到第 5 列的五格，觀光 900 人最多 → 503 旅次、`scenic`；地價：公園 1200 + 600、4 格外的工廠 1875 + 600、遠的學校 5000、6 格的空格 1600、7 格的 1000。每個數值都手算（寫在 description 裡）。
- **改變的既有預期值**（決策 91 改了空白地圖的城鎮：核心外的格依新的抽籤 `town.<n>.district.<dr>.<dc>` 有學校、觀光、公園與工廠，半徑外三格有農地 `town.<n>.farm.<dr>.<dc>`；其餘的格與之前完全相同）。兩份都改成 schema 40，description 寫了新舊值：
  - `land-towns.json` 第 14 步：第 12 列第 20 欄（d² = 16，內圈）抽到 2，從 230 人的住宅變成沒有人的公園。
  - `land-towns.json` 第 15 步：第 27 欄（d² = 121，外圈）抽到 0，從 41 人的住宅變成 82 個就業的工廠（2 × 41）。
  - `land-towns.json` 第 17、18 步與最終狀態：Middle 的腹地 50,189／33,276 → 44,394／42,396，Edge 21,555／18,558 → 19,142／22,227，整座城鎮 437 格、50,189／33,276 → 469 格（多了 32 格農地）、44,457／42,564。
  - `city-buildings.json` 第 28–31 步：農地排在前面，所以中心格的辦公 D4 從 219 號變 238 號、商業 D4 從 222 號變 241 號；第 20 欄從住宅 D3（223 號）變成公園 D1（242 號，沒有人）；第 27 欄從住宅 D1（230 號）變成工廠 D1（249 號，0／96）。最終狀態 437 棟（88／188／134／27）→ 469 棟（123 D1、189 D2、130 D3、27 D4）。
  - 新值都先由 GameCore 取得，再以更新後的 `python3 -I tools/golden-checks/city_buildings.py --check`（照決策 91 的規則重寫的第一座城鎮）與另一份手寫的 Python 腹地計算核對，`LandTests` 的逐格參考實作也照新規則重寫。其他 fixture 的預期值都沒有改變。

## 決策 92：玩家建物（schema 41）

- 新指令 `placeBuilding`、觀察 `placedBuilding`、結果 `buildingOverlaps`、`buildingOnTrack`、`buildingOnStation`，最終狀態選填的 `placedBuildings`（ARCHITECTURE 決策 92，城市建造 P0-A）。schema 40 是八種土地用途（決策 91）。沒有玩家建物的世界不寫 `placedBuildings`，舊的 fixture 不必改，schema 30 到 40 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有建物，`ReferenceWorldGoldenTests` 跳過用到它們的 fixture；`PlacedBuildingTests` 另有線段與正方形相交的抽樣比對。
- `placed-buildings.json`：320 m 見方的世界。小住宅 1、相鄰（只碰到邊）的商店 2；和兩者重疊的辦公大樓被拒絕（指名較小的 1）；超出世界的小住宅被拒絕（指名中心）；一條直的軌道之後，離中心線 127 的小住宅被拒絕、剛好 128 的是 3；車站之後，離站點 127 的辦公大樓被拒絕、128 的是 4；5 號不存在。每個值都手算，寫在 description 裡。

## 決策 94：公司的建物（schema 42）

- 新指令 `removePlacedBuilding`（`building`：建物的 ID）、結果 `unknownPlacedBuilding`（帶 `building`）、帳本的新種類 `dailyProperty`、`buildingDemolition` 與項目 `propertyRent`、`propertyUpkeep`、`propertyTax`、`propertyDemolition`，每日帳的 `propertyRevenue`、`propertyCost`（是 0 時不寫），`placedBuilding` 觀察與最終狀態的 `placedBuildings` 多了選填的 `residents`、`jobs`、`buildingCost`、`landCost`（是 0 時不寫）（ARCHITECTURE 決策 94，城市建造 P0-C1）。schema 41 的建物都是免費、空的，所以那些欄位都不寫，舊的 fixture 不必改，schema 30 到 41 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`placed-buildings.json` 沒有設定經營模式（自由模式），建物仍然免費、預期值不變。`ReferenceWorld` 沒有建物，`ReferenceWorldGoldenTests` 跳過 `removePlacedBuilding`。
- `company-buildings.json`：經營模式、$300,000、沒有車站（每格都是空地的基準地價 1,000 美分／m²）。小住宅 2,048,000 + 256,000、辦公大樓 24,576,000 + 1,024,000；商店要 5,184,000、只剩 2,096,000，`insufficientFunds`；拆小住宅付 230,400，餘額 1,865,600，寫成一列 `buildingDemolition`（`propertyDemolition`），算進第 0 天的 `propertyCost`；再拆一次與不存在的 9 號都是 `unknownPlacedBuilding`。每個值都手算，寫在 description 裡。入住、租金與每日收支需要好幾個午夜與車站的服務，由 `CompanyBuildingsTests` 手算驗證。

## 決策 95：收購與拆遷（schema 42，不動）

- 沒有新的指令、觀察或欄位：收購併入 `placedBuilding` 的 `landCost`，搬進來的人是 `residents`、`jobs`，拆遷是帳本的 `buildingDemolition` 列與每日帳的 `propertyCost`，都是 schema 42 已有的。**沒有任何既有 fixture 的預期值改變**（規則只在玩家建物存在時改變結果；`placed-buildings.json` 的軌道與車站都離建物 2 m 以上，也沒有土地）。
- `company-buildings-clearing.json`：經營模式、$4,000,000、城市建物開啟、沒有車站。辦公大樓蓋在 D4 住宅格的中央，收購價（61,440 m² × 4,000 ＋ 1,600 m² × 4,000）× 120% = 302,592,000，加上辦公大樓本身 24,576,000 + 4,096,000；1,000 位居民與 3 個就業搬進來，最多 16 與 168：16 與 3；那一格土地與城市建物不見，隔壁的商店格不受影響。小住宅之後被一段直線軌道穿過，付 1,200 + 230,400；離辦公大樓不到 2 m 的車站付 1,000 + 33,126,400。每個值都手算，寫在 description 裡。

## 決策 98：土地分區（schema 43）

- 新指令 `setZone`、觀察 `zone`、結果 `invalidZoneArea`，最終狀態選填的 `zones`，`landValue` 觀察多了選填的 `companyPremium`（不是 0 時才寫）（ARCHITECTURE 決策 98，城市建造 P0-B）。沒有分區的世界不寫 `zones`，地價也沒有 `companyPremium`（只有劃了用途分區的格才有），舊的 fixture 不必改，schema 30 到 42 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有土地，`ReferenceWorldGoldenTests` 跳過用到分區的 fixture；`ZoningTests` 另外手算驗證成長、升級與保護區。
- `zoning.json`：`city-buildings-growth.json` 的世界、土地與鐵路，(1, 1) 劃商業區、(1, 0) 劃不開發。第二個午夜 Alpha 的新格蓋在劃了用途的空格 (1, 1)，是商業（1 位居民、12 個就業，D1 商業建物 3 號），不必在有人的格旁邊；Beta 只剩 (1, 0) 這個空格，是不開發，所以不蓋。土地 3 格、244／255，Gamma 的需求 66 → 67（手算的腹地分配）。超出世界的矩形是 `invalidZoneArea`。
- `zoning-land-value.json`：自由模式、沒有車站與土地（每格都是空地的 1,000）。小住宅的中心在 (10, 12) 的中點；劃了辦公區、中點在 400 m（25,600）內的 (10, 12)、(10, 10) 地價加 600；不開發的 (11, 12)、沒有分區的 (10, 13)、28,672 外的觀光區 (10, 19) 不加；清除 (10, 12) 的分區後回到 1,000。每個值都手算，寫在 description 裡。

## 決策 105：水域（schema 44）

- 新指令 `setWater`、觀察 `water`、結果 `invalidTerrain`、`onWater`（帶 `row`、`column`），最終狀態選填的 `water`（水域格數）（ARCHITECTURE 決策 105，地形與土地狀態的第一步）。沒有水的世界不寫 `water`，舊的 fixture 不必改，schema 30 到 43 照樣讀取：**沒有任何既有 fixture 的預期值改變**（規則只在有水時改變結果；空白地圖沒有水）。`ReferenceWorld` 沒有土地，`ReferenceWorldGoldenTests` 跳過用到水域的 fixture；`TerrainTests` 另外手算驗證成長、分區、建物、按塊讀入與存檔。
- `water-terrain.json`：`zoning.json` 的世界、土地與鐵路，(1, 1) 是水。土地蓋在 (1, 1) 是 `invalidLand`；水蓋在有土地的 (0, 0)、或同一格列兩次是 `invalidTerrain`；(1, 1) 劃商業區是 `onWater`，第 1 列第 0–1 欄劃商業區只劃到 (1, 0)；小住宅蓋在 (1, 1) 中央或跨 (1, 0)／(1, 1) 的邊都是 `onWater`。第二個午夜 Alpha 腹地裡的空格 (1, 0) 是不開發、(1, 1) 是水，都跳過，不蓋新格（`zoning.json` 的 (1, 1) 變成商店）。土地 2 格、243／243，三站各 65 人次（`zoning.json` 是 66、66、67）。土地、建物、分區與水手算，鐵路、乘客與帳由 GameCore 取得，除了需求都和 `zoning.json` 相同。

## 決策 111：水岸建物與臨水地價（schema 45）

- 新結果 `needsShore`，`landValue` 觀察多了選填的 `waterPremium`（不是 0 時才寫：中點離水格不到 160 m 的格 600），`placeBuilding` 的 `kind` 多了 `wharf`、`marina`（ARCHITECTURE 決策 111）。沒有水的世界地價沒有 `waterPremium`，舊的 fixture 不必改，schema 30 到 44 照樣讀取：**沒有任何既有 fixture 的預期值改變**（`water-terrain.json` 沒有觀察地價，也沒有蓋成建物）。
- `waterfront.json`：自由模式、8 × 8 格、第 0、1 列是水。遊艇港整個在陸地或整個在水上都是 `needsShore`；跨第 1／2 列的漁人碼頭與遊艇港蓋得起來；小住宅跨岸是 `onWater`。地價：水格 (0, 0) 與離水 128 m 的 (3, 4) 是 1,600（加 600），192 m 的 (4, 4) 與 (7, 7) 是 1,000。每個值都手算，寫在 description 裡。

## 決策 115：陡坡（schema 46）

- 新指令 `setSteep`（`runs`：`[{ "row", "column", "count" }]`，每段 1 到 65,536 格，和 `setWater` 一樣）、觀察 `steep`（`{ "steep": true }`）、結果 `onSteepSlope`（帶 `row`、`column`），最終狀態選填的 `steep`（陡坡格數；沒有時不寫）（ARCHITECTURE 決策 115）。舊的 fixture 不必改，schema 30 到 45 照樣讀取：**沒有任何既有 fixture 的預期值改變**（空白地圖沒有陡坡）。
- `steep-slopes.json`：自由模式、8 × 8 格、第 0 列是水、第 4–7 列 × 第 4–7 欄是陡坡。陡坡蓋在水上是 `invalidTerrain`；小住宅蓋在 (5, 5) 是 `onSteepSlope`；整個陡坡的矩形劃分區是 `onSteepSlope`（指名第一格 (4, 4)），跨平地與陡坡的矩形只劃到平地的三格；陡坡不改地價（1,000）。每個值都手算，寫在 description 裡。

## 決策 124：地面高度（schema 47）

- 新指令 `setGround`（`blocks`：`[{ "row", "column", "heights": [17 × 17 公尺] }]`）、觀察 `groundHeight`（`point`；`{ "found": true, "groundHeight": n }`，世界單位）、結果 `invalidGround`，最終狀態選填的 `groundBlocks`（讀過的區塊數；沒有時不寫）（ARCHITECTURE 決策 124，「軌道與地形的高度」的第一步）。這一步沒有規則讀地面高度，舊的 fixture 不必改，schema 30 到 46 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有土地，`ReferenceWorldGoldenTests` 跳過用到地面的 fixture；`GroundTests` 另外手算驗證內插、捨入、區塊的邊與存檔。
- `ground-height.json`：自由模式、2 × 1 個區塊。沒有讀過地面時 (2048, 1024) 是 0；區塊 (0, 0) 的角點是 10 r + c 公尺（一個平面，內插剛好是 (10 y + x) / 64）：(2048, 1024) 是 192，(31, 0) 是 0、(32, 0) 是 1（四捨五入時 0.5 進位），(65535, 61440) 是 10624；沒有讀過的區塊 (0, 1) 找不到。沒有區塊、重複讀 (0, 0)、或連同世界外的 (1, 0) 都是 `invalidGround` 而且什麼都不讀。區塊 (0, 1) 只有角點 (1, 1) 是 64 m：第一格的中點是 16 m（1024），四分之三處是 36 m（2304）。每個值都手算，寫在 description 裡。

## 決策 124 的 H2：軌道量地面（schema 48）

- 新指令 `mapGround`（世界有地面，還沒讀任何區塊），`buildTrackEdge` 的 `structure` 多了 `"automatic"`，新結果 `groundNotLoaded`、`trackOverWater`、`structureTooHigh`，最終狀態的邊多了選填的 `sections`（`[{ "kind", "lengths" }]`，`kind` 是 `surface`、`embankment`、`cutting`、`viaduct`、`bridge`、`tunnel`；只有自動的邊有）。沒有地面的世界照 Stage S4 的規則與價格，舊的 fixture 不必改，schema 30 到 47 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有土地，`ReferenceWorldGoldenTests` 跳過用到地面或自動結構物的 fixture；`TrackSectionTests` 另外手算驗證每個分界、併段、切邊、拆遷與存檔。
- `terrain-track.json`：自由模式、2 × 1 個區塊、軌道每 16 m 100。`mapGround` 後 (2048, 1024) 找不到地面、蓋節點是 `groundNotLoaded`。區塊 (0, 0) 是 20 m 深的谷（角點欄 20、20、0、0、20 m）：20 m 高的自動邊 16 段，中點離地 0、0、0、160、480、800、1120、1280 × 4、1120、800、480、160、0，分成地面 3、路堤 2、高架 8，最後 3 段地面太短併入高架：地面 3、路堤 2、高架 11，費用 3800 + 土方 185 + 墩高 250 = 4235。區塊 (0, 1) 平地、(0, 18) 是湖：8 m 高的強制高架過湖是 `trackOverWater`；自動是路堤 7、橋 4、路堤 5，費用 2800 + 土方 2394 = 5194。湖上的車站是 `onWater`。每個值都手算，寫在 description 裡。

## 決策 129：站前長得快、九成滿就改建（schema 49）

- 沒有新的指令、觀察、結果或欄位。schema 49 表示這一版的城市成長規則（ARCHITECTURE 決策 129）：建物的主要人數到表上的九成以上就算滿（原本要到表上的數），成長中車站 256 m（16,384 單位）內的站前以三倍的成長率長：一晚加 `((R + 2F) × g + 500) / 1000`（`F` 是輪到這站時站前各格的人數），依各格人數、站前的格算三倍，以最大餘數分配。schema 30 到 48 照樣讀取。依舊規則寫成的讀取端算不出下面五份的值，所以這五份改成 schema 49，description 寫了新舊值；其他 fixture 沒有成長中的土地，預期值都沒有改變。
- **改變的既有預期值**（新值都先由 GameCore 取得，再由照決策 129 改寫的 `python3 -I tools/golden-checks/city_growth.py`、`python3 -I tools/golden-checks/city_buildings.py --check` 與另一份手寫的 Python 腹地與需求計算核對；`CityGrowthTests`、`LandDemandTests` 的逐格參考實作也照新規則改寫）：
  - `city-buildings-growth.json`（schema 37 → 49）：2 × 2 格的世界每一格都在三站的站前。午夜開始時辦公 (0, 1) 有 D2 252 個就業中的 240 個（952‰），滿了，Alpha 把它升成 D3（第 47 步：D2 24／252 → D3 72／756）。每站一晚加 7 位居民、7 個就業，不再是 1 和 1：Alpha (80 + 2 × 240) × 12 = 6720 → 7；Beta (80 + 2 × 251) × 12 = 6984 → 7；Gamma (80 + 2 × 262) × 12 = 7248 → 7。第 42 步 (0, 0) 的居民 243 → 261，第 43 步 (0, 1) 的就業 243 → 261。最終狀態：土地 251／243 → 269／261，建物 D2 1、D3 1 → D2 0、D3 2，三站的需求 66、66、66 → 71、70、71（依近遠分配的 177、176、177 人）。
  - `zoning.json`（schema 43 → 49）：同一個世界，辦公同樣由 Alpha 升成 D3；每站一晚 7 和 7（Beta 的站前 248 位居民、259 個就業，Gamma 255、266）。第 51 步 (0, 0) 243 → 261、第 52 步 (0, 1) 243 → 261。最終狀態：土地 244／255 → 262／273，建物 D2 1、D3 1 → D2 0、D3 2，需求 66、66、67 → 71、71、72。
  - `water-terrain.json`（schema 44 → 49）：同上，沒有 (1, 1)。第 61 步 243 → 261、第 62 步 243 → 261。最終狀態：土地 243／243 → 261／261，建物 D2 1、D3 1 → D2 0、D3 2，需求 65、65、65 → 70、70、70。
  - `city-buildings-raise.json`（schema 38 → 49）：8 × 2 格，第 0–3 欄是三站的站前，第 4 欄是 Beta 與 Gamma 的，第 5–7 欄都不是。503 位居民的 D3 住宅（6 號）有 998‰，現在是滿的，所以 Beta 升 5、6 號，Gamma 升 7、8 號，9 號留在 D1（第 64 步：D3 → D4 1120／240；第 70 步：9 號 D2 168／36 → D1 56／12）。成長：Alpha (1148 + 2 × 2788) × 12 = 80688 → 81 位居民、(51 + 2 × 72) × 12 → 2 個就業；Beta 81 與 4；Gamma 82 與 5。第 53 步 (0, 0) 56 → 62，第 55 步 (0, 1) 72 → 77，第 61 步 (0, 4) 86 → 89，第 63 步 (0, 5) 504 → 513。第 50–52 步的 `lastGrowth` 4、4、6 → 8、12、12。最終狀態：土地 3530／158 → 3545／166，建物 D1 4、D2 5、D3 2、D4 1 → D1 5、D2 4、D3 1、D4 2，需求 482、492、501 → 484、496、504。
  - `land-value.json`（schema 39 → 49）：沒有別的建物到九成，升級不變，地價也不變（地價不讀人數）。土地長得比較多：最終狀態 2170／1721 → 2182／1789，需求 511、519、526 → 522、529、537；第 48–50 步的 `lastGrowth` 5、9、11 → 27、29、32（從 508、514、520 算起）。

## 決策 130：出售公司的建物（schema 50）

- 新指令 `sellPlacedBuilding`（`building`）、觀察 `buildingSale`，以及 `financeReport` 每一期選填的 `saleProceeds`、`saleBookValue`（是 0 時不寫）（ARCHITECTURE 決策 130，城市建造 P0-D）。結果沒有新的：不存在的建物照舊是 `unknownPlacedBuilding`。出售不寫帳本列（和買進一樣只記在資本日），所以 `accounts` 的形式不變。沒有出售的世界不會有這些欄位，schema 30 到 49 照樣讀取：**沒有任何既有 fixture 的預期值改變**。`ReferenceWorld` 沒有建物，`ReferenceWorldGoldenTests` 跳過 `sellPlacedBuilding` 與 `buildingSale`。
- `company-buildings-sale.json`：`company-buildings-clearing.json` 的世界（經營、$4,000,000、城市建物開啟、沒有車站）。辦公大樓照舊收購 D4 住宅，帳上 331,264,000，入住 16 + 3 = 19／184；小住宅 2,304,000，空的。售價 = 目前土地使用權 × 95% ＋ 建物帳面價值（過半全額，以下 × 入住 × 2 ÷ 容量）：辦公大樓那一格已收購，是空地的 1,000 美分／m²，1,024,000 × 95% = 972,800，建物 ⌊24,576,000 × 38 ÷ 184⌋ = 5,075,478，共 6,048,278；小住宅 243,200 ＋ 0。賣掉辦公大樓後它的 16 位居民與 3 個就業變成 (5, 5) 的辦公格，城市蓋上 D1 辦公（3 號）；空的小住宅不留土地；再賣一次是 `unknownPlacedBuilding`。第 0 天的報表：出售收入 6,291,478、帳面價值 333,568,000。每個值都手算，寫在 description 裡；價格的入住比例、折舊與帳的其他情形由 `BuildingSaleTests` 手算驗證。

## 決策 133：路線照班次發車（schema 51）

- 新指令 `setLineRuns`（`line`、`lineRuns`）、結果 `invalidLineRuns`；最終狀態的路線有班次時另寫 `runs` 與 `runDays`（每班最後一次開出的遊戲日，沒開過是 `null`）（ARCHITECTURE 決策 133）。
- 參考模型（`ReferenceWorld`）不跑班次，所以用到 `setLineRuns` 的 fixture 不在 `ReferenceWorldGoldenTests` 裡重播（同土地），由 `LineRunsTests` 驗證。
- `line-runs.json`（新）：`line-dispatch.json` 的直線軌道，Alpha、Beta、Gamma 三站，路線 Main 停三站。班次：Alpha 00:10 開往 Gamma（Beta 00:15–00:16、Gamma 00:20）、Gamma 00:30 開回 Alpha（Beta 00:35–00:36、Alpha 00:40），以及只在週六、週日開的 Beta 00:50 → Alpha 00:55（`days` 65）。
  - 拒絕：不存在的路線、起訖同站、時刻數不對、時間倒退、`days` 0。
  - 班距：往 Alpha 的方向兩班較多，三班的第一個出發到最後一個出發 600 → 3000 秒，2400 ÷ (2 − 1) = 40 分鐘；列車數是指派的 1 列。
  - 有班次的路線不能加停站模式（`invalidLinePattern`）、不能改成環線（`invalidLineRuns`）。
  - 第 5 分鐘（出發前 5 分鐘）派出 Blue，時刻表照班次：Alpha 到 5、開 10，Beta 15／16，Gamma 20；列車在跑時改班次是 `trainServiceActive`。
  - 第 24 分鐘停在 Gamma、沒有服務；第 25 分鐘回程派出，先折返（它面向 Gamma 進站）：Gamma 到 25、開 30，Beta 35／36，Alpha 40。週末的班次第 0 天（星期一）不開，`runDays` 是 `[0, 0, null]`。
  - 最終狀態第 60 分鐘：餘額 1,000,000 − 6 段軌道 × 1,000 − 3 站 × 50,000 − 1 列 × 200,000 = 644,000；Blue 停在 Alpha（第 2 條邊反向的終點）。時刻與餘額手算；列車的位置取自 GameCore，和 `line-dispatch.json` 相同。


## 決策 155：貨運（schema 58）

- 新指令 `enableFreight`、`buildFreightFacility`（`station`）、`setLineFreight`（`line`、`enabled`）；新結果 `freightNotEnabled`、`freightFacilityExists`（`station`）、`noFreightFacility`（`station`）。最終狀態有貨運時另寫 `freight`（`facilities`、`loads`、`pendingRevenue`、`produced`、`delivered`、`spilled`、`lost`），貨運路線另寫 `"freight": true`；沒有貨運時都省略。
- 參考模型（`ReferenceWorld`）沒有土地與貨運，所以用到貨運指令的 fixture 不在 `ReferenceWorldGoldenTests` 裡重播（同土地），由 `FreightTests` 驗證。
- `freight.json`（新）：8,192 × 4,096 單位，Alpha (1536, 512) 與 Gamma (5632, 512)，經營模式；第 0 列第 0 行 100 個就業的工業格（中點 (2048, 2048) 離 Alpha 近），路線 Goods 連兩站。
  - 沒打開貨運前建貨運場、把路線改貨運路線都被拒（`freightNotEnabled`）；打開後不存在的車站 9 被拒（`unknownStation`），Alpha 第二座被拒（`freightFacilityExists`）。
  - 兩座貨運場各 5,000,000，路線改貨運路線；開到第 3 小時（180 分鐘）：100 個就業 × 500 = 50,000 千分之一噸一天，每個整點（第 0、1、2 小時）做 50,000 千分之一噸，各得 2 噸，共 6 噸，全在 Alpha，Gamma 沒有。
  - 餘額 100,000,000 − 2 × 1,000（車站）− 2 × 5,000,000（貨運場）− 2 × 3,600（兩個結算過的小時，每站 18 元的營運成本）= 89,990,800。
- 每個值都是手算的。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 156：建材（schema 59）

- 新指令 `enableBuildingMaterials`、`setFreightProduct`（`station`、`kind`：`goods` 或 `materials`）；新結果 `buildingMaterialsNotEnabled`。最終狀態的 `freight` 另有 `buildingMaterials`、`materials`（`[{"station", "tons"}]`）、`materialsReceived`、`materialsSupplied`、`materialsUsed`、`materialsLost`，貨運場的 `product`、車上貨物的 `kind`；關閉、空的、0 或一般貨物時都省略，所以 `freight.json`（schema 58）照舊。
- `materials.json`（新）：`freight.json` 的兩站與工業格，沒有路線。貨運場在 Alpha。建材沒打開前不能改出建材（`buildingMaterialsNotEnabled`）；沒有貨運場的 Gamma 不能改（`noFreightFacility`）。打開後 Alpha 出建材，開一天又一分鐘：
  - 午夜（第 0、1440 分鐘）每站各得 60 噸在地供應，各 120 噸，共供應 240 噸；
  - 貨運場在第 0 到第 24 個整點各做 50,000 千分之一噸，共 1,250,000：52 噸，餘 2,000；
  - 沒有路線，沒有營運成本：餘額 100,000,000 − 2 × 1,000 − 5,000,000 = 94,998,000。
- 每個值都是手算的。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 157：城市用建材成長（schema 60）

- 沒有新指令；用 schema 59 的 `enableBuildingMaterials`。
- `materials-growth.json`（新）：`city-buildings-raise.json` 打開建材。每站有第一個午夜由公路運來的 60 噸。第二個午夜：
  - 升級用新增樓層的樓地板 ÷ 200 m²／噸，無條件進位：D1→D2 31 噸、D2→D3 93 噸、D3→D4 169 噸；依選出的順序，第一個付不起的停下當晚的升級；新的一格 16 噸。
  - Alpha 升級 (0, 0) 到 D2（剩 29 噸），付不起 (0, 1)；Beta 升級 (0, 1)，付不起 (0, 4)；Gamma 升級 (0, 4)，付不起 (0, 5) 到 D4。
  - 三站都缺料，成長率都變成四分之一（12 → 3 千分比），各蓋一格新的（剩 13 噸）。之後那個午夜各再得 60 噸：73 噸，共用掉 141 噸、供應 360 噸。
- 最終狀態的 `freight` 另有 `lastShort`（決策 158：當晚缺料的車站，沒有時省略）：`[1, 2, 3]`。
- `tools/golden-checks/city_growth.py` 獨立算出每一個值（同一支程式也照舊驗 `city-buildings-raise.json`）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 160：購買擴建地圖（schema 61）

- 新指令 `enableMapExpansion`（`row`、`column`：擁有的那一塊；`seed`：買下的一塊長城鎮用的種子，省略就不長）、`buyMapTile`（`row`、`column`）；新結果 `mapExpansionNotEnabled`、`invalidMapTile`、`mapTileOwned`、`mapTileNotAdjacent`、`mapExpansionLocked`（`riders`：需要的每日運量）、`mapTileNotOwned`（`row`、`column`）。最終狀態有擴建地圖時另寫 `mapExpansion`（`owned`：`[[row, column], …]`，`bestDayRiders` 與 `townSeed` 不是 0、有值時才寫）；沒有時省略，所以既有 fixture 照舊。
- 參考模型（`ReferenceWorld`）沒有地圖區塊，所以用到這兩個指令的 fixture 不在 `ReferenceWorldGoldenTests` 裡重播（同土地），由 `MapExpansionTests` 驗證。
- `map-expansion.json`（新）：5 × 5 塊、每塊 1,048,576 單位（5,242,880 見方）的世界，自由模式，起始 2,000,000,000。
  - 還沒打開前買地被拒（`mapExpansionNotEnabled`）；第 5 列不在世界裡（`invalidMapTile`）；打開後只擁有中央 (2, 2)：x、y 2,097,152 到 3,145,727。
  - x = 2,000,000 在 (2, 1)，那裡的車站被拒（`mapTileNotOwned` 2, 1）；中央 (2,621,440) 的車站蓋好。(0, 0) 不相鄰、(2, 2) 已擁有、(2, 5) 在世界外。
  - 自由模式不看運量：(2, 1) 花 1 塊 × 500,000,000 = 500,000,000，之後 x = 2,000,000 的車站蓋好。改成經營模式後第 3 塊要最佳一天 2 × 100,000 = 200,000 人次，最佳是 0（`mapExpansionLocked` 200,000）。
  - 餘額 2,000,000,000 − 2 × 1,000（車站）− 500,000,000 = 1,499,998,000；自由模式不記資產。
- 每個值都是手算的。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 162 的修正：颱風天的旅次（`typhoon-demand.json`，schema 62）

- 沒有新的指令、觀察或結果，只用 schema 62 已有的 `setDisruptions`（`seed`）、`weather`、`typhoons` 與 `demand`。
- 規則：每個出發站照平常的比例（各目的地的每日旅次）分配當天的旅次，不看颱風。
  - 每一對起訖站再乘上兩端颱風倍數中較小的那個，四捨五入。
  - 颱風減少進出它吹到的車站的旅次。兩端都在颱風裡只減一次。被減掉的旅次不會轉給別站。
- 參考模型沒有天氣，這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `WeatherTests` 驗證。
- `typhoon-demand.json`（新）：
  - 情境：`weather.json` 的世界與種子 7。Home（1，住宅）、Office（2，辦公）、Port（3，辦公）、Town（4，住宅）各每天 1000 人次，在 Main 線上。時鐘在第 194 天（7 月 15 日，台灣與英國都沒有假日）。
  - 沒有種子：每站的 1000 人次依每日旅次分給另外三站，334、333、333（多的 1 人次給編號小的）。
  - 種子 7、台灣、標準：
    - 第 194 天下雨。`weather.194` 抽到 414，7 月不在雷雨的 250 以下、在 450 以下，全網 −100‰：900 人次，每對 300。
    - 第 0 年的颱風第 194、195 天吹，中心 (2865, 1399)、半徑 5431。Home（距離 1336）與 Office（2770）在裡面，Port（6863）與 Town（8911）不在。
    - Home→Office 300 × 200 ÷ 1000 = 60（五分之一，不是二十五分之一）；Home→Port 60；Town→Home 60；Town→Port 不受影響，300。
  - 英國、種子 7：同樣下雨、沒有颱風，每對 300。所以 Town→Port 和沒有颱風時一樣，沒有旅客被轉過來。
  - 「輕」：下雨 −50‰（950 人次：317、317、316），颱風 −400‰。被減的對 317 × 600 ÷ 1000 = 190，Town→Port 316。
  - 各小時照當天的時段分布 × 出發站的出發高峰 × 目的站的到達高峰分配（同 `holidays.json`）。
  - 修正前（颱風降低出發站的總旅次與目的站的吸引力）同一份情境的標準難度是 Home→Office 16、Home→Port 82、Town→Home 129、Town→Port 643：被減掉的旅次轉給了沒有颱風的 Port。
- `tools/golden-checks/typhoon_demand.py` 照規則獨立算出每一個值（`--check` 比對 fixture）；最終狀態取自 GameCore。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 160 的修正：擴建地圖只打開一次（schema 63）

- 新結果 `mapExpansionEnabled`：`enableMapExpansion` 在已經打開時拒絕，排在 `invalidMapTile` 之前。
  - 原因：再打開一次會從一塊重新開始，忘了買下的區塊，但帳上的土地資產還在。
- `map-expansion-once.json`（新）：2 × 1 塊、每塊 1,048,576 單位的世界，自由模式，起始 1,000,000,000。
  - 打開、擁有 (0, 0) 之後，再打開被拒（`mapExpansionEnabled`）。
  - 買下 (0, 1) 花 1 塊 × 500,000,000。之後用第一塊再打開仍被拒；世界外的第 5 列也一樣被拒，表示這個檢查排在最前面。
  - 公司保有兩塊；餘額 1,000,000,000 − 500,000,000 = 500,000,000。
- 每個值都是手算的。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 167：實景地圖的擴建（schema 64）

- `enableMapExpansion` 多一個可省略的 `ridersStep`（每塊要的每日運量，省略是 100,000）；新結果 `invalidRidersStep`：步長小於 1 或大於 2^32（4,294,967,296）。檢查順序是 `mapExpansionEnabled`、`invalidRidersStep`、`invalidMapTile`。最終狀態的 `mapExpansion` 在步長不是 100,000 時另寫 `ridersStep`。
- 下一塊的價格改成「每塊已擁有的 × 步長 × 每人次 $50（5,000 美分）」：標準步長就是 5,000,000 美元（決策 160 的 500,000,000 美分，所有既有 golden 不變）；步長 25,000 是 125,000,000 美分。
- 參考模型（`ReferenceWorld`）沒有地圖區塊，所以這份不在 `ReferenceWorldGoldenTests` 裡重播（同決策 160），由 `MapExpansionTests` 驗證。
- `map-expansion-step.json`（新）：3 × 1 塊、每塊 1,048,576 單位的世界，自由模式，起始 3,000,000,000。
  - 步長 0 被拒（`invalidRidersStep`）；步長 0 配世界外的第 5 列也被拒在步長，表示步長先檢查；步長 4,294,967,297（2^32 + 1）被拒。
  - 步長 25,000、擁有 (0, 0) 打開。打開後再打開（步長 0）被拒在 `mapExpansionEnabled`，表示「已打開」排在步長之前。
  - 自由模式不看運量：買 (0, 1) 花 1 塊 × 25,000 × 5,000 = 125,000,000（標準步長要 500,000,000）。
  - 改成經營模式，買 (0, 2)：第三塊要 2 × 25,000 = 50,000 人次，最佳一天是 0，被拒（`mapExpansionLocked`，`riders` 50,000）；標準步長會要 200,000。
  - 餘額 3,000,000,000 − 125,000,000 = 2,875,000,000；最終狀態的 `mapExpansion` 擁有 (0, 0) 與 (0, 1)、`ridersStep` 25,000。
- 每個值都是手算的。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 168：高鐵（schema 65）

- 沒有新指令：路線以 PERF_HSR 規劃（`setLinePerformance`，`performance: highSpeed`）就是高鐵路線，沒有另外的開關，路線也沒有新的欄位。車站需求（`setStationDemand` 與最終狀態）多一個可省略的 `hinterland`（腹地人口，是 0 就不寫）；觀察 `tripFare` 多一個可省略的 `highSpeed`（行程搭高鐵路線）。
- 參考模型（`ReferenceWorld`）沒有土地、腹地與高鐵，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `HighSpeedTests` 驗證。
- `high-speed.json`（新）：一條 61 公里的直路，三個車站：A 在西端、N 在 5 km（編號 3）、B 在 61 km（編號 2），月台各 128 m，路線 Fast（A–N–B）全天每十分鐘、三列車，網路路徑。
  - 一般路線，A 到 B 付路網的均一 $5（500 美分）。`setLinePerformance` 以 PERF_HSR 規劃讓它成為高鐵路線；不存在的路線被拒（`unknownLine`）。
  - 車站給腹地（土地本來會算出來）：A 2,000,000 人（住宅）、N 500,000（商業）、B 1,000,000（辦公），自己都沒有旅次。
  - 兩個高鐵站之間每天單向的城際旅次 = 腹地（以百萬人計）相乘 × K（兩個一百萬人是 2,400），每一步往下取整，再乘兩站直線距離的比例（10 km 以內沒有、80 km 起全部、中間直線，千分之一往下取整，四捨五入）。A→B 61 km：2 × 1 × 2,400 = 4,800，乘 728‰ = 3,494（1000 × (3,904,000 − 640,000) / 4,480,000 = 728.6）；N→B 56 km：0.5 × 1 × 2,400 = 1,200，乘 657‰ = 788；A→N 5 km：0。兩個方向一樣。最快的路線都在半小時內（三列車、十分鐘一班），所以分鐘不扣旅次。各小時照當天的時段分布 × 出發站的出發高峰 × 目的站的到達高峰分配。
  - 搭高鐵路線的行程付高鐵票價，`round(公里 × 0.45)` 美元（直線距離，四捨五入），比路網的票價高才用：A→B 61 km = 27.45 → $27 = 2,700 美分；A→N 5 km = 2.25，比路網的 $5 低，付 500；N→B 56 km = 25.2 → $25 = 2,500；不搭高鐵還是 500。
- `tools/golden-checks/high_speed.py` 照規則獨立算出每一個旅次與票價（`--check` 比對 fixture）；最終狀態取自 GameCore。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 169：車門流量隨擁擠變慢（schema 66）

- 新指令 `setDoorCrowding`（`enabled`）；最終狀態的 `doorCrowding: true` 只在打開時寫。參考模型（`ReferenceWorld`）沒有擁擠，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `DoorCrowdingTests` 驗證。
- `door-crowding.json`（新）：`boarding.json` 的世界（三站一線 Main，一輛標準車 Blue：額定 320、可載 352、4 扇門每扇每秒 2 人，一秒通過 8 人；Alpha 住宅每天 1,000,000 人次，07:50 的一分鐘內排滿 4,000 人），打開擁擠，Blue 在 480（28,800 秒）發車。
  - 28,808 車門開好：車上 0 人（0 ÷ 320），Alpha 候車 4,000（4,000 ÷ 4,000），擁擠是兩者較大的 1,000‰；倍數 = 1 + 1.5 × 1.0⁴ = 2.5（2,500‰）。上車的人數和 `boarding.json` 一樣：352 人（遠的先上：225 人去 Beta、127 人去 Gamma），但花 ceil(352 × 2,500 ÷ 8,000) = 110 秒，不是 44 秒。
  - 481:00（28,860）：車上與 Alpha 的帳和 `boarding.json` 的一樣（擁擠只改上下車花多久，不改誰上車）；上下車還沒完，在 28,808 + 110 = 28,918 結束（`boarding.json`：28,852）；誤點 18 秒（排定 28,842 發車）。
  - 482:00（28,920）：車門在 28,918 開始關（上下車結束、最短停站 28,800 + 42 − 9 = 28,833、排定發車 28,842 − 9 = 28,833 三者最晚的），還沒關完，誤點 78 秒。
- 每個值都是手算的，`tools/golden-checks/door_crowding.py` 照規則獨立算出（`--check` 比對 fixture）；沒有依擁擠改變的值是 `boarding.json` 的。最終狀態取自 GameCore。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 172：彈性發車與折返（schema 67）

- 新指令 `setFlexDispatch`（`enabled`）與 `reverseLineStops`（`line`；沒有的路線被拒 `unknownLine`；開關關著且有列車是 `trainOnLine`，環線有列車在跑是 `trainServiceActive`）。最終狀態的 `flexDispatch: true` 只在打開時寫，列車的 `deadhead: true` 只在空車回送途中寫，路線的 `deadheadDistance`（世界單位）大於 0 才寫。參考模型（`ReferenceWorld`）沒有彈性發車，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `FlexDispatchTests` 驗證。
- `flex-dispatch.json`（新）：`line-dispatch.json` 的軌道與車站（a 到 g，Alpha、Beta、Gamma 的月台），Main（Alpha、Gamma）與 Short（Alpha、Beta、Gamma）全天各一列車，性能是 crawl。
  - 藍車停在 Gamma 面向西：1 分鐘後從最後一站發車，來回順序反過來：Gamma 0 到 42 秒、Alpha 282 到 402 秒（折返）、Gamma 642 秒（和 `line-dispatch.json` 單程 240 秒、終點停 2 分鐘相同）。
  - Short 拿掉第一站（Beta、Gamma），紅車停在 Alpha，不再是路線的站：空車回送到較近的 Beta（兩個連結，Gamma 是四個）：Alpha 0 到 42 秒、Beta 42 + 125 = 167 秒（2048 單位：8 秒加速、106.2 秒等速、10 秒煞車，124.2，取 125 秒），不占班距槽，里程 2048 記在 Short 上。
  - 藍車在途中反轉 Main 的站序（允許），照原本那趟跑完；到 12 時兩列都在各自的第一站（藍車在 Gamma，現在是 Main 的第一站；紅車在 Beta），正常發車：藍 Gamma 762 秒、Alpha 1002 到 1122 秒、Gamma 1362 秒；紅 Beta 762 秒、Gamma 887 到 1007 秒、Beta 1132 秒。
- 每個值都是手算的；最終狀態取自 GameCore。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。
## 決策 174：觀光景點與觀光客（schema 69）

- 新指令 `setTourism`（`attractions`：每個 `{name, englishName, x, y, kind, stars}`，`stars` 是百分之一星；空陣列是關閉）與 `investInSouvenirShop`（`attraction`）；新結果 `tourismNotEnabled`、`unknownAttraction`（`attraction`）、`attractionMaxedOut`；最終狀態的 `tourism`（每個景點的 `id`、`stars`、`souvenir`、`yesterday`、`thisYear`、`lastYear`）只在打開時寫。參考模型（`ReferenceWorld`）沒有觀光，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `TourismTests` 驗證。已有的 fixture 只是最終狀態沒有 `tourism`，預期值都沒有改。
- `tourism.json`（新）：Home（1，住宅，每天 1,000 人次）與 Foot（2，景點、沒有自己的需求）在一條有一輛車的線 Main 上；世界很小，Home 是外部連接站，是觀光客唯一的客源。Foot 旁 1,000 單位（15.6 m）有一個景點「Old Street」（3 星的城鎮）。
  - 沒有觀光時 Home 到 Foot 是 0。
  - 第 0 天是星期一：2,000（3 星的潛在人數）× 600‰（平日）× 1,000‰（城鎮沒有季節）× 1,000‰（晴天）× 200‰（鐵路載得到的）= 240 人，去程依「景點到達曲線 × 當天時段形狀」、回程依「景點出發曲線 × 當天時段形狀」按最大餘數分到 24 小時。
  - 名產店每級加 0.25 星：1 級 3.25 星、潛在 2,625、315 人；2 級 3.5 星、潛在 3,250、390 人；第三級是 `attractionMaxedOut`，景點 5 是 `unknownAttraction`。
  - 打開台灣的假日：第 0 天是元旦，係數 2,000‰：3,250 × 2 × 0.2 = 1,300。
  - 關掉觀光就沒有人，指令是 `tourismNotEnabled`。
  - 離 Foot 51,201 單位（多 1 單位就超過 800 m）的景點沒有車站，是 0；51,200 單位時假日是 2,000 × 2 × 0.2 = 800。
- 每個值都是手算的，`tools/golden-checks/tourism.py` 照規則獨立算出（`--check` 比對 fixture）；最終狀態取自 GameCore。

## 決策 179：逐線營運報表（schema 70）

- 新指令 `setLineAccounts`（`enabled`）、新觀察 `lineAccounts`（`line`；答案 `{"lineDays": [...]}`，每日一列：`day`、`boardings`、`departures`、`trainDistance`、`deadheadDistance`、`peakLoad`（千分比）、`fareRevenue`、`operatingCost`、`maintenanceCost`、`energyCost`、`staffCost`，金額是分）。最終狀態的 `lineAccounts: true` 只在打開時寫。參考模型（`ReferenceWorld`）沒有逐線帳，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `LineAccountsTests` 驗證。
- `line-accounts.json`（新）：`flex-dispatch.json` 的軌道（彈性發車關著），Main（Alpha、Gamma）與 Short（Alpha、Beta、Gamma）全天各一列、但沒有買車，所以沒有人上車、車也不跑：每條線記的就是固定成本的份額。經營模式，`setLineAccounts`，跑 1,501 分鐘（一天加上 1,500 分結算的那一小時）。Main 與 Short 的路線都是 3,584 單位（`lineJourney`），每公里 64,000 單位。
  - 每小時公司付營運 18 × 5 站 = 90（Main 36、Short 54；兩線共站各算一次）和保養 round(12 × 7,168 / 64,000 + 8 × 2) = round(17.344) = 17，按 8.672 : 8.672 拆：每小時 Main 9、Short 8（餘數相同給編號小的）。第 0 天 24 小時：營運 864／1,296，保養 216／192；第 1 天一小時：36／54，9／8。
  - 第 0 天結束：路線能源 round(220 × 7,168 / 64,000) = round(24.64) = 25，拆成 Main 13、Short 12，加上每列車 360，是 373 與 372；人事 620 × 車站 + 480 × 列車：Main 620 × 2 + 480 = 1,720、Short 620 × 3 + 480 = 2,340。
  - 兩線加起來等於公司那一天（營運 216,000、保養 40,800、能源 74,500、人事 406,000 分；第 1 天 9,000 與 1,700）。最後 `removeLine` Short：它的紀錄清掉，最終狀態只剩 Main 的。
- 每個值都是手算的；最終狀態取自 GameCore。票收、搭乘與滿載率用同一份帳，由 `LineAccountsTests` 驗（轉乘網路上各線加總等於公司的日帳）。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 180：車輛經濟（schema 71）

- 新指令 `setRollingStockEconomics`（`enabled`）、`setTrainType`（`train`，`trainType` 是車種代號，省略是標準車）、`sellTrain`（`train`）；新結果 `trainInService`（`train`）。最終狀態的 `rollingStockEconomics: true` 只在打開時寫。參考模型（`ReferenceWorld`）沒有車種價格，所以這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `RollingStockEconomicsTests` 驗證。
- `rolling-stock-economics.json`（新）：經營模式、單位是美分，軌道只有一條 1,024 單位的邊（花 1,000）。開關打開後列車價格是車種的、不是 `costs.train`（200,000）。改車種的費用（之後的修正）＝新車種的價格（目前節數）減去舊列車照出售規則能拿回的錢（帳面價值 × 70 %），最少 0，記成「賣舊車、買新車」：
  - 藍車（標準車）15,000,000（$150,000，A 型首節）；改成 MAGLEV 付 60,000,000 − 10,500,000 = 49,500,000，列車資產變成新價格 60,000,000；加到 4 節付 3 節磁浮車廂 3 × 15,000,000＝45,000,000。
  - 綠車 15,000,000，放上軌道後賣被拒 `trainInService`；取下後改成 L 型：新價 9,000,000 低於舊車的出售價 10,500,000，不付也不退；加到 2 節付一節 $25,000＝2,500,000。
  - 賣藍車：列車的帳面 60,000,000 取回 42,000,000，車廂的 45,000,000 取回 31,500,000；再賣一次是 `unknownTrain`。
  - 餘額：200,000,000 − 15,000,000 − 49,500,000 − 45,000,000 − 15,000,000 − 1,000 − 0 − 2,500,000 + 73,500,000＝146,499,000。
- 每個值都是手算的，`tools/golden-checks/rolling_stock.py` 照規則獨立算出（`--check` 比對 fixture）；最終狀態取自 GameCore。
- 改裝費規則改過一次（作者決定，堵「先買便宜車、加節、再改高鐵」只付 30 % 的套利）：這份 golden 只有 `expectedFinalState.balance` 從 156,399,000 變成 146,499,000（−9,900,000：藍車改裝 18,000,000 → 49,500,000、綠車改裝 2,700,000 → 0、賣藍車取回 54,600,000 → 73,500,000），步驟的結果都沒變。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。


## 決策 183：城市委託案與補助金（schema 72）

- 新指令 `setCityRequests`（`seed`；`null` 是關閉）、`acceptRequest` 與 `declineRequest`（`request`）；新結果 `cityRequestsNotEnabled`、`unknownCityRequest`（`request`）、`cityRequestLimitReached`（`limit`）；新觀察 `cityRequests`（`{"found": true, "cityRequests": {"trust", "owed", "paid", "bestDayTrips", "offers", "active", "results"}}`，委託是 `id`、`kind`、`station`／`x`、`y`／`attraction`、`baseline`、`target`、`reward`（分）、`days`、`offeredDay`、`acceptedDay`、`progress`，結果是 `id`、`kind`、`succeeded`、`day`；關著是 `{"found": false}`）；最終狀態的 `cityRequests` 只在打開時寫。參考模型沒有委託，這份不在 `ReferenceWorldGoldenTests` 裡重播，由 `CityRequestsTests` 驗證。
- `city-requests.json`（新）：Home（1，每天 1,500 人次）、Work（2，800）、Far（3，300）在有一輛車的線 Main 上，三站都是流量管制（有停靠、算有服務，但不放出新旅客，30 天裡不會排出上千組等車的人），一格 1,200 位居民（世界只有 192 m 寬，三站的 800 m 內都有）。
  - 關著時沒有委託，`acceptRequest` 是 `cityRequestsNotEnabled`。
  - 經營模式下用種子 7 打開：第 0 月六種依 FNV-1a(`7|requests.0.order.<種類>`) 排序，成立的是人口（先）與車站運量；沒有 3,000 人的無站聚落、沒有載客的日子、沒有貨運與景點。
  - 人口抽到 Far：1,200 → ⌈×1.2⌉ 1,440 人，120 天，$100 × 240 低於 $1,000,000 的下限。車站運量抽到 Work（Home 與 Work 有 500 以上）：800 → 1,120，60 天，$40 × 320 低於 $200,000 的下限。
  - 一星信賴度只能同時承接一件：第二件是 `cityRequestLimitReached`（`limit` 1），委託 9 是 `unknownCityRequest`。
  - 土地長到 1,440 人，下一個午夜達成：欠 $1,000,000、兩星，第 1 天可以再承接第二件。
  - 第 31 天（2 月 1 日）開始的午夜付款（`monthlySubsidy` 列在第 44,639 分，記在第 30 天）並抽第 1 月：Home 的運量與 Far 的人口（1,440 → 1,728）；Work 的運量在手上，不再出。決策 1107 前每月 30 天，是第 30 天開始的午夜（第 43,199 分、記在第 29 天）；第二次 `advance` 因此從 41,760 分改成 43,200 分（30 天），委託的 `offeredDay` 從 30 改成 31；最終狀態多走一天：時鐘 43,201 → 44,641 分、帳多一天（第 30 天，補助金記在這天，第 29 天不再有 `propertyRevenue`）、最後 50 筆帳的時間各晚 1,440 分、現金少一天的營運與人事費 946,800 分（388,800 + 558,000），437,045,400 → 436,098,600。
- 每個值都由 `tools/golden-checks/city_requests.py` 照規則獨立算出（`--check` 比對 fixture）；最終狀態取自 GameCore。既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 222：車站商業（schema 74）

- 新指令 `buildStationCommerce`、`upgradeStationCommerce`、`demolishStationCommerce`（`station`）；新結果 `stationIsDepot`、`stationHasCommerce`、`noStationCommerce`（`station`）與 `stationCommerceMaxedOut`。世界摘要的車站多一個 `commerce`（1 到 3），沒有商業時不寫，所以既有 golden 一個字節都不變。
- `station-commerce.json`（新）：8,192 × 4,096 單位的世界，自由模式，起始 1,000,000,000；Main 與 Halt 兩站各 1,000（999,998,000）。
  - Main 還沒有商業，升級是 `noStationCommerce`。
  - Main 蓋便利商店 35,000,000（964,998,000），再蓋一次是 `stationCommerceMaxedOut`；升成商店街 315,000,000（649,998,000）；商場的 1,250,000,000 不夠（`insufficientFunds`，被拒絕的指令不改任何狀態）。
  - 拆除 Main 的商業：不退錢；再拆一次是 `noStationCommerce`。
  - Halt 蓋便利商店 35,000,000（614,998,000）；車站 9 不存在（`unknownStation`）。
  - 最後 Main 沒有商業、Halt 是 `"commerce": 1`，餘額 614,998,000。
- 每個值都是手算的（價錢是決策 222 的表）；不推進時間，一天的結算由 `StationCommerceTests` 驗。最終狀態的其他欄位照 `map-expansion-once.json` 的空世界。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 499：金額改新台幣（schema 75）

- 沒有新指令或新欄位；每份 fixture 的 `schemaVersion` 改成 75，金額的意思從參考庫的美元換成新台幣（NT$3＝$1）。
- 輸入乘 3（`tools/golden-checks/nt_scale.py --rewrite-inputs`）：起始餘額、建造成本、`setFareRules` 的票價；期望值換成 GameCore 給的值（`--apply-log`）。
- `python3 -I tools/golden-checks/nt_scale.py --verify` 比對 main：1,139 個金額剛好是舊值的 3 倍；449 個在各 fixture 寫明的湊整內（`ROUNDED`：每小時的成本、一批車費與每條路線一天的分攤從 3 倍的分只湊一次整元，每列每小時最多差 NT$1、一天最多 NT$24 一條線）；高鐵的 2 個票價是 `round(km × 1.35)` 只湊一次整元，和 3 × 舊的整元差 NT$1，加上改寫成新台幣的 `high-speed.json` 描述（`EXCEPTIONS`）。任何不是金額的值（人數、時間、車站、城市成長的基準旅次）一個都沒有改。
- 逐項的原因寫在[決策 499](../docs/decisions/499.md)「golden 的例外」。

## 決策 535：環線班次（schema 76）

- `setLineRuns` 的班次多一個 `"way"`（`"inner"` 或 `"outer"`），環線的班次一定要有，不是環線的線不能有；世界摘要的班次也寫它，沒有時不寫，所以既有 golden 一個字節都不變。
- `ring-runs.json`（新）：10,240 × 8,192 單位的世界，複線環線：`ring-line.json` 的環移到中心 (5120, 4096) 當內圈（邊 1–8，順時針），兩倍大的同樣的環當外圈（邊 9–16），兩圈不相連。A–F 六站各有內圈與外圈的月台（邊 1、2、3、5、6、7 與 9、10、11、13、14、15 的最後 512），所以內環是內圈順時針，外環是外圈逆時針。
  - 班次（每段 5 分，中間每站停 1 分）：D 往 A 走內環、跨過接縫（D 05:00、E 05:05–05:06、F 05:11–05:12、A 05:17）；內環從 A 繞一圈 06:00（06:35 回到 A）；外環從 A 繞一圈 06:10（06:45 回到 A）。
  - 拒絕（`invalidLineRuns`）：沒有方向的一圈、一圈只給 6 個時刻、D 走內環到 B 卻只給 3 段的時刻；有班次的環線不能改成不是環線。
  - 班距：內環兩班，05:00 到 06:00，70 分。
  - Inner 停在 D 面向順時針、Outer 停在 A 面向逆時針。Inner 04:55 派出、照班次的時刻、不掉頭；05:17 停在 A 面向順時針，05:55 接內環一圈，也不掉頭；Outer 06:05 接外環一圈，不掉頭。07:00 兩列車都停在 A。
  - 最終狀態：餘額 3,000,000 − 軌道 108,000（36 段 1,024，每段 3,000；外圈的彎 4,090 算 4 段）− 六站 900,000 − 兩列車 1,200,000 = 792,000；`runDays` [0, 0, 0]。
- 每個時刻都是手算的（派出是第一站開車前 5 分，第一站的停留不到 36 秒時才會晚開）；最終狀態取 GameCore 的，上面逐項核對過。環線班次的其他情形（機廠出庫停在班次方向的月台、接縫換車、兩天不卡）由 `RingRunsTests` 驗。差分模型不跑時刻表，所以這份 fixture 只在 GameCore 上跑。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 731：乘客等太久就離開（schema 77）

- 新指令 `{"type": "setPassengerPatience", "enabled": true}`；車站的乘客帳（`passengerLedger` 的觀察與最終狀態的 `passengers`）多一個 `"gaveUp"`，世界摘要多一個 `"passengerPatience"`。沒有人等太久離開、規則關著時都不寫，所以既有 golden 一個字節都不變。
- `passenger-patience.json`（新）：`station-demand.json` 的 Home（1）與 Office（2），兩站相距 4,096 單位（64 m），線 1 Main（Home、Office）沒有車，每天各一趟；打開乘客的耐心。Home 往 Office 的那一位照 `station-demand.json` 在 08:59（第 539 分）放出。這是一般行程（不出地圖、沒有高鐵、不到 20 km），等 40 分：09:38（578）等了 39 分還在；09:39（579）等滿 40 分，在那一分放出乘客之前離開，算在 Home 的 `gaveUp` 1（不是 `abandoned`），released 1 = waiting 0 + gaveUp 1。Office 那一位 18 點才放出。餘額 6,000 − 兩站各 3,000 = 0。
- 每個值都是照規則手算的。差分模型沒有這條規則，所以這份 fixture 只在 GameCore 上跑。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 1138：車種票價等級與滿載上限（schema 不變，77）

- 沒有新指令、新觀察、新欄位：列車的票價等級與滿載上限跟著 `setTrainType` 走，golden 的最終狀態不寫它們，所以既有 golden 一個字節都不變（它們的車是通用列車、捷運車或高鐵，等級 1、上限照舊）。
- `fare-class.json`（新）：`economy.json` 的軌道、三站與 Main，一列 `EMU3000`（等級 1.55、上限 1.0）。Alpha→Gamma 每天 12000；指派後路線等級 1550，票價曲線留下 725‰，8700；再指派一列通用列車，路線等級 1275，留下 881‰，10572；自由模式回到 12000。之後 30 分鐘，62 人上車，每人 1500 × 1.55 = 2325，每批合起來四捨五入到整元，共 144100；9 次發車 405 個位子（一節 45，不超載）。逐批的算式在檔案的 `description` 與 `docs/decisions/1138.md` §7。
- 每個觀察值都是照規則手算的；最終狀態是 GameCore 的。差分模型沒有這條規則，所以這份 fixture 只在 GameCore 上跑。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 1151：貨物賣到外地（schema 不變，77）

- 沒有新指令、新觀察：外銷跟著既有的貨運指令與 `setOutsideConnections` 走。最終狀態的 `freight` 多三個欄位 `pendingExport`、`exportedToday`、`exported`，都是不為 0 才寫；帳本的列多 `hourlyExport`（項目 `exportRevenue`）與 `dailyStorage`（項目 `storageRent`）兩種。既有 golden 沒有一份在外地連絡站卸貨、也沒有一份火車運來的建材超過 3,000 噸，所以一個字節都不變。
- `freight-export.json`（新）：200000 × 200000 的世界，Inland 在中間、Edge 離西邊 20000（外地連絡站），相距 1250 m，一列四節（160 噸）的貨運列車，21:00 開始。
  - 每車 160 噸 × 1.25 km × 15 元 = 3,000 元（300,000 分）。
  - 第 1 小時外地連絡站關閉：8 車，運費 2,400,000，沒有外銷。
  - 打開後第 2 小時：7 車 1120 噸，外地收前 800 噸 × 120 元 = 9,600,000（`hourlyExport`），其餘只算運費；運費 7 × 300,000 加港口 8 噸運回 Inland 的 15,000 = 2,115,000。
  - 第 3 小時：8 車加 8 噸，2,415,000，當天 800 噸已收滿，沒有外銷。
  - 午夜重算，第 4 小時：再賣 800 噸 9,600,000；運費 7 × 300,000 加 9 噸的 16,875 進位到整元 16,900 = 2,116,900。
  - 最終：送達 4825 噸，其中外銷累計 1600、今天 800；產出 10033 = 待運 1848 + 車上 160 + 送達 4825 + 溢出 3200。
- 運費、外銷收入與噸數都是照規則手算的；營運成本、列車位置與餘額是 GameCore 的。差分模型沒有貨運，所以這份 fixture 只在 GameCore 上跑（和 `freight.json` 一樣）。
- 倉租沒有放進 golden（要先用火車堆出 3,000 噸）：由 `FreightExportTests` 與 `SaveFixtures/v127-freight-export.json` 驗。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 1304：班次與路線偏好的車道（schema 78）

- `setLineRuns` 的班次與 `setLineRoutePreferences` 的偏好各多一個 `"lane"`（`"local"` 或 `"express"`）；世界摘要的班次與偏好也寫它，沒有車道時不寫，所以既有 golden 一個字節都不變（它們照舊是各自的 schema 版本）。
- `quad-track-lanes.json`（新）：61,440 × 10,240 單位的世界，四條並排的直線軌道，中心距 256 單位（4 m，最小間距）：第 0–3 列在 y 4096、4352、4608、4864，每列 9 段邊、同樣的 10 個 x（第 r 列第 i 段是邊 9r + i + 1；第 0、1 列是往東的一對）。A、B、D 三站在每列的第 0、4、8 段各有月台（1024–3072），小站 C 只在第 1、2 列的第 6 段有月台。A、B 之間往東的一對有兩條 4,096 長的渡線（邊 37 從第 0 列到第 1 列、邊 38 從第 1 列回第 0 列），所以從 A 的任一列都到得了 B 的任一列：`parallelTracks` A–B 是 4。
  - 班次：普通（`local`）A 00:10、B 00:15–00:17、C 00:22–00:27、D 00:32；快車（`express`）A 00:13、B 00:18–00:20、通過 C、D 00:28。
  - 拒絕（`invalidLineRuns`）：停站完全相同的兩班車道不同（`local` 與 `express`），或一班有車道一班沒有。
  - 班距：同向兩班相隔 3 分。
  - 偏好（只指定月台）：A→B 這一段兩班都開，各有一個（`express` 到 B 的第 0 列，寫在前面；`local` 到 B 的第 1 列）；B→D 沒有車道（第 0 列），快車沒有自己車道的偏好時取它；B→C 是 `local`（第 1 列）；C→D 沒有車道（第 1 列）。
  - 拒絕（`invalidLineRoutePreference`）：A→B 再加一個 `express` 的偏好（同一段同一車道只能有一個）。
  - Slow（列車 1）停在 A 的第 1 列、Fast（列車 2）停在 A 的第 0 列，行車控制打開。普通班 00:05 派出（下一個 tick 看得到時刻表：A 5–10、B 15–17、C 22–27、D 32），快車 00:08 派出（A 8–13、B 18–20、D 28）。
  - 00:16 Slow 停在 B 的第 1 列（邊 14）；00:19 Fast 停在 B 的第 0 列（邊 5）：相鄰兩站都停，各走各的軌道。00:24 Slow 停在 C（邊 16），Fast 在路上；00:29 Fast 已經到 D 的第 0 列（邊 9）收班：比 Slow 晚 3 分從 A 開、早 4 分到 D。00:34 Slow 到 D 的第 1 列（邊 18）收班。全程 `scheduledWaits` 都是空的：沒有任何待避計畫。
  - 最終狀態：餘額 3,000,000 − 軌道 696,000（232 段 1,024，每段 3,000：每列 56 段、每條渡線 4 段）− 四站 600,000 − 兩列車 1,200,000 = 504,000；`runDays` [0, 0]。
- 每個時刻、月台與金額都是照規則手算的；最終狀態取 GameCore 的，上面逐項核對過。車道的其他情形（靠左開與關、偏好寫整條走法、內側快車的排法、改站序、存檔）由 `QuadTrackLaneTests` 驗。差分模型不跑時刻表，所以這份 fixture 只在 GameCore 上跑。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。

## 決策 1802：經濟深度——爬坡、準點、快遞與政府合約（schema 79）

- 新指令：`setEconomyDepth`（`enabled`、`seed`、`regionMultiplier`）、`acceptGovernmentContract`、`declineGovernmentContract`、`setFreightExpress`；新觀察：`economyDepth`；世界摘要新增可選 `"economyDepth"`，`FreightSummary` 的貨運場新增可選 `"express": true`、車上貨物新增可選 `"loadedHour"`。規則關閉時全部省略，既有 82 個 golden 一個字節都不變。
- `economy-depth.json`（新）：200,000 × 200,000 單位的世界，Low（`z = 0`）與 High（`z = 1,280`）直線距離 80,000 單位（1,250 m），淨爬升 20 m，爬坡加成 160‰（+16%，上坡貨運計費距 92,800 單位＝1,450 m）；Low 旁工業格 2,400 就業（兩端均低於 3,000 人，客運線 Hill 屬偏鄉），另設貨運線 Express。開關關閉時 `economyDepth` 回 `found: false`，合約指令回 `cityRequestsNotEnabled`，`setFreightExpress` 回 `freightNotEnabled`。
  - 第 23 天（1 月 24 日）以種子 7、地區倍率 2 打開後，Low 貨運場改送快遞：產量降為 40%（每小時剛好 20 噸），在承諾時間 1,930 秒內送抵 High（比例 0、係數 1,000‰），每小時快遞運費 20 × 1.45 × NT$15 × 3 = NT$1,305（130,500 分）。
  - 第 31 天（2 月 1 日）Hill 因前 7 天持續虧損獲偏鄉補助合約 1（上限 NT$1,800 萬）；承接後當日不計，第 32 天虧損 16,132,900 分，補 50% 四捨五入至整元為 8,066,500 分（NT$80,665，低於每日上限 NT$10 萬）。第 33 天主動放棄：不罰款，已賺 8,066,500 分保留於 `owed`，並在 3 月 1 日（第 59 天）以 `monthlySubsidy` 入帳；因仍在 30 天冷卻期內（59 − 33 = 26 < 30），3 月不再開出新合約。
- 所有加成、快遞運費、補助額與入帳時點另由 `tools/golden-checks/economy_depth.py --check` 獨立依規則驗算一致；最終狀態並鎖住快遞場 `"express": true` 與車上快遞 `"loadedHour": 1416`。
- 既有 golden、SaveFixtures 與 ReplayFixtures 都沒有修改。
