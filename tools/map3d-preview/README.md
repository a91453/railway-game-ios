# 3D 地圖的預覽圖

決策 238。原生 3D 地圖在 Linux 上看不到（沒有 Metal），這組工具把 Swift 蓋好的場景輸出成檔案，用一頁 WebGL 照 `Map3DShaders.metal` 的同一個算式在無頭的 Chromium 裡畫，得到 PR 與 `docs/art/` 用的前後對照圖。決策 231–238 的預覽都是這樣做的。

**不是 Metal、不是 iPhone 的畫面**：光線、貼圖、陰影的算式相同，但抗鋸齒、精度與實機不同，實機要看 TestFlight。

## 檔案

- `Map3DPreviewDump.swift.txt`：一個 XCTest，蓋好場景後寫出頂點、索引、陰影與鏡頭。不是測試，所以不放在 `Tests/` 裡；要用時複製過去，用完刪掉。
- `index.html`：WebGL 頁，讀上面寫出的檔。決策 455：遠景城市的方塊以實例寫在 `<前綴>.boxes`（每個 88 bytes），頁面照 `map3dBoxVertex` 的算式展開。
- `render.cjs`：用 Playwright 開那一頁，每個鏡頭拍兩張（有、沒有陰影）。檔案由本機 127.0.0.1 的一個小 HTTP 伺服器給（決策 385）：用 `page.route` 回應時，超過 100 MB 的場景會讓 DevTools 的管道斷掉。
- `render.sh`：把上面串起來。

需要 Node 與 Playwright（Apache-2.0，只在開發機用，不進 App）。雲端 session 已裝好 Chromium，不要再 `playwright install`。

## 用法

```sh
cp tools/map3d-preview/Map3DPreviewDump.swift.txt Tests/GamePresentationTests/Map3DPreviewDump.swift
swift build --build-tests
MAP3D_DUMP=/tmp/towns MAP3D_WORLD=towns \
  MAP3D_VIEWS="near:2000:-2420:320:30;far:0:0:2600:0" \
  swift test --skip-build --filter Map3DPreviewDump
tools/map3d-preview/render.sh /tmp/towns /tmp/towns near,far   # macOS 內建的 realpath 沒有 -m：先 brew install coreutils，或直接照 render.sh 的內容呼叫 render.cjs
rm Tests/GamePresentationTests/Map3DPreviewDump.swift
```

環境變數：

