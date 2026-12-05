# 已接進遊戲的地標與車站：俯視疊 OSM 外框（決策 1175，LANDMARK-OSM-ALIGN）

2026-12-05 在 Mac 本機跑，`main` `8a8a673b3` 加這個分支。做法照工作室的 `osm-overlay-check.jpg`（assets-2
`tw-station-exteriors-taichung-nangang-2026-12/revision-1/tools/render_views.py`）：從正上方正交看，2.5 px/m，
紅＝模型對到的外框，綠＝遊戲圖磚裡的 OSM／Overture 建物，紫＝遊戲圖磚裡的政府圖建物，藍＝OSM 原始外框，橘＝遊戲還會畫、又壓進模型的建物，灰＝遊戲裡的模型，十字＝模型中心。差別是這裡用的是**遊戲真正擺的位置**
（登記的經緯度、模型方向、台北地標的 `rotation`、日月潭的 `turn` 與 offset、車站外觀研究的原點），座標也照遊戲那張地圖的
`RealWorldFrame` 換算，不是模型自己的原點。

![overview](overview.jpg)

## 尺：遊戲自己的建物圖磚優先，OSM 第二

作者 12-05 定的：照遊戲合建物外框的優先順序，**不加隨機補的房子**。所以主尺是遊戲讀的建物圖磚
（`taiwan_buildings.pmtiles` 與各地圖包的 `buildings.pmtiles`）裡、實測來源的外框：OSM 與 Overture（`StoreysFrom` 0、1），
加上遊戲已經合進去的政府圖：臺中市都市計畫圖（決策 1015）、香港地政總署（決策 729）、芬蘭測量局（決策 1009）、
使用執照（3 只給樓高、不給外框）。日本的 PLATEAU 照決策 1001 排在 OSM 之後，圖磚裡已經合好。台北的 NLSC 是付費的，遊戲沒用，這裡也沒有。
圖磚的判定落在「沒蓋到／只有基地／OSM 沒有」時，才改用 OSM 原始外框（`building`、`man_made`、廟宇面）判，表裡兩個都列。

另外照遊戲的 `LandmarkPlan` 同一條規則（遠景模型蓋住外框中心，或蓋住三分之一以上的角就不畫；`replaces` 的方格）
算出遊戲**還是會畫**、又和模型重疊超過 2 m² 的建物，畫成橘色：「壓進模型的」。

## 結果（236 個）

| 判定 | 個數 | 意思 |
|---|--:|---|
| 對準 | 153 | 移 40 m、轉 45° 內找不到讓重疊多 0.10 以上的，或重疊 ≥ 40% |
| 形狀和外框不同 | 26 | 位置、方向沒有更好的，但模型只是外框的一部分或比外框多 |
| 只有整片基地外框 | 8 | 外框是整個境內／園區（太宰府、熊本城、平和公園、美麗華） |
| 沒蓋到外框 | 25 | 橋、雕像、鳥居、碼頭、遊樂設施：沒有建物外框，最近的只是猜 |
| 沒有外框 | 11 | 附近連猜的都沒有（野柳岩石、摩天輪、吊橋） |
| 工具說要修 | 13 | 看過疊圖後留 7 個，見下表 |
| 遊戲還會畫、又壓進模型的建物 | 18 個地標 | 看過後留 5 個（其餘 ≤ 50 m² 或是模型邊上的細條） |

逐個的數字在 [report.md](report.md)（判定、位移、轉角、重疊、移正後重疊、對 OSM 的判定、壓到的建物、埋深、浮空、OSM way）。

## 交規劃派工的清單

看過每一張疊圖後留下的（[picked.txt](picked.txt)，總覽圖就是這 15 個）。數字是工具找到的「讓重疊最多的移法」，東、北為正；
做的人照外框再對一次，不要直接抄。

**要修位置**

