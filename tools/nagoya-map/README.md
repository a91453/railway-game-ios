# 名古屋・東海走廊 Wave 1 資料合約

[決策 1405](../../docs/decisions/1405.md) 先把名古屋圈首波 7 條線、80 個核心站和 7 座 PLATEAU 大站的接回資料寫成合約。[決策 1436](../../docs/decisions/1436.md) 再把中部國際機場的標高、代替跑道、機場站座標和出典逐項對過公開資料。遊戲目前沒有名古屋、東京、北陸地圖包，所以這份合約不開賣路線，不產生時刻表，也不動遊戲程式。等地圖包建立時，驗證器會報錯，提醒同步更新合約。

## 在倉庫根目錄執行

只用 Python 3 標準庫，離線讀取工作樹。驗證失敗時，問題會印到 stderr，並回傳 1。

```sh
python3 -I tools/nagoya-map/nagoya_wave1_contracts.py             # 一行結果
python3 -I tools/nagoya-map/nagoya_wave1_contracts.py --summary   # 線、樞紐、大站、機場一覽
python3 -I tools/nagoya-map/test_nagoya_wave1_contracts.py        # 79 項測試
python3 -I -B -m unittest discover -s tools/nagoya-map             # 同上，用 discover 執行
```

`-B` 不寫 `__pycache__`。若沒有加 `-B`，跑完後要刪掉 `tools/nagoya-map/__pycache__`。

## 就緒檢查（決策 1472）

[決策 1472](../../docs/decisions/1472.md) 在合約上加一層就緒檢查，給錄音、建包和接大站的人用。它先跑上面的合約驗證，再讀 [nagoya_wave1_readiness.json](nagoya_wave1_readiness.json)（軌距、供電與各線來源）和遊戲的兩個 Swift 檔（`TrackGauge.swift`、`CabAnnouncerPronunciation.swift`，只讀）。同樣只用標準庫、離線執行，有問題時印到 stderr 並回傳 1。

```sh
python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py             # 一行結果
python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --ledger    # 日英語音待錄清冊（Markdown）
python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --matrix    # 轉乘、名城線環狀、軌距供電相容矩陣
python3 -I -B tools/nagoya-map/nagoya_wave1_readiness.py --pending   # 大站與機場還沒定的欄位（JSON）
python3 -I -B tools/nagoya-map/test_nagoya_wave1_readiness.py        # 57 項測試
```

| 檢查 | 內容 |
|---|---|
| 語音清冊 | 日文站名相同的站合成一個語音鍵（繁中站名），80 站成 70 鍵，日英各錄一段，共 140 段。每站剛好在一個鍵裡；繁中、日文、英文都不可跨站重複；樞紐 `distinctNames` 的站（名鉄名古屋、近鉄名古屋）不可併進名古屋。全假名站名要和平假名讀音一致。風險分三級：spec 標 `hardReading` 為高；有改名附註、異寫或替代拼法為中；高、中的日文讀稿用平假名。 |
| 播報讀音表撞鍵 | 遊戲的 `CabAnnouncerPronunciation` 不分地圖。名古屋的日文、繁中或英文站名若已是表裡的鍵，且讀法不是這裡的讀音，就會被讀成別張地圖的念法，驗證器會報錯。目前 0 個。 |
| 轉乘拓撲 | 7 條線經樞紐互通，任兩線最多轉 2 次。名城線從 M01 經核心站與 `closingVia` 到 M28，再回 M01 閉合，環上有 4 個轉乘站。 |
| 軌距與供電 | 三類：1,067 mm／直流 1,500 V 架空線（名鐵、JR 兩線、あおなみ線）、1,435 mm／直流 1,500 V 架空線（近鐵名古屋線）、1,435 mm／直流 600 V 第三軌（東山線、名城線）。JSON 和程式各存一份；每條線至少兩個來源。spec 的每個車系都要分類，且只能跑所屬類別的線。 |
| 遊戲的軌距 | 讀 `TrackGauge.ofRealLine`。系統已登錄時，軌距必須和本表相同，且不可是新幹線規格。看不懂的寫法會報錯，不會略過。 |
| 大站與機場 | 7 座大站的登錄座標、外框、三角形、軌高、出典要齊；有高架月台的站要有 `railHeightM`。機場的參考點、兩個標高、跑道、鐵路站要齊，跑道端標高不可低於機場標高，TA24 座標只能是 `pending` 或附量法的 `resolved`。 |