| 變數 | 意思 |
| --- | --- |
| `MAP3D_DUMP` | 輸出檔的前綴（必填） |
| `MAP3D_WORLD` | `towns`（測試用兩鎮地圖）、`demo`（示範地圖）、`taipei`（台北車站的實景新局）、`taipeiline`（穿過台北車站的一條線，同畫面成本報告；決策 321）、`kaohsiung`、`taichung`、`douliu`（三個車站的實景新局；`douliu` 是決策 389 加的）、`realdemo`（瑞芳、平溪的實景示範）、`xiaogang`（高鐵示範的世界讀進小港機場周圍 3 km 的真實人口與分區，焦點在機場；決策 385）、`island`（任一點的新局，見 `MAP3D_AT`；決策 707）、`hongkong`（香港地圖的新局，看 `MAP3D_AT`，不設就是中環；`MAP3D_BASEMAP=1` 連地圖包的底圖一起讀，`MAP3D_FOOTPRINTS=1` 連地圖包的建物一起讀，`MAP3D_BUY=hkmtr:AEL,hkmtr:SIL` 先買下這幾條綫；決策 712）、`rovaniemi`（羅瓦涅米地圖的新局，同樣看 `MAP3D_AT`，不設就是車站；`MAP3D_BUY=vr:KJA,vr:MUL`；決策 799）、`fukuoka`（福岡地圖的新局，看 `MAP3D_AT`，不設就是天神；決策 920）、`kansai`（關西地圖的新局，看 `MAP3D_AT`，不設就是大阪車站；決策 2348） |
| （注意） | `taipei`、`kaohsiung`、`taichung`、`douliu` 的土地不是真實的：`GameWorld.newGame(anchor:)` 不給土地，用空白地圖的種子城鎮（底圖、足跡、地標仍是真的）。要看 App 新局在那裡的樣子，用 `MAP3D_WORLD=island MAP3D_AT=緯度:經度`（決策 431 的「後來」） |
| `MAP3D_AT`、`MAP3D_LAND` | 和 `MAP3D_WORLD=island` 一起用（決策 707）：`MAP3D_AT=緯度:經度` 是新局的中心；`MAP3D_LAND=towns` 不讀真實土地（空白地圖的城鎮，機場截圖場景改之前的樣子，邊長兩倍）、`empty` 沒有土地（那些場景現在的樣子）、不設就是 App 新局讀的真實人口與分區 |
| `MAP3D_FOCUS` | `緯度:經度`：場景的原點放在這裡，不用世界自己的焦點（決策 822：新局中心照不到的河邊）；`MAP3D_VIEWS` 的座標從這一點量 |
| `MAP3D_BASEMAP` | `1`：讀 App 的台灣底圖（決策 234） |
| `MAP3D_LANDCOVER` | `1`：讀 App 的地表覆蓋（`taiwan_landcover.dat`，ESA WorldCover），鄉間的地面顏色與森林裡的樹（決策 811） |
| `MAP3D_NOBUILD` | `1`：讀 App 的不蓋區與機場建物（`taiwan_no_build.json`，決策 385）與機場場面（`taiwan_airfields.json`，決策 699）；不設就是改之前的畫法 |
| `MAP3D_CITY` | `1`：讀高雄、台中車站周圍的城市圖塊（決策 239；要和 `MAP3D_BASEMAP=1` 一起用） |
| `MAP3D_FOOTPRINTS` | `1`：讀 App 的真實建物足跡（`taiwan_buildings.pmtiles`，決策 389；要和 `MAP3D_BASEMAP=1` 一起用） |
| `MAP3D_VIEWS` | 鏡頭，`名字:x:z:距離:方向角度` 以 `;` 分開，座標是場景的公尺；可再加 `:高度`，看那個高度的點（山上的車站，決策 321），再加 `:傾角`（度，從正上方算起；不給就照距離自動傾斜），從側面看長橋 |
| `MAP3D_CROP` | `x:z:半徑`：只輸出這一圈內的分塊（大場景會讓瀏覽器記憶體不夠） |
| `MAP3D_MINUTE` | 一天裡的第幾分鐘（`0`–`1439`），照那時的光線畫；預設 `840`（14:00） |
| `MAP3D_DAY` | 遊戲的第幾天（從 `0` 起；一年 360 天、一個月 30 天，12 月 21 日是 `350`）：和 `MAP3D_MINUTE` 一起用，照那天那地的太陽畫（決策 813，同 App）；不設就是固定 06:00 升、18:00 落的光線 |
| `MAP3D_HEIGHTS` | `1`：世界還沒讀的地面用 App 的高度檔（`taiwan_heights.dat`；`hongkong`、`rovaniemi` 用地圖包自己的 `heights.dat`，`MAP3D_LANDCOVER` 同），和 App 一樣；沒買線的世界也先給地面（`mapGround()`，同 `GameLauncher`），不然整張圖是 0 m 的平地（決策 865 的交接） |
| `MAP3D_LIFE` | `x:z:距離`：決策 259 的行人與車輛，鏡頭在這個距離看這一點時畫的那些（時鐘的第 36,000 秒），每個實例展開成網格 |
| `MAP3D_GARBAGE` | 秒數：和 `MAP3D_LIFE` 一起用，加上決策 437 傍晚的垃圾車（與跟著的資源回收車）：第一個附近有街道收運的那天的 19:30，街道時鐘的這一秒；印出車的位置 |
| `MAP3D_LIFE_DETAIL` | `reduced`：和 `MAP3D_LIFE` 一起用，畫舊機型的份量（決策 259） |
| `MAP3D_BUSY` | `1`：和 `MAP3D_LIFE` 一起用，每個車站都當作候車 400 人、一天 8,000 人次 |
| `MAP3D_WEATHER` | `rain`、`thunderstorm`、`typhoon`：那種天氣的光線與霧（決策 277），和第 36,000 秒的雨絲（決策 320）。雨絲照手機畫：圖當成 533 × 300 點、每點 3 像素；預設是晴天 |
| `MAP3D_DETAIL` | `far`：輸出遠處看到的簡化版城市（決策 238）；`near`：近版但不含最近一層（決策 267 的騎樓、遮雨棚、晾衣）；預設是最近的完整版（連街道設施一起，決策 244：每個實例展開成網格） |
| `MAP3D_LEVEL`、`MAP3D_GROUND` | 和 `MAP3D_DETAIL=far` 一起用（決策 2348）：`MAP3D_LEVEL=數字` 照決策 709 的那一級輸出，那麼遠看不見的小東西不畫，地面在第 3 級起換成簡化的，和 App 一樣；`MAP3D_GROUND=cut` 地面照原本挖開的畫，當作「之前」的圖。不設就是遠景版全部 |
| `MAP3D_TRAINS` | `x:z`：在這一點的灰色地面上排出每一套列車（決策 318），一列一套：頭車、中間車、最後一節，最上面一列是一般通勤車；和 `MAP3D_CROP` 一起用 |
| `MAP3D_REAL` | `1`：用 App 的全部真實鐵路資料（含 `rail_tracks.json` 與時刻表），場景會畫真實線的每一股軌道（決策 402、742）；不設就只有中心線，沒有真實軌道；`hongkong`、`rovaniemi` 連地圖包的鐵路一起讀（它們的橋與隧道） |
| `MAP3D_BUY_STATION` | 台鐵站名：和 `MAP3D_WORLD=island`、`MAP3D_AT=該站緯度:經度` 一起用，先照站卡收購這一站（決策 400 A.8），連帶 `MAP3D_REAL=1`；看收購後真實軌道讓不讓開（決策 742） |
| `MAP3D_LINE` | `x:z;x:z;...`：在選好的世界上鋪一條玩家的路線，經過這些點（場景的公尺），每一點一個車站與月台；鋪了之後場景的原點會移到路線的範圍中間，鏡頭照輸出的 `.json` 裡 `stations` 的座標對 |
| `MAP3D_LINE_TYPE` | 車種代碼（`A`、`APM`、`C`、`HSR`…）：和 `MAP3D_LINE` 一起用，那條路線的列車換成這個車種，軌道照它的種類畫（決策 964） |
| `MAP3D_TRAIN` | `x:z:x:z[:高度]`：一列三節的通勤車停在軌道上，車頭在第一點、往第二點排；高度預設 0.2，玩家的軌道（道床 0.5 m）給 0.7。列車的面輸出成層 -20，預覽頁照決策 721 夜裡不把它變暗 |
| `MAP3D_TRAIN_TYPE` | 車種代碼：和 `MAP3D_TRAIN` 一起用，停著的三節車畫成這個車種；不設是一般通勤車 |
| `MAP3D_BOOMS` | `0`–`1`：平交道的柵欄桿（App 裡每格跟著列車畫，決策 941）放下這麼多，`0` 豎起、`1` 放平；並印出每個平交道的位置，方便對鏡頭 |
| `MAP3D_MIRROR` | `0`：玻璃與水面不反光（決策 356，同省電畫質），當作「之前」的圖；預設照 `Map3DReflection` 畫天空的 Fresnel、太陽高光、夜裡玻璃裡的城市燈光、水面波紋（波紋停在第 0 秒） |
| `MAP3D_SUN` | `0`：沒有太陽陰影貼圖（決策 357，同省電畫質；決策 232 的團狀影子照原本的深淺），當作「之前」的圖；預設照 `Map3DSunShadow` 的「自動」畫質畫（2048 見方，`index.html` 先從太陽畫一次深度）。預覽裡的招牌沒有接太陽陰影（App 有） |
| `MAP3D_SIGNS` | `0`：不輸出招牌（決策 352），當作「之前」的圖；看板的外框還在，因為它是網格。預設輸出 `<前綴>.signs`（每塊 16 個 float），`render.sh` 一起畫，時鐘照 `MAP3D_MINUTE`，LED 螢幕停在第一張圖 |