| 地標 | 怎麼修 | 重疊 現在 → 移正後 | 依據 |
|---|---|---|---|
| `tpe-temple-provincial-city-god` 臺灣省城隍廟 | 中心往南 8 m | 46% → 82% | OSM way 552620589，外框完整 |
| `omura-depot-office` 大村車両基地事務所 | 往西 7.5、往南 8.5 m | 26% → 69% | OSM way 951579139 |
| `b2-fenqihu` 奮起湖站外觀研究 | 繞原點順時針轉 43°，再往東 5.5、往北 19.5 m | 23% → 86% | OSM way 444296747（奮起湖站）是斜的，模型是正南北 |
| `tra-taichung` 臺中新站（決策 1174） | 繞 `Map3DTaichungNewStation.origin` 逆時針再轉約 3°（20.95° → 23.5–25°），轉完再對一次軌道 | 工具門檻 5° 以下，作者在遊戲裡看出來的 | OSM 軌道 way 442234245、442234246、581277606 在站內朝東偏北 23–25°；模型照站房外框最小矩形擺成 20.95°，250 m 屋頂兩端各差約 6 m |

**先看再決定**

| 地標 | 工具說 | 看的時候注意 |
|---|---|---|
| `hk-ocean-park-aquarium` 海洋奇觀 | 往西南 15.6 m，54% → 76%（地政總署、OSM 都這樣說） | 模型是長方形、外框有圓弧，可能是形狀而不是位置 |
| `rovaniemi-church` 羅瓦涅米教堂 | 往西 7.5、往北 7 m，36% → 61%（芬蘭測量局；OSM 說 5.3 m） | 兩把尺方向一致，差幾公尺 |
| `rovaniemi-glass-gallery` 玻璃長廊 | 往東北 32 m（芬蘭測量局） | 模型往西南伸得比外框長很多；是位置錯還是模型多做了一段 |
| `hk-ocean-park-cable-station-upper` 纜車上站 | 轉 −45°（地政總署；OSM 說對準） | 轉到搜尋的邊界，長方形轉 45° 常是假的；但地政總署外框和模型方向看得出不同，又壓到 686 m² 遊戲建物 |

**遊戲還會在模型裡畫一棟建物**（模型沒有蓋住外框中心或三分之一的角，`LandmarkPlan` 就不會拿掉它）：
要在遊戲裡看那棟有沒有從模型裡穿出來；有的話在登記加 `replaces`，或讓遠景模型蓋住它。

| 地標 | 壓到的 | 說明 |
|---|--:|---|
| `hk-coliseum` 紅磡體育館 | 8,835 m² | 地政總署外框比模型大一圈，四個角都在模型外 |
| `hk-park-manor` 迷離莊園 | 1,119 m² | |
| `hk-west-kowloon-station` 西九龍站 | 647 m² | 西邊一條 |
| `yamaguchi-kaikyo-yume-tower` 海峽夢塔 | 448 m² | 塔腳的外框比塔身大 |
| `jp-dazaifu-romon` 太宰府樓門 | 180 m² | 樓門自己的外框 |

**地面**（`Map3DLandmarkGroundTests` 同一套量法，腳下最低的畫出地面比模型腳低多少、又沒有台基）：

| 地標 | 下坡側離地 | 說明 |
|---|--:|---|
| `tw-wenwu-front-hall` 文武廟前殿 | 3.51 m | 三殿都是嵌進山坡的（`sink`，在 `sunkByDesign`），所以只量了「埋」，沒人量過下坡側；要在遊戲裡看有沒有懸空的縫 |
| `tw-wenwu-main-hall` 文武廟正殿 | 2.33 m | 同上（總覽圖只放前殿） |
| `nagasaki-glover-house` 舊哥拉巴住宅 | 1.18 m | 同上（嵌進南山手的坡） |
| `hk-ocean-park-slides` 海洋公園滑梯 | 3.7 m | 遊樂設施，站在最低點以外的地方；要看是不是設計的支架 |
| `hk-ocean-park-arctic-blast` 極地時速 | 1.21 m | 同上（總覽圖沒放） |

