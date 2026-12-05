---
name: real-line-laying
description: 收購真實路線怎麼鋪（RealLineLaying、RealLineAcquisition）：車站、站內待避線、第二條正線、高架與隧道、和公司已有的線共站。改鋪線規則、加新地圖的線、或有人回報「兩條線月台分開／疊在一起／一條在橋上一條在橋下」之前先讀。Use before changing how a real line is laid when bought (RealLineAcquisition.swift, RealLineSharedStation.swift, RealLineRing.swift), adding a new map's lines for sale, or when a report says two lines' platforms at one station are split, stacked or on different levels.
---

# 收購鋪線：先量位置，再看買不買得到

收購真實路線的鋪法在 `Sources/GamePresentation/RealLineAcquisition.swift`（`RealLineLaying.offer`）。
「買得到」只代表 GameCore 沒拒絕，**不代表鋪得對**：決策 809 讓羅瓦涅米第二條線買得到，代價是整座月台抬到 16 m
疊在第一條線頭上，測試全綠，直到作者在 iPhone 上看到（決策 848）。

## 1. 三件最常忘的事

1. **同一站的兩條線：並排、同一高度。** 不要用抬高（`viaductsAndShared`）繞過「並行太近」。抬高只給真實在高架上的站
   （決策 462 的 `isRaised`，看真實結構資料）。第二條線的端點站和公司的站共站時，`sharedEnds` 會把它鋪在原有股道旁、
   隔一座島式月台（11 m）、高度照原有月台（決策 848）。線**中間經過**的共站，撞到時先照同樣做法挪到旁邊（兩個方向各自保持），
   還撞才抬高（決策 863）；共站的高度一律照原有月台（地面、路塹、地下的都算）。高架上的月台也照（決策 875）：
   公司在那一站有高架上的月台（離地 4 m 以上）時跟著它們的高度；鋪不上（坡度到不了、同高度相撞）才照各自的真實結構鋪。
   唯一的例外（決策 975）：線在自己真實的高架上、公司那一站的月台全在地下時，各留在自己那一層（博多：新幹線在上、地鐵在下）。
2. **兩條線要在同一局、兩種順序都買過。** 每條線各開一局的測試抓不到共站的問題（決策 809、848 都是這樣漏的）。
3. **量位置，不只量成不成功。** 每座月台的平面位置與高度印出來看（下面第 3 節的探針）；相距 < 4 m 又差 ≥ 2 m 高就是疊。

## 2. 改完要跑

```sh
swift test --skip-build --filter SharedStationLayoutTests     # 每張地圖，同站月台不疊、同一高度（`uneven` 為空）
SHARED_STATION_REPORT=/tmp/shared.txt swift test --skip-build --filter SharedStationLayoutTests/testReport   # 每個共站的高度、離地、價格；改前改後各印一份比
swift test --skip-build --filter RovaniemiRailwaysTests
swift test --skip-build --filter "RealLineAcquisitionTests|RealLineRebuildTests|HongKongEveryLineTests|HongKongSharedTrackBuyOrderTests|LiujiaLineTrainsTests|RealLineBoughtAgainTests"
```

加新地圖（新的 `OverseasMap`）或新的出售路線時，在 `SharedStationLayoutTests` 加一個「全部依序買下、`stacked` 為空」的測試（有共站的線兩種順序都買），再把地圖加進 `mapsChecked`；沒加的話 `testEveryOverseasMapHasItsSharedStationsChecked` 會紅。

共用的車站或路線組改動時另注意：
- **拉長路線或收購價拉高時**，必搜尋並檢查舊測試的初始餘額（例如 `Map3DStationLandmarksTests`、`Map3DTrackKindsTests`、`SharedStationLayout*Tests`），避免原本 10 億餘額買不起新版路線。
- **改共用站（如博多）時刻表**，推 PR 前必一次跑完該站「單跑＋共存＋直通」整組測試（如 `KyushuShinkansenTests`、`SanyoShinkansenTests`、`ShinkansenThroughRunsTests`）；全日時刻表本機跑**單一 Release 建置**（`swift test -c release -Xswiftc -enable-testing`），嚴禁同時跑兩場 Release 冷編，只改 `.json` 時刻表檔免重編 Swift，且 macOS Release 下絕不覆寫 `tools/train-models/hashes.lock.json`。