前後對照：在 `main` 的 worktree 與分支上各跑一次同樣的鏡頭，再把兩張上下拼起來（`docs/art/*/` 的圖都是上半 `main`、下半新版）。PR 只把一張總覽放進 `docs/art/<資料夾>/`，其他圖放 `a91453/railway-reference-private: Railway/game-art-previews/docs/art/<同一資料夾>/`（作者 2026-10-21 的規則，CLAUDE.md）。

差異圖（`docs/research/GAME_AI_TOOLS_2026-10-15.md` §6.3）：前後兩張同一個鏡頭的圖，標出哪些像素變了、變了多少。只當審查的證據，不當通過門檻。

```sh
node tools/map3d-preview/diff.cjs before-close-shadows.png after-close-shadows.png diff-close.png
# 9321 of 1440000 pixels differ (0.65%)
```

- `diff.cjs`：在 `render.cjs` 用的同一個無頭 Chromium 裡用 canvas 解 PNG，跑 pixelmatch（門檻 0.1），寫出差異圖（紅色是變了的像素，其他淡掉）並印出變了幾個像素。
- `pixelmatch.mjs`：pixelmatch 7.2.0 的 `index.js`，一字未改（sha256 `52c6026c…5788`）；授權 ISC，版權行與原文在 `pixelmatch.LICENSE`（複製或改寫時一起保留）。作者 2026-10-21 同意加這個依賴（「pixelmatch 可以加」），只在 `tools/` 與本機用，不進 App 的 bundle，不加 npm 套件。
- 前後圖要同一個鏡頭、同一個時刻；只改一個東西時，在同一個分支上開關那個東西各輸出一次（例如決策 314 的路線色帶：`Map3DScene` 不給 `lineBands` 與給的），比兩個 worktree 省一次建置。