`--pending` 列出 spec 還沒定的欄位，每項有 `scope`、`field`、`reason`、`resolveWhen`，全部從 spec 和遊戲現況推出，不補任何數值。目前 27 項：80 站沒有站點座標；7 座大站沒有 `map` 和站底地面標高；名古屋在來線高度、品川兩個方案、品川與新橫濱各一組沒記軌高、東京與品川的 PLATEAU 提供者只有一個來源；機場 TA24 座標、跑道兩端座標與真方位、代替跑道編號、AIP 原文；遊戲還不認得 `aonami`、`jrcentral`、`meitetsu`、`nagoyasubway` 四個系統的軌距，以及遊戲派車只看軌距、分不出近鐵與地下鐵供電不同。

## CI 自動檢查

`.github/workflows/nagoya-map-tools.yml`（決策 1410）在 Ubuntu 上跑 `nagoya_wave1_contracts.py --summary` 與本資料夾全部測試（`python3 -B -m unittest discover -s tools/nagoya-map`），決策 1472 的就緒測試也在內。pull request 和推上 `main` 時，改到 `tools/nagoya-map/**`、`RailwayGameApp/Resources/MapPacks/**`（驗證器逐一比對地圖包資料夾名稱，所以整個資料夾都要看）或 `Sources/GameCore/World/MultiRegionContracts.swift`（`isOpenForGameplay`）就會觸發，也可以手動執行。

## 合約內容

[nagoya_wave1_spec.json](nagoya_wave1_spec.json) 分成六個區塊。

| 區塊 | 內容 | 驗證器檢查 |
|---|---|---|
| `lines` | 7 條線的 ID、營運者、三語線名、核心站序、起訖、里程、尖峰與離峰班次、車種與編組、遊戲用種別、`status`、拿不準的項目 | 站序和程式內的 `SCOPE` 逐站相同，沒有重複站。直線的起訖就是首末站。名城線從 M01 起依站號遞增，`closingVia` 要剛好是末個核心站之後到 M28 的站，並由 `closesAt` 回到 M01。班距和每小時班次要對得上（差 0.15 分以內），尖峰班次不少於離峰。沒有名古屋地圖包時，`status` 只能是 `planned`。 |
| `stations` | 80 個核心站：站號、所屬線、日文、繁中、英文、平假名讀音、轉乘樞紐，另可填異寫、難讀標記與改名附註 | 80 站要齊全，不可重複，也不可多出未知站。三語和讀音不得為空，也不得有前後空白、零寬字元、全形空白、BOM 或控制字元。讀音只收平假名，可含長音符。英文只收拉丁字母、長音字母、空格、`.`、`'`、`-`。日文站名相同時，要屬於同一個樞紐，繁中、英文和讀音也要相同。欄位名稱拼錯時會報錯。 |
| `interchanges` | 9 個樞紐：名古屋、金山、栄、大曽根、千種、本山、中部国際空港、岐阜、豊橋 | 成員要和程式內的 `HUBS` 一致，且和各站的 `hub` 雙向對應。站名和樞紐名不同時，必須寫進 `distinctNames` 並附理由，例如名鉄名古屋、近鉄名古屋，不會自動併成「名古屋」。單線樞紐要有外部連結，例如 `plateau:toyohashi`、`airport:NGO`，而且連結目標必須存在。 |
| `airport` | 中部國際機場（NGO／RJGG）的參考資料：參考點、兩個標高、主跑道、備查的代替跑道、機場站的兩個公開座標、查核日 | 詳見「機場要注意的事」。 |
| `plateau_stations` | 名古屋、豊橋、浜松、東京、品川、新横浜、金沢的接回資料 | 詳見下一節。 |
| `game` | 遊戲現況快照 | 掃描 `RailwayGameApp/Resources/MapPacks/` 的資料夾，並讀取 `MultiRegionContracts.swift` 的 `isOpenForGameplay`。 |

## 7 座大站要注意的事