埋太深的：除了 `sunkByDesign` 寫了原因的，**一個都沒有**（和 `Map3DLandmarkGroundTests` 一致）。

**看過、是假警報的**：香港故宮（地政總署外框連著廣場，模型對主樓；OSM 說對準）、迪士尼睡公主城堡（外框是整片城堡區）、
海洋公園旋轉木馬（圓的，5.7 m 小於它的半徑；OSM 說對準）、稻佐山展望台（圓的）、迪士尼旋轉木馬與 U 型雲霄飛車（不是建物）。

## 量法

`tools/landmark-align/align.py` 的開頭有完整說明；簡單講：

1. `LandmarkAlignmentDumpTests`（設 `LANDMARK_ALIGN_OUT` 才跑）把每個模型高於腳 0.3 m 的三角形（不算鋪面、院子）照遊戲的擺法投到地上，
   連同遊戲地圖在那裡每度幾公尺、腳下地面的量測，寫成一個 JSON。這個檔是作者的模型輪廓，只在 Mac 本機，不進 repo。
2. OSM 從整份 extract 讀（CLAUDE.md 的規則，不問 Overpass）：`building`、`man_made` 的儲槽／水塔／塔／橋、
   沒有 building 標籤的 `amenity=place_of_worship`（萬華清水巖、士林慈諴宮都是這樣標的）與 `historic` 面。
3. 外框先取遊戲的建物圖磚（上面「尺」一節），沒有才取 OSM。對到的外框：模型蓋住一半以上、且不大於模型兩倍的；或蓋住模型三成以上、不大於三倍的。更大的（基地、境內）只在沒別的時候用，判「OSM 只有整片基地外框」。
4. 重疊率＝交集÷聯集。「該移多少」是把模型與外框畫在格子上做互相關，在 40 m、45° 內找重疊最大的移法與轉法；
   只有讓重疊多 0.10（轉再多 0.08）以上才算，所以模型只是外框的一部分時不會被硬拉到外框中心。
5. 位移門檻 5 m 或外框邊長的 5%（大站房容許多一點），轉角門檻 5°。

這次讀的 extract（osmtoday.com，2026-12-05 下載）：`asia/taiwan.pbf`、`asia/japan/kyushu.pbf`、`asia/japan/chugoku.pbf`（山口）、
`asia/china/hong_kong.pbf`、`europe/finland/lapland.pbf`。

## 沒涵蓋的

- 日月潭的碼頭照遊戲會滑到畫出的岸邊（`shoreSlide`），這裡用的是滑之前的位置；船沒量。
- 車站地標（博多、熊本、多良）與外觀研究照軌道高度站（決策 1020、625），地面那欄不量。
- 樹林（決策 1165，`drapes`）是一棵棵貼在地面的，不量。
- #3173（臺中新站、南港）合了以後重跑過（併 `main` 後），量的是新模型。

## 重跑

```sh
LANDMARK_ALIGN_OUT=$PWD/work/landmark-align/items.json swift test --skip-build --filter LandmarkAlignmentDumpTests
uv run --with osmium --with shapely --with pillow --with numpy python -I tools/landmark-align/align.py \
    --items work/landmark-align/items.json \
    --pbf taiwan=taiwan.pbf --pbf fukuoka=kyushu.pbf --pbf fukuoka=chugoku.pbf \
    --pbf hongkong=hong_kong.pbf --pbf rovaniemi=lapland.pbf \
    --cache work/landmark-align/osm --out work/landmark-align/out \
    --pick docs/art/landmark-osm-align-2026-12/picked.txt
```

讀 OSM 第一次約 4 分鐘（之後讀 `--cache`），比對與畫圖約 3 分鐘。工具的自我測試：
`uv run --with shapely --with pillow --with numpy python -I tools/landmark-align/align.py --selftest`。