## 地標的比對圖（決策 457）

`Map3DLandmarkStudio.swift.txt` 把中正紀念堂、兩廳院、國父紀念館排成四列、每一版一欄，畫在灰色地面上，每棟七個方向（正面、右前、右、背面、左、左前、高處）。一欄是一個資料夾裡的 `<地標>.raw`（`STUDIO_EXPORT` 從某個 commit 匯出的模型，或 `blender_mesh_to_raw.py` 轉的參考庫 `blender-buildings-v1` 網格），或 `LIVE`（現在這份程式）。

```sh
cp tools/map3d-preview/Map3DLandmarkStudio.swift.txt Tests/GamePresentationTests/Map3DLandmarkStudio.swift
swift build --build-tests
# 舊版：在那個 commit 的 worktree 裡同樣複製、建置，再
STUDIO_EXPORT=/tmp/old swift test --skip-build --filter Map3DLandmarkStudio
python3 -I tools/map3d-preview/blender_mesh_to_raw.py <參考庫>/Railway/rail-reference/regions/taiwan/source/rail-3d/assets/blender-buildings-v1/national-theater /tmp/blender/nationalTheater.raw
STUDIO_DUMP=/tmp/sheet STUDIO_COLUMNS=/tmp/old,/tmp/blender,LIVE swift test --skip-build --filter Map3DLandmarkStudio
tools/map3d-preview/render.sh /tmp/sheet /tmp/png/s r0c0-front,r0c1-front,...
rm Tests/GamePresentationTests/Map3DLandmarkStudio.swift
```

鏡頭的名字是 `r<列>c<欄>-<方向>`；Blender 的四個檔名是 `chiangKaiShekMemorialHall`、`nationalTheater`、`nationalConcertHall`、`sunYatSenMemorialHall`。

`STUDIO_MARKS=<地標>,...` 換成別的地標當列（決策 457「後來」用 `taipeiMainStation`、`taipei101`、`kaohsiungMainStation`，Blender 檔名同這些名字）；這時欄距與鏡頭距離照模型的寬與高放大。101 這種高的模型，旁邊的欄會闖進畫面，一欄跑一次（`STUDIO_COLUMNS` 只給一個）比較乾淨。