- **用外框中心登錄。** 7 座模型的原點都不在外框中心，偏移 15–90 m，其中東京偏最多，約 90 m。原點偏移超過 10 m 時，`registerAt` 必須是 `bboxCentre`。原點加上 `bboxCentreOffsetM` 後，要和建議登錄座標相差 0.5 m 以內。登錄座標和國土地理院的點要在 150 m 以內。座標要落在日本境內，也要落在該站所屬區的範圍內。
- **方位角。** 方位角必須在 `0 <= deg < 360`。軸向比較時，359.85° 和 0° 視為相差 0.15°。模型方位和 OSM 推算值相差超過 2° 時，要寫 `note`。目前只有品川 JR 東日本線相差 4.25°。
- **層級與軌面高度。** 層級分為地下、地面、高架、上層高架。地下線不放進模型。地面軌高要在 1.5 m 以內，高架軌高至少 4 m，這和遊戲判定高架的門檻相同。層級越高，軌高也要越高。真實層級和模型不同時，要寫 `mismatch`；名古屋在來線是唯一例外，實際是高架，模型放在地面。`stationLandmark` 的軌高必須是模型裡的軌高，`keepsBelowM` 要介於 0 和軌高之間。品川有兩個方案，每個方案都要寫 `when`。
- **預算與範圍。** 外框一半長度不可超過 Int16 公分範圍，也就是 327.67 m。近景三角形要多於遠景。相距 8.192 km 以內的大站，近景三角形合計不可超過 120,000。目前東京和品川相距約 6.3 km，合計 11,768 個三角形。
- **PLATEAU 出典。** 資料集 slug、年度和網址要彼此一致。授權寫 `PDL-1.0`，並在 `compatibleWith` 寫 `CC-BY-4.0`；Site Policy 說明 PDL 1.0 與 CC BY 4.0 相容。日文出典要逐字符合「3D都市モデル（Project PLATEAU）{市}（{年}）（{提供者}）（{網址}）を加工して作成」。中文和英文的前綴與連結標題也有格式檢查。名古屋市目前公開的最新年度是 2022。
- **開圖前檢查清單。** `preflight.common` 有 8 項共同檢查。各站的 `checklist` 另列東京、品川、新橫濱、名古屋圈和金澤各自要注意的事。

## 機場要注意的事

驗證器另外保存一份公布數字（`AIRPORT`、`ARP`、`AIRPORT_SOURCES`），只改 JSON 或只改程式都會報錯。

- **兩個標高。** `elevationM` 是機場公布標高 3.7 m（12 ft），和參考點座標一起公布。`runwayElevationM` 是跑道兩端的標高 4.57 m（15 ft）。兩個都必須高於海面、低於 5 m，公尺和英尺要對得上（差 0.05 m 以內），而且要等於公布值。原本填的 5 m 會被擋下。
- **主跑道。** `runways` 只能有一條：18/36，3,500 × 60 m。兩端編號要差 18。
- **代替跑道。** `plannedRunway` 記國土交通省航空局 2025-02-17 許可的代替跑道：3,290 × 45 m，預定 2028-03-31 前啟用，`status` 是 `planned`。它還沒啟用，所以不能放進 `runways`。許可公告沒有寫跑道編號，這裡也不填。
- **參考點。** `referencePoint` 要在名古屋區內，並且離公布的 34°51′30″N 136°48′19″E 不超過 30 m。
- **機場站 TA24 的座標。** 日文和英文 Wikipedia 的座標相差約 54 m。`railStationPosition` 把兩個都留下，`status` 是 `pending`。驗證器會重算兩點的距離，要和 `differenceM` 相差 1 m 以內；兩點都要在名古屋區內，離參考點不超過 2 km。TA24 和其餘 79 站一樣，還沒有登錄站點座標。
- **鐵路。** 鐵路站要是名鐵空港線的終點 TA24，站名、樞紐、最快車程要和線路資料一致。
- **出典與查核日。** `sources.airport` 要列出五個網址：機場營運者官網、國土交通省的許可公告、愛知縣的空港概要、氣象廳的航空氣候表、SkyVector。`verifiedOn` 要是 2026-12-13 或之後的日期，`verification` 的文字裡也要有同一個日期。說明文字裡不可以再出現「未逐項重查」這類字樣。

## 地圖包或區域開放時

`game.*_pack_in_game` 都是 `false`。`packFolderAliases` 列出可能使用的地圖包資料夾名，例如 `nagoya`、`jp-nagoya`、`tokyo`、`kanto`、`hokuriku`，也包括帶連字號尾碼的名稱，例如 `nagoya-gifu`。只要出現這些資料夾，或 `RegionID` 的 `jp-nagoya`、`jp-tokyo`、`jp-hokuriku` 改為開放，驗證器就會報錯並回傳 1。這時要在同一個 PR 更新：