共用車站的線是**整組一起賣**的（決策 862，`RealLineBundle`）：哪幾條一組從站名自動算，鋪設順序＝遊戲列出路線的順序（`urbanLines`、`overseasLines` 裡誰寫在前面誰先鋪）。
所以新路線在清單裡的位置就是它在線組裡的鋪設順序，放之前先想好；`RealLineBundleTests.testEveryMapSellsItsLinesThatShareAStationTogether` 釘住每張地圖的線組，新地圖加一行。
反過來的順序只會出現在舊存檔（以前單買的），測試仍然兩種順序都買。

## 3. 探針（看每座月台在哪）

在測試裡買好線之後：

```swift
for p in world.network.platforms(of: station) {
    let g = world.trackGeometry(of: p.edge)!
    let mid = g.location(at: (p.start + p.end) / 2).position
    print(p.edge, mid, world.groundHeight(at: mid.plan) as Any)   // 64 單位 = 1 m
}
```

3D 對照圖：`tools/map3d-preview/README.md`，`MAP3D_WORLD=rovaniemi MAP3D_BUY=vr:KJA,vr:MUL`（香港 `hongkong`、`MAP3D_BUY=hkmtr:...`）。

## 4. 歷次的教訓

| 發生過什麼 | 之後照這樣做 | 出處 |
| --- | --- | --- |
| 共站的線一條條賣，後買的要繞著先買的鋪，每種購買順序各出過事（疊月台、漏班、鎖死），每修一次要量每一種順序 | 共站的線整組一起賣、一種鋪法（清單順序＝每晚體檢量的順序）；整組買與照順序一條條買的世界必須相等（`RealLineBundleTests`） | 862 |
| 第二條線被拒「並行不到 4 m」，改成抬高共站再試，結果四股月台疊在第一條線正上方 16 m | 共站先鋪在旁邊（`sharedEnds`）、同一高度；抬高只留給真實高架 | 809 → 848 |
| 竹中六家線（真實高架）的月台在內灣線地面月台正上方 | 高架可以，但要在旁邊，不在頭上 | 462 → 848 |
| 拆掉的線重買，旁邊留著自己的舊軌道 | 舊軌道要拆掉重鋪（`RealLineClearing`），不是鋪在旁邊：`sharedEnds` 只看有別條線停靠的站 | 528、848 |
| 香港兩條線沿同一條真實線形（機場快綫、東涌綫） | 整段推成兩條車道（`overseasLanes`） | 753 |
| 福岡加地圖時漏了本檔第 2 節的共站測試；補了之後發現：先買只到共站的線、最後買穿過它的線（空港線過博多、中洲川端），穿過那條的月台被抬高 16 m（`sharedEnds` 只挪端點） | `SharedStationLayoutTests.mapsChecked` 沒列新地圖就紅 | 854 |
| 上一列：中洲川端的箱崎線股道和空港線線形重合，空港線一撞就被抬高；反過來買，地下幾公尺的月台不算「地面月台」，高度差 3–6 m；香港九龍、欣澳也差 4–6 m | 撞到時先把中間經過的共站也挪到旁邊（`sharedEnds(through:)`，只當後備，原本鋪得上的線不動），還撞才抬高；共站一律對齊原有月台高度。量高度要兩種順序都量、**每張地圖的每個共站**都印出來（測試的 `between`），不只量有沒有疊 | 863 |
| 香港、福岡的真實地下站鋪在地面（香港只有利東在隧道，福岡 0 站）：真實隧道的規則只開給文湖線；站在隧道資料端點上的站靠四捨五入；車道裡的線離隧道資料 25 m 對不到 | `followsRealTunnels` 開給地圖時用 `REAL_UNDERGROUND_REPORT=<檔>`（`RealUndergroundTests/testReport`）印出每座月台的型式與深度，對照真實；新地圖的地下站加進 `RealUndergroundTests`；共站兩種順序照舊量 | 867 |
| 真實隧道的規則開給台灣其他線時，機捷不只環北與淡水河變：體育大學變成地下站後整條線不再需要額外的車站寬限，16 個高架站從 10 m 回到 16 m，舊線改建的重鋪範圍接不回去，擬真規則的體檢數字也動了 | 開規則給一條線前後用 `LINE_HEIGHT_REPORT=1` 逐站對照**整條線**，不只看目標站；跑那條線兩種規則的整天體檢與 `RealLineRebuildTests` | 871 |
| 香港青衣：東涌綫在高架 16 m、機場快綫離地 4.4 m。機場快綫鋪在旁邊 25 m 的車道（`overseasLanes`），找真實的橋只找 20 m 內，青衣的高架與青馬大橋都對不到，過海時比東涌綫低 28 m；另外高架站完全不對齊共站高度 | 寫進 `overseasLanes` 的線，找橋與隧道的範圍都要加上車道偏移；共站跟著已有月台的高度（高架上的也算），鋪不上才退回原來的鋪法。量高度時把整條線逐點印出來（`SHARED_STATION_PROFILE`），和旁邊那條線比，不只看車站。竹中還差（六家線竹中端的路徑和內灣線相交），另一張單 | 875 |
| 竹中兩條一起買之後刪六家線，買不回來：內灣線當初是繞著六家線鋪的（偏南 60 m），重鋪的六家線被挪到它旁邊，鉤狀路徑和自己相交，每種退路都被拒。另外試過「重買一律先照原位鋪」，後鋪的內灣線會鋪回六家線正下方、又疊成兩層 | 刪掉再買回來要鋪回第一次買的位置：平常鋪法全被拒才照原位鋪（`whereItStood`），不能反過來。改鋪法後跑 `RealLineBoughtAgainTests`（每張地圖每個線組逐條刪掉再買，檢查位置）；新地圖的線組要加進去 | 528「後來」 |
| 淡海兩條一起買之後刪綠山線再買回來，9 站偏 25–30 m、掉到地面：`onSale` 只看「另一條買了沒有」就把它當成「鋪在另一條旁邊」，但一起買時藍海線只從濱海沙崙起，旁邊沒有軌道；鋪在旁邊 30 m 的線又找不到 20 m 內的真實高架。舊存檔先藍海再綠山也因此差 10–17 m，而且「跟著已有月台」九站一起鋪不上就整條放棄 | 「在另一條之後」只在那條真的鋪在共用段時才算（`isLaidAlong`）；偏移鋪的線找真實結構的範圍要加上偏移（車道、旁邊都一樣）；跟月台高度鋪不上時能跟幾站就跟幾站。改完比 `SHARED_STATION_REPORT` 改前改後，其他地圖要逐行相同 | 493「後來」 |
| 竹中兩條線一高架一地面（作者 140 實機）：竹中站在內灣線與六家線兩條描線中間（相隔 13 m），站點抓最近的內灣線，六家線的路徑從那裡先往回 15 m、跨到自己的線再往前，平滑後成了鉤，月台轉成和內灣線垂直、在站內相交，內灣線只好留在地面；`sharedEnds` 又把站外兩線會合的那段算進去，把內灣線推到 16 m 外，畫不成一座島 | 端點站在兩條描線之間時，選讓整條路徑最短的那條（`endsWithoutDoublingBack`，只比最近那條遠 30 m 內的），路徑兩頭不准折返；共站端點離公司軌道多遠，只看站內與站外 40 m（`sharedEndPast`），站外會合的一段不算；轉乘端點的一股待避線放朝另一條線那側、離正線 4.5 m（`interchangeLoopOffset`），3D 才畫成側式＋兩線之間一座島（6 m 會被畫成每條線自己的窄島），改月台配置要用 `Map3DScene.Builder.addPlatforms` 看實際畫出哪幾座島。改了以後跑 `SHARED_STATION_REPORT` 看每張地圖逐行的差 | 875「後來」 |
| 淡海一起買後，藍海線在濱海沙崙另蓋 4 股端點月台，在綠山線那座島旁 10 m；真實只有一座島，藍海線列車從紅樹林沿綠山線軌道開、站西分出 | 真實上直通別條線軌道的線（`leavesAt`）從那條線月台股道的端點接出去（`leavingNode` 挑不用跨過另一股的那一側），停靠前面的站、複製那條線的月台偏好；沒有平面交叉，所以被接的線要在站的另一側鋪渡線（`leavingStations`）。被接的線不能先刪。過夜放不下的列車改停自己的端點，但回送班一班都別拿掉（拿掉一班，每天收班後就少一列）；決策 57 改停的月台要能往下一站開（GameCore `goesOn`），不然車停到只通別條線的那股就卡死 | 885 |
| 藍海線往漁人碼頭的車停沙崙南股（真實是北股），要先過站東渡線，晚班算在「搶南股」頭上 | 真實有平面交叉的地方就做平面交叉（決策 887 的菱形）：收購時先算交會點（`flatCrossing`）、在那裡放節點、鋪的時候把被越過的那條邊切開（`Piece.crossings`）；兩條正線各接一股（`leavingNode` 的 `across`）。被切開的那條線的兩段仍算它的軌道，記收購軌道時要排除；刪掉再買時交叉節點還在，要重用。說「晚班是哪裡造成的」之前，先用每班從哪站發車晚量過（這次 11 班有 10 班是紅樹林發車晚，不在沙崙） | 885「後來」 |
| 香港欣澳、青衣兩條線同高但隔 35 m、20 m，看起來像兩個站：車道（`overseasLanes`）在共站也保持固定偏移；欣澳的機場快綫車道夾在東涌綫和迪士尼綫中間，迪士尼綫靠不過去 | 車道上的線在兩線共停的站收窄到一座島（`laneIsland`：旁邊那條的股道＋11 m＋自己的股道），只拉近不推遠，拉近量照離畫線遠近漸減（否則斜著進站的線會突然折一下、自己的兩條正線相交）；車道放哪一側要看共站時會不會擋在第三條線中間（機場快綫改到北側）。改完用 `addPlatforms` 確認畫出兩線共用的島 | 753「後來」 |
| 收購支線時真實的短橋（< 160 m）鋪成路堤或地面：決策 279 只讓長橋約束高度，河比 58 m 水域格窄就沒有水域格，離地不到 8 m 就不是高架（平溪 0/4、集集 0/6） | `rail_structures.json` 的短橋兩端放節點，中間的邊在軌道離地 ≥ 0（水上 ≥ 4 m）時鋪成明確的 `.bridge`（`RealLineShortBridge.swift`），高度不改；`Piece.structures` 是逐邊結構，建造處一律讀 `structure(ofEdge:)`。改完用 `LINE_HEIGHT_REPORT=1` 前後逐點比（多出的節點會讓鄰近自動結構的短段挪動），月台要逐行相同 | 950 |
| 日本地圖加九州新幹線（另一個系統、真實高架）：先買地鐵再買新幹線被拒「高度差不到 8 公尺」。`sharedEnds` 把新幹線的博多搬到地鐵空港線月台旁（56 m 外），那裡沒有它的高架資料，就降到地下月台的高度，和空港線同高相交。另外：一張地圖一個系統的假設散在載入、清單、站章各處；筑紫隧道一條邊降 160 m，超過 GameCore 一條邊 128 m 的上限 | 線的站在自己真實的高架上、公司那一站的月台**全在地下**時不搬（`standsOverATunnel`）：同一座站兩層，`uneven` 只准列出那一站（博多），`stacked` 仍要是空的。同名站跨系統時三種順序都買（只買它、它先、它後）。一張地圖的系統用 `OverseasMap.systems`／`map(ofSystem:)` 問，不要比 `system`。高差超過 128 m 的邊可以在深隧道裡切（`allowsDeepNode`）。高鐵車的月台照真實車長（`platformLength`），別的車種不變 | 975 |
| 九州新幹線每站都照時刻表「同時停幾列」蓋股道（博多 2 股、熊本 5 股、新鳥栖與筑後船小屋 2 股），不像真實。改成 6／4 股後：11 m 的島線用第 1 層的彎道朝外面那股靠近，被拒「並行不到 4 m」；博多外側的待避線伸 500 m，超過端點外 260 m 的延伸；往西展開的博多島壓到空港線月台上方。另外空港線最後買時（`sharedEnds(through:)`），新幹線高架上的股道被當成擋路，地下的博多被挪 37 m | 真實構造不同於「同時停幾列」的站，寫一張站表（`RealBranchLine.realLoops`、`realTracks`），只給那條線；地圖包的 `tracks` 不動。待避線一股比裡面那股深一層；端點延伸照最深一層的長度（`runOnLength`）。站往哪側展開要看別條線在哪側（照真實），改了用 `addPlatforms` 數島、兩種順序跑 `SharedStationLayoutTests`。線的站在自己真實的隧道裡時，公司高架上的股道不算（`standsInATunnel`），和 975 的高架對地下對稱 | 995 |
| 月台以站點為中心照列車長推，沿線離真實月台中位數 12 m、合興 166 m、台南 24 m；第一次對齊時九州新幹線熊本被推反（端點站的「待避線要留的空間」比原位還裡面，100 → 277 m），奮起湖移過去落在 70‰ 坡上買不到 | 月台中點放在 OSM 月台兩端中點（`real_platforms.json`、`alignedStations`），長度照舊；端點限制不比原位更往裡推、不比鄰站近；移了鋪不上整條照舊鋪（`laidOffer` 後備），單站先試一半。改鋪法後跑 `StationAlignmentReportTests/testPlatformsLieAlongTheRealOnes`（台灣 20 m 上限），海外與高鐵跑 `STATION_ALIGN_REPORT` 全表和改前比；月台高度、月台緣、跨站淨空守舊版相容區間（assets-2 `OLD-3D-COMPAT.md`） | 1022 |
| 高架站鋪在離地 16 m（決策 462 為了保證跨過地面站），軌面約 17.8 m，比真實 10–12 m 高，車站地標要整棟抬高 | 真實高架上的站最低和站間高架同高（`viaductStation`，10 m）；16 m（`raisedStation`）只留給讓開公司軌道而抬高的共站。改高度前後用 `LINE_HEIGHT_REPORT=1` 與 `SHARED_STATION_REPORT` 逐站比；地形在站段裡起伏的站（熊本）會被真實高架的下限壓在最高點 | 1023 |
| 日本地圖加海鷗接力號（JR 在來線，第三個系統），在武雄溫泉要和西九州新幹線對面轉乘、在博多和地鐵與新幹線共站。武雄溫泉兩條線的月台頭尾相接、相距 28.5 m：N02 的站點在月台東北約 90 m（端點站的月台以站點為中心），OSM 把在來線停的 10 號線標成 `service=siding` 被略掉，西九州新幹線的第二股又鋪在錯的那側。博多：OSM 沒把在來線 2 樓月台標成橋，海鷗接力號鋪在地面，之後買的地鐵跟著地面月台的高度（`sharedPlatformHeight`），被拒「高度差不到 8 公尺」 | 要對面轉乘的站，先用真實的站內配置（幾號線停哪條線、島在哪）對照 OSM：真實停車的股道即使是 siding 也要收，穿站正線不收；端點站點放在島式月台中心，不是 N02 的點；另一條線的第二股照真實的那側（`realLoops`）。真實在高架上而 OSM 沒標的月台，工具寫一段高架並註明來源。改完兩種順序跑 `SharedStationLayoutTests`，看 `platformChange` 是 `.acrossPlatform` | 1028 |
| 日本地圖加山陽新幹線（第四個系統），最後買時博多被推到西邊、離九州新幹線 47 m，疊在地底的空港線上面。`sharedEnds` 把附近公司的軌道都算進去，地下約 10 m 的空港線在西、九州新幹線的 6 股往東排開，往西移比較少就往西移 | 高架上的站不算地底的公司軌道（`raised`／`standsOnAViaduct`，和決策 995 的隧道站不算高架軌道對稱）。新線接到已有多股的共站，兩種購買順序都要跑：先買時看的是別人怎麼排到它旁邊，後買時才走 `sharedEnds` | 1029 |
| 九州新幹線熊本—新水俣（同系統另一條線 `KS2`）在熊本和博多—熊本的月台頭尾相接、相距 25 m：`line_of` 把端點放在讓整條線最短的節點，博多—熊本的熊本是 N02 210 m 月台線的北端，往南的新線取到南端 | 同系統接在已有線端點的新線，端點直接用已有線的那個點（`build_kyushu_shinkansen_south.py` 的 `start_where_hakata_kumamoto_ends`），接上同一條 OSM 高架 way；改完看兩線月台是並排（`SharedStationLayoutTests.between` 4–20 m）而不是頭尾 | 1030 |
| 山陽新幹線改開進九州新幹線的博多月台（第一次跨系統、在第 0 站接上別條線）。九州新幹線博多月台只有 8 節 200 m，16 節的車停不下，晚上沒地方停；加長到 400 m 後，430 m 的月台邊落在待避線的斜段上，兩股彎得不同，正中間只差 3.7 m（GameCore 要 4 m） | 別條線要停進來的站，月台長度照真實依站設定（`realPlatformCars`），待避線的直線段要包住整條月台邊（`holding(half:)` 再加 `platformMargin`），引上線一起加長；接不上的舊存檔照舊法鋪在旁邊。GameCore 的「太近」只給邊號：在 `buildTrackEdges` 暫時印出兩條邊的最近點最快 | 1032 |
| 同一張：從別條線端點接出時，兩個方向的車在接點到自己第二條正線分岔中間那段單線迎面卡死；第二條在彎道上長幾公尺，最短路讓兩向都走第一條。最後買時又接錯：先買的地鐵七隈線隧道也在博多收尾、朝小倉，被當成接點；過夜月台把在來線、地鐵的月台也算進去 | 從端點接出的線，第二條正線從接點就分（短斜段 `joinLead`），離站那段的偏好寫明走哪幾條（`leavingWalk`）；找接點、找要停的月台都只看被接那條線自己的軌道（`acquisition.track`）。一定要跑「最後買」那個順序：先買的線在共站留下的盡頭與月台，只有這個順序看得到 | 1032 |
| 高鐵左營 7 股有 2 股的月台 3D 沒畫（不到 2 m）、一處伸進鄰軌 0.73 m（高度與擺位稽核第 3 項）：兩端照每層 6 m 鋪，第一個不在月台範圍的節點最近也在坡道裡 16 m，待避線中段沿坡道斜度出去，整段月台拱到 13.5 m，外面幾股只剩 4.5 m；只多伸 `platformMargin` 不夠，節點落在坡道終點，切線（前後 25 m）仍看到斜度 | 待避線要伸到月台邊距再加切線看的距離（`ends(of:)` 加 `platformMargin + WorldPath.tangentReach`），月台旁才筆直；真實構造照官方配置與 OSM 寫站表（`thsrZuoyingLoops`），一座島寬跨兩層的坡。先判斷是資料還是規則：月台最窄 2 m、高鐵月台邊 1.76 m 是舊版 3D 相容區間，不調。用 `addPlatforms`（地下站 `Map3DUndergroundStations.lay`）數每站畫出幾座、多寬（`ThsrEndPlatformsTests`） | 993 §10 |
| 九州新幹線各站（`.highSpeed`）的待避線在月台旁拱 2～3.9 m，南港三島有一座在北側（§10 照左營反過來鋪）：月台一半加邊距（116 m）比待避線的直線（100 m）長 | 量每座月台旁的軌道沿月台偏多少（`LoopsStraightBesidePlatformsTests.offsets`，偏差 = 最大 − 最小）；大於 0.5 m 就是拱。照 §10 多伸（`ends(of:at:)` 依站名，`straightensItsLoops`）；站後就是機廠入出庫線的端點（熊本）不能多伸：單買時 16 m 可以，換一個收購順序（先買共站的別條線）就被拒，所以改鋪法要把 `SharedStationLayout*Tests` 的各種順序都跑過。島的位置照 OSM 寫站表（`thsrNangangLoops`），不要拿另一站反過來用；兩座島之間的兩股要小於 7.52 m 或至少一座島寬，不然地下站（`Map3DUndergroundStations.lay`）會把它們配成一座窄島（南港試 9 m 畫成 5.8 m） | 993 §11 |
| 高鐵台中站鋪成 4 股、兩側岸式（和桃園等站同一類），真實是 2 島 6 股、中間 2 股通過線沒有月台；站型表（決策 741）早就寫對，但中間站的鋪法只看「是不是待避站」，沒讀站型表（作者 155 實機） | 中間站的真實構造也寫站表（`thsrTaichungLoops`，`realLoops` 的 `end: false`）：內側待避線 6 m（畫不出月台）、外側再一座島寬、深一層；站表的前兩股是停站列車排定的月台（`routePreferences` 的 `onLoops` 取前兩股），順序不能亂。加新線或新站時拿站型表（`RealStationPlatformTypes`、`platform_types.json` 的 `islands`／`tracks`）和鋪出來的 `addPlatforms` 對一次，不要只對端點站 | 1060 |
| 九州新幹線南延到鹿兒島中央整合為單一 12 站 `KS`、撤除 `KS2` 與熊本站外暫時放置場後，熊本變回中間 2 面 4 線站：`extract_metro_runs.py` 的 `DEPOT_ENDS` 上限把中間站鎖在 3 股而拒收，且博多若未與上行到站一對一折返會堆到 4–5 股、擠佔山陽新幹線 13–16 番線；鹿兒島端未排熊本富合清晨南下出庫班次會逼出 7 組過夜、超出川內留置線實容量 | 中間站若在 `TRACKS_AT_LEAST` 寫明真實多股（熊本 4 股），`DEPOT_ENDS` 檢查取 `max(3, at_least)`；全線有兩座真實線旁基地（富合、川內）時，清晨由富合雙向出庫並將博多到發一對一同步，讓博多維持 `tracks == 2`（留 13–16 番線給山陽）且川內留置線收川內＋鹿兒島中央過夜車，0 回送班；川內是全線唯一地面站（OSM 無 `bridge` 標籤），測試逐站驗離地高與 `addPlatforms` 島側數 | 1082 |
| 九州新幹線南延到鹿兒島中央（`#2989`）收尾連踩四坑：(1) 為了避開博多 2 分鐘衝突把 18 班熊本發車燕子號整批提前 25–33 分鐘，反而惡化成 776 分鐘大死鎖（108 班只發 46 班）；(2) 只跑完 `KyushuShinkansenTests` 就推 PR，漏掉 `SanyoShinkansenTests` 與 `ShinkansenThroughRunsTests` 裡 `13:48/16:48` 同款博多撞車；(3) Debug 跑全日時刻表耗 41 分鐘、或誤在 macOS Release 下寫動 `hashes.lock.json`（浮點尾數與 Linux CI 不同）；(4) 路線拉長到 257 km（收購價 29.38 億）後，`Map3DStationLandmarksTests`、`Map3DTrackKindsTests`、`SharedStationLayoutKyushuTests` 仍用舊的 10 億初始餘額買不起 | (1) **嚴禁整批搬動時刻**，只微調實際撞車的個別班次（如僅將撞 `S_RP` 的 4 班延後 10 分鐘即 0 死鎖、0 迴送車）；(2) 凡改共用站時刻表，推 PR 前必一次跑完該站**單跑＋共存＋直通**整組測試；(3) 全日時刻表本機一律跑**單一 Release 建置**（`-c release -Xswiftc -enable-testing`，約 2 分鐘），不併發兩場 Release 冷編、只改 `.json` 免重編 Swift、macOS Release 下絕不動 `tools/train-models/hashes.lock.json`；(4) 長路線收購價拉高時，必同步排查舊測試的初始餘額並納入改後必檢 | 1082 續（#2989） |
| 台鐵宜蘭線（雙軌 8 節、93.7 公里、27 站、13 座四股待避站）轉台灣實景可收購時連踩四個坑：(1) 四腳亭—瑞芳基隆河段第二正線掃到水格被拒（`besideTrack` 原只開給海外線）；(2) 八堵 7 股與四股待避站月台半長 72 m ＋ `platformMargin` 16 m ＋ `tangentReach` 25 m ＝ 113 m 超過 `.metro` 100 m 直線段，待避線拱出撞鄰股；(3) 台鐵 `islandStations` 沒排除 `overtakeStations`，第二正線外偏 −11 m 直接疊上第二股外側待避線（−5 m − 6 m）；(4) 深澳線在瑞芳西側與宜蘭線並行 980 m（距 6–12 m），超過 `sharedEnds` 預設 630 m 搜尋箱，且先深澳後宜蘭在瑞芳碰 `trackTooClose` 時 `crosses` 未開給台鐵而沒進入 `besideThrough` | 雙軌濱河／濱海線開 `besideTrack` 水位採樣；8 節以上端點／待避站於 `RealLineLayout.ends(of:at:)` 補 `platformMargin + tangentReach`；`islandStations` 排除四股 `overtakeStations`；端點站外有長並行廊帶時給 `sharedEnds` 傳 `alongReach` 並在共用站 `trackTooClose` 放行 `crosses` 進 `besideThrough`；混合端點機廠＋沿線調車場在 `rooms` 讓中間站過夜車進最近沿線機廠。兩種收購順序都要測共站（瑞芳＋深澳、三貂嶺＋平溪）與專屬站房 3D 繪製 | 1093 |
| 之字形折返（阿里山三處、立野）：一條鏈轉 120° 以上被「線形要平順」擋，照 OSM 鋪不出；改成迴圈又不像真實。阿里山另外連踩三坑：(1) 地圖 `track_lines.geojson` 與系統檔的螺旋線在獨立山都自己交叉十次，被判軌道交叉；(2) 交叉處下面那段若限在對方高度下 56 m 內，會把樟腦寮出站的坡卡死；(3) 道岔前 1 m 多切一個節點，後一段的 Bézier 和那 1 m 前的邊不共點、不在 16 m 道岔區內豁免，被判交叉 | 用 `RealBranchLine.zigzags` 列出折返站，`zigzagOffer` 分段鋪：前一段過折返點直線延長成尾端線（道岔、30 m、月台、40 m），折返站在尾端線上、從道岔到月台平；後一段從道岔節點反向用 Bézier 接回線形。GameCore 在前面沒路的停靠站自己倒車（決策 63），不用改核心；時刻表寫通過的折返站要改成停站（`REVERSING_AT`）。自交處先算一次高度，以中點分上下各留半個淨空，下方只限上界；後段跨前段同法，道岔處除外。道岔前不要多切節點 | 1149 |
| 日本地圖加日豐本線（`jrkyushu` 第三、四條線）：一條線只能整條複線或整條單線，真實是北段複線、南段單線；南段和豐肥本線、北段同系統又同在大分停，照決策 862 三條會綁成一組賣；延岡 4 組日向號過夜加兩向通過，時刻要 6 股，單線的站一邊最多兩層（4 股待避線），被拒「有一站放不下股道」 | 複線、單線不同的一條真實線，在分界站切成兩條線一起賣（`NP`、`NS`），各自寫進或不寫進 `singleTrackUrban`；只在轉乘站相遇、有自己月台的同系統線放進 `RealLineBundle.interchangeOnly`，維持單獨賣，兩種順序都測那一站是一站、同高、不疊；單線站要的股數超過 4 股待避線，照真實寫站表（`realLoops` 的 `end: true`，單線每站都當端點鋪），不要硬改地圖包的 `tracks` | 1147 |
| 日豐本線南段（單線）整天跑：跳站的特急進了對向等它的那一股、兩班卡死（高鍋）；過夜車停在南下月台，最後一班日輪號照偏好開進去被擋在佐伯站外；延岡 6 股多過月台清單能列的 4 股 | 單線的線（`singleTrackUrban`）鋪完後，`RealLineLaying.passingLegs` 給班次跳站的腿指定自己方向的月台；`standingAlternates` 給線中間有班次起訖的站的進站腿月台清單，收班的腿先進另一向（或外側待避線），自己方向的留給往前開的車；交會要排在兩班都停的同一站（工具裡算），不要只讓一班停、一班通過 | 1147 |
做完一件收購鋪線的工作，在第 4 節加一列，寫決策號。
