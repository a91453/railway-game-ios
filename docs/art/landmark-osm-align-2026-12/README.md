# 已接進遊戲的地標與車站：俯視疊 OSM 外框（決策 1175，LANDMARK-OSM-ALIGN）

2026-12-05 在 Mac 本機跑，`main` `8a8a673b3` 加這個分支。做法照工作室的 `osm-overlay-check.jpg`（assets-2
`tw-station-exteriors-taichung-nangang-2026-12/revision-1/tools/render_views.py`）：從正上方正交看，2.5 px/m，
紅＝模型對到的 OpenStreetMap 外框，灰＝遊戲裡的模型，藍＝附近其他建物，十字＝模型中心。差別是這裡用的是**遊戲真正擺的位置**
（登記的經緯度、模型方向、台北地標的 `rotation`、日月潭的 `turn` 與 offset、車站外觀研究的原點），座標也照遊戲那張地圖的
`RealWorldFrame` 換算，不是模型自己的原點。

![overview](overview.jpg)

## 結果（236 個）

| 判定 | 個數 | 意思 |
|---|--:|---|
| 對準 | 154 | 沒有比現在更好的位置（移 40 m、轉 45° 內找不到讓重疊多 0.10 以上的），或重疊 ≥ 40% |
| 形狀和 OSM 不同 | 26 | 位置、方向沒有更好的，但模型只是外框的一部分或比外框多（熊本站、高鐵台中站、赤柱、迪士尼大街） |
| OSM 只有整片基地外框 | 12 | 外框是整個境內／園區（太宰府、熊本城、平和公園、美麗華） |
| 沒蓋到 OSM 外框 | 21 | 橋、雕像、鳥居、碼頭、遊樂設施：OSM 沒有建物外框，工具找的最近建物只是猜，看過都不是 |
| OSM 沒有外框 | 13 | 附近連猜的都沒有（野柳岩石、摩天輪、吊橋） |
| 工具說要修 | 10 | 看過疊圖後留 5 個，見下表 |

逐個的數字在 [report.md](report.md)（位移、轉角、重疊率、移正後重疊、中心差、埋深、浮空、OSM way）。

## 交規劃派工的清單

看過每一張疊圖後留下的（[picked.txt](picked.txt)）。數字是工具找到的「讓重疊最多的移法」，東、北為正；
做的人照 OSM 外框再對一次，不要直接抄。

| 地標 | 怎麼修 | 重疊 現在 → 移正後 | 依據 |
|---|---|---|---|
| `tpe-temple-provincial-city-god` 臺灣省城隍廟 | 中心往南 7.5 m | 46% → 83% | OSM way 552620589，外框完整 |
| `omura-depot-office` 大村車両基地事務所 | 往西 8.5 m、往南 5.5 m | 26% → 69% | OSM way 951579139 |
| `b2-fenqihu` 奮起湖站外觀研究 | 繞原點順時針轉 43°，再往東 5.5、往北 19.5 m | 23% → 87% | OSM way 444296747（奮起湖站）是斜的，模型是正南北 |
| `hk-ocean-park-aquarium` 海洋奇觀 | 先看：工具說往西南 15.6 m，但模型是長方形、OSM 外框有圓弧，可能是形狀而不是位置 | 54% → 77% | OSM way 96936293 |
| `rovaniemi-church` 羅瓦涅米教堂 | 先看：5.3 m（往西 3.5、往北 4.0） | 45% → 56% | OSM way 190256486 |

地面（`Map3DLandmarkGroundTests` 同一套量法，腳下最低的畫出地面比模型腳低多少、又沒有台基）：

| 地標 | 下坡側離地 | 說明 |
|---|--:|---|
| `tw-wenwu-front-hall` 文武廟前殿 | 3.51 m | 三殿都是嵌進山坡的（`sink`，在 `sunkByDesign`），所以只量了「埋」，沒人量過下坡側；要在遊戲裡看有沒有懸空的縫 |
| `tw-wenwu-main-hall` 文武廟正殿 | 2.33 m | 同上 |
| `nagasaki-glover-house` 舊哥拉巴住宅 | 1.18 m | 同上（嵌進南山手的坡） |
| `hk-ocean-park-slides` 海洋公園滑梯 | 3.7 m | 遊樂設施，站在最低點以外的地方；要看是不是設計的支架 |
| `hk-ocean-park-arctic-blast` 極地時速 | 1.21 m | 同上 |

埋太深的：除了 `sunkByDesign` 寫了原因的，**一個都沒有**（和 `Map3DLandmarkGroundTests` 一致）。

## 量法

`tools/landmark-align/align.py` 的開頭有完整說明；簡單講：

1. `LandmarkAlignmentDumpTests`（設 `LANDMARK_ALIGN_OUT` 才跑）把每個模型高於腳 0.3 m 的三角形（不算鋪面、院子）照遊戲的擺法投到地上，
   連同遊戲地圖在那裡每度幾公尺、腳下地面的量測，寫成一個 JSON。這個檔是作者的模型輪廓，只在 Mac 本機，不進 repo。
2. OSM 從整份 extract 讀（CLAUDE.md 的規則，不問 Overpass）：`building`、`man_made` 的儲槽／水塔／塔／橋、
   沒有 building 標籤的 `amenity=place_of_worship`（萬華清水巖、士林慈諴宮都是這樣標的）與 `historic` 面。
3. 對到的外框：模型蓋住一半以上、且不大於模型兩倍的；或蓋住模型三成以上、不大於三倍的。更大的（基地、境內）只在沒別的時候用，判「OSM 只有整片基地外框」。
4. 重疊率＝交集÷聯集。「該移多少」是把模型與外框畫在格子上做互相關，在 40 m、45° 內找重疊最大的移法與轉法；
   只有讓重疊多 0.10（轉再多 0.08）以上才算，所以模型只是外框的一部分時不會被硬拉到外框中心。
5. 位移門檻 5 m 或外框邊長的 5%（大站房容許多一點），轉角門檻 5°。

這次讀的 extract（osmtoday.com，2026-12-05 下載）：`asia/taiwan.pbf`、`asia/japan/kyushu.pbf`、`asia/japan/chugoku.pbf`（山口）、
`asia/china/hong_kong.pbf`、`europe/finland/lapland.pbf`。

## 沒涵蓋的

- 日月潭的碼頭照遊戲會滑到畫出的岸邊（`shoreSlide`），這裡用的是滑之前的位置；船沒量。
- 車站地標（博多、熊本、多良）與外觀研究照軌道高度站（決策 1020、625），地面那欄不量。
- 樹林（決策 1165，`drapes`）是一棵棵貼在地面的，不量。
- 還沒合的 #3173（臺中新站、南港）量的是 `main` 上的舊研究模型；合了以後重跑一次即可。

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