1. `game` 快照，把對應旗標和 `regionsOpen` 改為實際值。
2. 名古屋地圖包開放後，可以把各線 `status` 改為 `inGame`。
3. 接入大站模型，填寫 `map:`、登錄座標、`Map3DStationLandmark`，並加入 PLATEAU 出典。
4. 用 OSM 軌道中心線和國土地理院地圖定下 TA24 的站點座標，把 `airport.railStationPosition` 的 `status` 改為 `resolved`，並在 `resolution` 寫下採用的座標和依據。

`regionSource` 只接受固定格式的 Swift 程式。遇到看不懂的 `isOpenForGameplay` 寫法、重複的區域，或沒有涵蓋所有 `RegionID` 的情況，都會報錯，不會略過。

## 還沒做的事

- 80 站還沒有站點座標，接地圖包時再用 OSM 量。
- 機場的標高、跑道和參考點已在 2026-12-13 對過兩個以上的公開來源，但沒有直接開啟 AIP 原文。接機場模型前，以 AIP 原文再對一次。
- 代替跑道啟用後（預定 2028-03-31 前），要把它移進 `runways`、補上跑道編號，並放寬驗證器的單跑道檢查。
- TA24 的站點座標還沒定案，兩個公開座標相差約 54 m。
- 每條線的 `uncertain` 列出拿不準的班次和停車種別，例如 μSKY 停車站、稲沢是否停快速、名城線日中班距、あおなみ線最高速度。
- 軌距與供電取自網路上讀到的諸元摘要，沒有直接開啟營運者的官方諸元表；接地圖包前再對一次（決策 1472）。
- 就緒檢查會讀 `TrackGauge.swift` 和 `CabAnnouncerPronunciation.swift`，但 CI 工作流程只在改到本資料夾、地圖包或區域開關時觸發，改這兩個 Swift 檔不會自動重跑（決策 1472 後續）。

## 出典

站名、讀音和班次取自 JR 東海、名古屋鐵道、近畿日本鐵道、名古屋市交通局和あおなみ線（名古屋臨海高速鐵道）的公開站一覽與 2026-03-14 改正時刻表，並參考國土交通省令和 7 年度主要區間混雜率資料。3D 模型出典是 Project PLATEAU（国土交通省與各市區町村，PDL 1.0，與 CC BY 4.0 相容）。軌道方位角由 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)（ODbL 1.0）的軌線推算。

軌距與供電（決策 1472）取自 Wikipedia 日文與英文版各線條目、名古屋市公開的西名古屋港線事業計畫資料，以及 [© OpenStreetMap contributors](https://www.openstreetmap.org/copyright)（ODbL 1.0）軌線的 `gauge`、`voltage` 標籤；每條線的來源列在 [nagoya_wave1_readiness.json](nagoya_wave1_readiness.json) 的 `traction.lines`。

機場資料的出處如下，查核日 2026-12-13。

| 項目 | 出處 |
|---|---|
| 機場標高 12 ft、參考點 | 氣象廳航空氣候表 [RJGG](https://www.jma.go.jp/jma/kishou/know/kouku/2_kannsoku/28_kikohyo/RJGG_e.pdf)；[SkyVector RJGG](https://skyvector.com/airport/RJGG/Chubu-Centrair-International-Airport) |
| 跑道兩端標高 15 ft | SkyVector RJGG（只有這一個來源） |
| 主跑道 18/36，3,500 × 60 m | 愛知縣都市・交通局航空空港課[「中部国際空港セントレア－空港の概要」](https://www.pref.aichi.jp/soshiki/kouku/0000005832.html)；SkyVector RJGG |
| 代替跑道 3,290 × 45 m，預定 2028-03-31 前啟用 | 國土交通省航空局 2025-02-17 報道發表[「中部国際空港の施設変更許可について」](https://www.mlit.go.jp/report/press/kouku18_hh_000058.html)與其別紙 |
| 機場站 TA24 的兩個座標 | Wikipedia 日文版「中部国際空港駅」、英文版「Central Japan International Airport Station」 |
| 機場營運者 | 中部国際空港株式会社，[官網](https://www.centrair.jp/)。這次的數字都不是取自官網。 |
