# 真實機廠的位置

決策 479、489：收購真實路線時，一起蓋出它真實的機廠。`depot_site.py` 從一整包台灣的 OpenStreetMap 檔讀出機廠的位置：入出庫線從正線分出的地方（淡海機廠是正線的盡頭），以及停車線的近端與遠端。這些數字存在 `Sources/GamePresentation/RealLineDepot.swift` 的 `RealLineDepotSite`。

```sh
pip install osmium        # BSD 2-Clause，決策 93
curl -LO https://osmtoday.com/asia/taiwan.pbf
python3 -I tools/rail-depots/depot_site.py taiwan.pbf
```

約 1 分鐘。資料是 OpenStreetMap 貢獻者的，授權 ODbL 1.0；遊戲的資料來源畫面已經標示 OpenStreetMap。

2026-10-29 用的是 osmtoday.com 的整包檔：

- 三峽機廠（way 619043484）：入出庫線在橫溪與龍埔之間的渡線（way 1156270818）離開正線，停車線（way 1136774767、1136774768）在正線西南方約 200 到 500 m。
- 三鶯線的 19 個月台面，每個長 40.1 到 41.7 m。
- 安坑機廠（way 724086719，決策 535「續」ANKENGDEPOT，2026-11-01 的整包檔）：在雙城南邊、正線西側，一條約 300 m 長、80 m 寬的帶狀用地，方向北北西。兩條正線（way 1140796056、1140796057）過了雙城約 440 m 在 (24.942990, 121.487251) 結束；真實的入出庫線從那裡向西、再向北繞回來（側線 way 1507904855／56、525679928、724086715），從北端進停車股道。停車股道是並排的兩組，way 1140796066 到 1140796072 的 7 股和 1140796074 到 1140796078 的 5 股，長約 75 到 127 m，南端中點 (24.943575, 121.487290)、北端中點 (24.944371, 121.486844)。雙城過去的兩組渡線是 way 1137757771／72（約 24.9455, 121.489）和 1137758430／31（中點 24.943964, 121.488158）。
- 淡海機廠（way 651032395，決策 489）：綠山線的兩條正線（way 605463606、658195694）過了崁頂約 130 m 結束，入出庫線從那裡向西北轉進機廠；廠房裡的 11 條股道（way 690355135 到 690377825）近端在東、遠端在西，長約 150 m。

新北市捷運局的資料寫三峽主機廠可停 33 列，線上只在兩端站（LB01、LB14）停車過夜。遊戲的機廠每股停一列，所以只鋪了 4 股，剛好放下真實時刻表留在中間站過夜的 4 列。

淡海機廠：真實時刻表晚上停 13 組裡的 9 組，另 4 組回紅樹林。遊戲鋪 9 股，股道從入出庫線兩側輪流分出（每個道岔 25 m），比三峽的鋪法短，才放得進真實機廠的範圍。

安坑機廠：真實時刻表晚上 7 組裡 6 組停雙城、1 組停十四張。遊戲的入出庫線不會折回頭，所以照不了真實那一圈：改成從雙城過去第二組渡線（way 1137758430／31）離開正線，向右轉約 110° 進機廠，停車線從真實停車股道的北端接著往北北西鋪（`RealLineDepotSite.ankeng`）；遠端那一點放在機廠北端同一緯度、往東約 60 m，鋪出來的方向才會和真實股道一樣。鋪 7 股（6 組加 1 股空著，真實的機廠放得下全部），股道和淡海一樣從入出庫線兩側輪流分出。遊戲的機廠站在真實停車股道中點約 200 m 外（機廠用地的西北半邊，梯形比真的長，北端超出用地約 20 m）。

文湖線的兩座機廠（決策 602，2026-11-05 的整包檔）：

- 木柵機廠（用地 way 71266521）：車庫裡 12 股約 195 m（way 1342641748 到 1342641759，間距 3.6 到 4.4 m），近端（西北）中點 (25.001307, 121.585648)、遠端（東南）中點 (25.000244, 121.587180)；另有 4 股約 70 m（1342641760 到 63）。遊戲的入出庫線經過真實北側入出庫線（way 307449196、194633991）的 4 個節點，在 (25.001270, 121.585081) 進咽喉（手放的，讓扇形落在用地內、離景美溪約 90 m），22 股裡 12 股排在車庫那一側。
- 內湖機廠（用地 way 499801370）：車庫裡 16 股約 148 m（way 1316259201 到 1316259216，間距 3.6 到 5.3 m），近端（東南）中點 (25.059395, 121.620393)、遠端（西北）中點 (25.060406, 121.619446)；另有 8 股約 70 m（1054511212 到 19）。遊戲的入出庫線經過真實入出庫線（way 127958010、198181448）的 6 個點（第 3 點是 127958010 一段的中點），在 (25.058581, 121.621212) 進咽喉，22 股裡 13 股排在車庫那一側。

遊戲一股停一列（真實時刻表晚上兩端各留 22 列），所以股比真實多、比真實短；取捨見決策 602。

俯視圖（決策 602）：把買下文湖線後兩座機廠附近的遊戲軌道傾印成 JSON，疊在 OSM 的車場上畫（`docs/art/real-yard-wenhu-2026-11-05/depots-before-after.png` 就是這樣畫的；`PLOT_WINDOW` 可以放大一塊看）：

```sh
pip install osmium matplotlib
WENHU_DEPOT_DUMP=$PWD/after.json swift test --skip-build --filter WenhuLineTests/testDumpTheDepotTrack
python3 -I tools/rail-depots/plot_depots.py taiwan.pbf after.png after.json
```

高雄輕軌機廠（`RealLineDepotSite.klrt`，決策 535「續」KLRT、決策 621）：OSM 的 workshop way 445644637，停車股道 way 501281474–501281479、1153379542–1153379546 與 1342616485；分岔點是南入出庫線 way 501281475 離開西側正線的 node，約 (22.605961, 120.325089)；北入出庫線 way 1561884685 約在分岔點北方 658 m 接回正線。決策 621 從 osmtoday 的 extract（2026-11-07）重量：真實車場是沿西側正線一條約 60 m 寬的帶，南群（分岔點北方約 87–295 m）離正線 10–57 m、北群（約 360–620 m）8–45 m，機廠站（輕軌機廠站）在兩群之間約 296 m。`yard` 改成南群兩端的中點 (22.607947, 120.325549) 到 (22.610101, 120.326153)，`strip: Strip(banks: 2)`：wye 照舊，股道沿線排在走行線和正線之間（`RealLineDepotStrip.swift`）。俯視圖：`KLRT_DEPOT_DUMP=klrt.json swift test --skip-build --filter KaohsiungLightRailDepotDumpTests`，再 `PLOT_SITES=klrt python3 -I tools/rail-depots/plot_depots.py taiwan.pbf out.png klrt.json`。

香港的兩座車廠（`RealLineDepotSite.wongChukHang`、`.siuHoWan`，決策 829）：`hk_depot_site.py` 讀 osmtoday.com 的香港整包檔（`asia/china/hong_kong.pbf`，約 44 MB；2026-11-17 下載的那一份 sha256 `8dd1ba8b948b55efd8ae48c2d0343d29c4659b5bc82dcf4992e3bc45447ec955`），約 10 秒：

```sh
curl -LO https://osmtoday.com/asia/china/hong_kong.pbf
python3 -I tools/rail-depots/hk_depot_site.py hong_kong.pbf
```

- 小蠔灣車廠（way 26321752）：在東涌綫欣澳與東涌之間、正線北側。車廠裡畫了 73 條 `service=yard` 的軌道，其中 39 條 250 m 以上；入出庫線在五個 node 離開正線，遊戲用中間那一個（node 2291194538，(22.303002, 113.976749)，way 219993904／219994031）。四條有棚的長停車線（way 453753728 到 453753731）近端中點 (22.306620, 113.980458)、遠端中點 (22.309116, 113.984772)，長 524 m，就是 `yard`。
- 黃竹坑車廠（way 454129803）：在黃竹坑站南邊的平台底下。OSM 只畫了建築外框（最遠的兩個角相距 351 m），沒有畫裡面的軌道；真實的入出庫線從站東邊高架上的第三條軌道（way 462266216、648423547）離開正線。遊戲的分岔點放在那條高架再往東約 130 m（(22.248350, 114.172200)），三角線才不會壓到黃竹坑站前後的道岔；`yard` 是站南邊到建築西南角。
- 將軍澳車廠（way 28279911，康城站就在裡面）：只印出來備查，遊戲沒有替康城支線的兩列車鋪車廠。

港鐵沒有公開車廠的軌道配置與可停列數（`tools/hk-map/README.md`「沒有的」），所以遊戲的股數是這條線的列車數，一股停一列（南港島綫 10、東涌綫 12），和台灣各機廠的算法一樣。

小蠔灣車廠在正線的北側，也就是遊戲第一條正線那一側。決策 829 之前，線中間的機廠只能從第二條正線分出去（機廠要在第二條正線那一側）；現在香港的線兩側都可以，三角線與前後兩組渡線照鏡像鋪。

桃園機場捷運兩座機廠的真實停車股道數（決策 829）：`tymc_yard_tracks.py` 讀台灣的整包檔，數 OSM 畫的停車股道裡 110 m 以上的（一列直達車約 102 m）：

```sh
python3 -I tools/rail-depots/tymc_yard_tracks.py taiwan.pbf
```

2026-11-17 的整包檔（sha256 `2eca488d858f7c5270ec7384cc4d728a6a72bf3a84b73340f98ffee31f275384`）：蘆竹 23 股（17 股約 119 m、6 股約 152 m，way 1576463688 到 1576463746 之間），青埔 15 股（228 m 以上，way 499824857 到 499824866 與 499831993 到 499832001）。桃園捷運公司沒有公開兩座機廠可停幾列。遊戲鋪幾股、為什麼不是照這兩個數，見決策 829。

福岡七隈線的橋本車輛基地（`RealLineDepotSite.hashimoto`，決策 898）：`fukuoka_depot_site.py` 讀 osmtoday.com 的九州整包檔（`asia/japan/kyushu.pbf`；2026-11-20 下載的那一份 sha256 `dbc73f8170eae8bdf8dafd1db57991927c8fd660d0aeb2c95062fbfc543bf5e1`）：

```sh
curl -LO https://osmtoday.com/asia/japan/kyushu.pbf
python3 -I tools/rail-depots/fukuoka_depot_site.py kyushu.pbf
```

- 車輛基地（way 965734835，橋本車両基地）在橋本站南邊。OSM 畫了 39 條停車股道，其中 21 條 132 m 以上（七隈線一列四節約 66 m）；最長的兩條是 way 168923179（713 m）與 168923190（654 m），南端在 (33.54695, 130.3222)。
- 真實的入出庫線（way 826154325、707246450、826154326，在隧道裡）在橋本站月台東邊約 90 m 離開正線、往南彎進基地。那裡在終點站自己的道岔範圍內，遊戲線中間機廠的三角線與前後兩組渡線（正線上 400 m）放不下；放得下的地方在站東邊約 515 m，已經過了室見川，走行線要從隧道爬回河西的地面基地，會從河床穿過去（試過：第一次買看不出來，賣掉再買回時 GameCore 以「軌道過水」拒絕，機廠就沒鋪回去）。所以遊戲的機廠接在**橋本站的線尾**（`beyond: "橋本"`，和淡海的崁頂、文湖的動物園同一種），往西北直直延伸，離真實的基地約 700 m；`junction` 與 `yard` 是遊戲自己的點，不是 OSM 的。
- 福岡市交通局沒有公開基地可停幾列。遊戲的股數是橋本站內放不下的列車數（23 組扣掉站內 4 組，19 股），一股停一列，和其他機廠的算法一樣。

俯視圖：`HASHIMOTO_DEPOT_DUMP=$PWD/hashimoto.json swift test --skip-build --filter HashimotoDepotDumpTests`，再 `PLOT_SITES=hashimoto python3 -I tools/rail-depots/plot_depots.py kyushu.pbf out.png hashimoto.json`。

熊本市電的大江車庫與上熊本車庫（`RealLineDepotSite.oe`、`kamiKumamoto`，決策 1041）：`kumamoto_tram_depot_site.py` 讀 osmtoday.com 的九州整包檔（2026-11-27 下載的那一份 sha256 `b44db297c59e46149ac3578f90dab7688c3665d1c500c544cf05928284d842c9`）：

```sh
curl -L -o kyushu.pbf https://osmtoday.com/asia/japan/kyushu.pbf
python3 -I tools/rail-depots/kumamoto_tram_depot_site.py kyushu.pbf
```

- 大江車庫（way 1086686019 到 1086686021）：在交通局前東邊約 100 m 從北側正線分出去，往北北東約 140 m。遊戲的三角線與兩組渡線要約 400 m 離站的直線，接點往東移 220 m（到味噌天神前之間的中點），引線接到真的場。
- 上熊本車庫（way 413212655 到 413212667）：真的在線的西側，40 m 外是 JR 的高架（way 190982786、530022189），端點過去的機廠引線會折回頭。遊戲的接點在上熊本站過去 100 m、方位 18°，場放東北側；引線壓過熊本電鐵的地面軌道（遊戲裡沒有）。
- 熊本市交通局沒有公開車庫可停幾列。股數是各線的組數，一股停一列（A 22、B 9），和其他機廠的算法一樣。俯視圖沒畫。

長崎電氣軌道的浦上車庫與螢茶屋車庫（`RealLineDepotSite.urakami`、`hotarujaya`，決策 1102）：`nagasaki_tram_depot_site.py` 讀同一份九州整包檔（2026-12-01 的 sha256 `029f3e91…c9c421`，`tools/fukuoka-map/nagasaki_tram_sources.json`）：

```sh
python3 -I tools/rail-depots/nagasaki_tram_depot_site.py kyushu.pbf
```

- 浦上車庫（way 253888925 到 253888941）：在線西側、浦上川之間，離線 30–60 m 南北向；引線在浦上車庫電停北 30、80 m 從西側正線分出。遊戲的三角線與兩組渡線要約 400 m 離站的直線，前後站距（岩屋橋 310 m、大橋 175 m）放不下，接點移到大橋—平和公園 465 m 裡、大橋南 160 m，引線往北約 430 m 到場；場的經度往西移到 129.8607（真的 129.8611–129.8618），引線才在線的西側（第一條正線那側），不橫過正線。
- 螢茶屋車庫：真的兩股在電停過去約 150 m 往東南東進車庫，OSM 沒有庫內的軌道。遊戲照上熊本的做法，接點在電停過去 100 m（方位 114°），場從 200 m 起。
- 長崎電氣軌道沒有公開車庫可停幾列。股數是各線晚上回庫的組數，一股停一列（1 的 14；3 照賣的順序是 6 組，3 單獨整條時是 10 組，給 10 股）。俯視圖沒畫。

鹿兒島市電的交通局車庫與谷山車庫（`RealLineDepotSite.kagoshimaKotsukyoku`、`taniyama`，決策 1119）：`kagoshima_tram_depot_site.py` 讀同一份九州整包檔（2026-12-02 的 sha256 `029f3e91…c9c421`，`tools/fukuoka-map/kagoshima_tram_sources.json`）：

```sh
python3 -I tools/rail-depots/kagoshima_tram_depot_site.py kyushu.pbf
```

- 交通局車庫（電車整備工場，way 341798440 到 341798454、732819623 到 732819639）：在神田（交通局前）電停東側，股道從電停旁往東南約 80 m；入庫線 way 708496495 在電停那裡（node 5682400835）從線上分出。遊戲的三角線與兩組渡線要約 400 m 離站的直線，前後站距（市立病院前 222 m、唐湊 292 m）放不下；接點移到中洲通—市立病院前 400 m 裡、中洲通南 130 m，兩組渡線用路面電車的 40 m 斜線（`crossoverRamp`，原本 100 m），整段 280 m 才放得下。引線從那裡在線的東側往南約 500 m 到場。線在接點和場之間往西彎，從接點看場在線的西邊，三角線會放到西側、引線橫過正線；所以這個車庫看「線經過場的地方」場在哪一側（`sidedAtTheYard`），在東側（第二條正線那側）。
- 谷山車庫：真的 1 系統的車從交通局車庫經郡元—中郡的連絡線出入，遊戲沒有那段。照螢茶屋的做法，接點在谷山過去 100 m（方位 243°），場從 200 m 起，是遊戲自己的。
- 鹿兒島市交通局沒有公開車庫可停幾列。股數是各線晚上回庫的組數，一股停一列（1 的 28；2 照賣的順序是 14 組，2 單獨整條時是 18 組，給 18 股）。俯視圖沒畫。

阪神本線的石屋川車庫（`RealLineDepotSite.ishiyagawa`，決策 1675）：`yard_ways.py` 讀 osmtoday.com 的京阪神整包檔（`asia/japan/kansai.pbf`，2026-12-20 下載，398,650,717 bytes，sha256 `094088a37b222c3a4fcb6ace8b35932c6b7f07e5417a93b4f83691a6c984d451`），列出一個範圍裡的鐵道 way：

```sh
curl -LO https://osmtoday.com/asia/japan/kansai.pbf
python3 -I tools/rail-depots/yard_ways.py kansai.pbf 34.7095 135.2425 34.7140 135.2510
```

- 石屋川車庫（用地 way 110025493「阪神電鉄 石屋川車庫」）：在石屋川（34.713424, 135.250003）與新在家（34.710650, 135.240715）之間，高架上（`bridge=yes`、`layer=1`），緊貼正線南側。留置線 13 股（way 1319830205 到 1319830217，1,435 mm，長 107 到 259 m），從約 (34.7109, 135.2438) 到 (34.7124, 135.2465)；兩條引線（way 444981986 長 296 m、444982102 長 280 m）在石屋川站西端接上正線。
- 遊戲的三角線與梯形場要離開正線才放得下：接點在石屋川西邊沿線約 250 m（34.712686, 135.247397），場與正線平行、在正線南邊約 95 m（真的場再往南 40 到 100 m），從 (34.711541, 135.246633) 到 (34.710726, 135.243971)。
- 阪神電氣鐵道沒有公開石屋川車庫可停幾列。遊戲鋪 8 股（真的 13 股以內）：6 股給晚上停在新在家到神戶三宮之間的 6 組，2 股給早上尖峰後回來的車；6 股、7 股、10 股的量測在決策 1675。俯視圖沒畫。

## 鋪在真實軌道上的機廠（決策 1694）

`extract_real_depot_tracks.py` 從 OpenStreetMap 整包檔讀一座機廠真實的軌道，印出遊戲照著鋪的表（`Sources/GamePresentation/RealLineDepotTraces.swift`）。要 pyosmium（`pip install osmium`，決策 93）。資料是 OpenStreetMap 的（© OpenStreetMap contributors，ODbL 1.0）。

```sh
curl -LO https://osmtoday.com/asia/taiwan.pbf
# 1. 一個範圍（南,西,北,東）裡的鐵道用地、每條鐵道 way（種類、高架／地面／隧道、長度、節點）、道岔。臺灣整包約 1 分鐘，一次可以給好幾個 --site。
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --site chaozhou=22.5150,120.5280,22.5560,120.5520 --out traces/
# 2. 從入出庫線離開正線的那個道岔（OSM node）起，建議哪幾股可以停車：每股尾端留 --need 公尺，兩兩至少隔 --apart 公尺。
python3 -I tools/rail-depots/extract_real_depot_tracks.py --suggest traces/chaozhou.json 7444071601 --count 12 --need 245 --apart 4.3
# 3. 印出 Swift 表：每一股從那個道岔沿真實軌道走到股尾的節點。
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/chaozhou.json \
    --berths chaozhou=7444071601:596563786,710709313,596563807,596563818,596563826,838283790,596563858,660882683,660882682,838281835,596563838,596563855 \
    > Sources/GamePresentation/RealLineDepotTraces.swift
# 4. 把遊戲鋪出來的軌道疊在真實軌道上看（先用測試把遊戲的軌道寫成 JSON）。
REAL_DEPOT_DUMP=game.json REAL_DEPOT_DUMP_SITE=chaozhou swift test --skip-build --filter RealDepotTrackDumpTests
python3 -I tools/rail-depots/plot_real_depot.py traces/chaozhou.json game.json chaozhou.png 22.5180,120.5220,22.5480,120.5400
```

- 路徑不折返：在道岔上只走得通的方向（進來與出去的夾角小於 90 度）。兩股的路徑到分岔的道岔為止共用節點，之後不共用，遊戲靠這個認出哪裡是道岔。
- `--need`：遊戲的機廠月台長（車數加一）乘 16 m，兩頭各留 16 m。12 輛是 240 m，給 245。
- `--apart`：GameCore 兩條軌道至少隔 4 m（離共用道岔 512 m 以內可以更近），兩列車也要隔 4 m 才不互相擋。真實的股距常常就是 3.6 到 4.4 m，所以不是每一股都能用，工具會隔股挑。建議的那一排是離道岔總路程最短的一排；`--berths` 可以自己指定。
- `plot_real_depot.py` 會印每個機廠月台的兩端與中點離最近的真實支線軌道幾公尺、離地面幾公尺。

潮州基地（`RealLineDepotSite.chaozhouOnRealTracks`）：臺灣整包檔 2026-12-20 下載，358,066,549 bytes，sha256 `72567ec424c361e137611df33c8898a6d747fe0e4bc8c61f6dfd410f421f0406`。

- 真的基地在潮州站西南 1.5 到 3 km，屏東線東側。OpenStreetMap 這一帶沒有 `landuse=railway` 的用地多邊形，位置只能從軌道讀。
- 入出庫線有兩條，都在高架上、都只接潮州站南端：way 795865250（1,315 m，從正線 way 227649755 的終點 node 7444071601，22.546478, 120.535752）與 way 596558644（1,435 m，從站內側線 way 520359979 的南端）。兩條在 22.5347 落到地面進場。基地沒有往南接回正線的軌道（範圍放大到 22.505 到 22.556 查過）。
- 遊戲鋪 way 795865250 這一條，12 股是上面 `--berths` 那 12 條 way（真實長 286 到 679 m，從道岔起路程 2.0 到 3.0 km）。另一條入出庫線沒鋪：兩條在高架上只隔 4 m。
- 鋪出來的 12 個月台離真實軌道 0.0 到 7.0 m，都在地面（離地 0.0 到 0.3 m）。

## 線端之後的機廠與引線朝向調查（決策 1700）

真實的正線過了終點站直接變成入出庫線的機廠（`RealLineDepotSite` 有 `beyond` 又有 `traced`），線尾與機廠都沿真實軌道鋪，列車不用折返。軌道表的起點要是正線上、終點站過去的一個節點，所以要把那段正線也讀進來：

```sh
# 安坑機廠：--also 把正線尾段的 way 當成場內軌道讀；--decked 把這座機廠標成隧道的支線軌道當成地面（場在平台底下）。
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --site ankeng=24.9290,121.4718,24.9607,121.5032 --out traces/
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/chaozhou.json traces/ankeng.json \
    --decked ankeng --also 724086716,1140796057 \
    --berths chaozhou=7444071601:596563786,710709313,596563807,596563818,596563826,838283790,596563858,660882683,660882682,838281835,596563838,596563855 \
    --berths ankeng=6790847320:1140796069,1140796072,1140796071,1140796078,1140796077,1140796076,1140796075
```

印出來的是 `RealLineDepotTraces.swift` 的前半（兩張軌道表）；檔尾手寫的 `extension RealLineDepotSite`（`chaozhouOnRealTracks`、`ankengOnRealTracks`）要留著。

- `--also WAY,WAY`：沒標 `service` 的 way（正線尾段、漏標的場內軌道）當成場內軌道，`--suggest` 與 `--swift` 都認。
- `--decked NAME`：這座機廠的支線軌道即使標 `tunnel` 也當地面。`tunnel=building_passage`（穿過廠房）不用加這個，一律是地面。先套 `--decked` 再套 `--also`，所以 `--also` 加進來的正線隧道還是隧道。
- 安坑機廠（`RealLineDepotSite.ankengOnRealTracks`，同一份臺灣整包檔）：兩條正線在 node 6790847327／6790847345 結束，之後是入出庫線，高架沿機廠西側往北、繞過北端進場，整段不折返。軌道表從 node 6790847320 起，7 股兩兩相隔 4.5 到 9 m，是手挑的（`--suggest` 要一整排同方向的股，這裡分兩組）。鋪出來 7 個月台離真實股道 0.0 m。

`survey_real_depot_leads.py` 讀同一份 JSON，回答「這座機廠能不能照真實鋪」：

```sh
python3 -I tools/rail-depots/survey_real_depot_leads.py traces/beitun.json --need 120 --railway subway
```

- 把相連的支線軌道歸成一群，印每一群的位置、軌道總長、至少 `--need` 公尺的股數、高架／地面／隧道各幾條。
- 印每一個接上正線的節點：正線是不是在那裡結束（`END`，就是線端之後的機廠）、朝哪個方位開才進得去。只有一個方位的機廠，另一頭來的車要折返。
- `--near 緯度,經度 --within 公尺` 只看附近的群；`--railway`、`--gauge` 只看某一種軌道（同一個範圍裡有高鐵與臺鐵、或地鐵與路面電車時）；`--json` 給程式讀。
- 從一個接點不折返到得了幾股，用抽取工具的 `--suggest`（或 `reach`／`berth` 兩個函式）數。

2026-12-20 用的整包檔（都從 osmtoday.com）：`taiwan.pbf` 見上；`kyushu.pbf` 356,822,243 bytes，sha256 `39242272f1f30bc7ae0d70cc503f991395d68bff0dae767646d861765c45cca5`；`kansai.pbf` 398,752,447 bytes，sha256 `d63cb6892379ca86c58cffe2f4f86378bd7a9e2cb9ebfee428c0ef471335e557`；`hong_kong.pbf`，sha256 `d5cc5b9cb2a0b9ce5d805acf9e078af92d229d25ada242ccca14070f4720655c`。46 座的結論在決策 1700 §4。

## 大寮、北屯、博多綜合車輛所（決策 1714）

同一份臺灣整包檔與九州整包檔（sha256 見上一節）。`RealLineDepotTraces.swift` 前半（六張軌道表）整份重產：

```sh
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --out traces/ \
    --site beitun=24.180,120.698,24.200,120.722 --site daliao=22.606,120.382,22.630,120.406 --site neihu=25.048,121.610,25.068,121.630
python3 -I tools/rail-depots/extract_real_depot_tracks.py kyushu.pbf --out traces/ --site hakataGeneral=33.500,130.420,33.545,130.455
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/chaozhou.json traces/ankeng.json traces/beitun.json traces/daliao.json traces/hakataGeneral.json \
    --decked ankeng --decked daliao --also 724086716,1140796057 \
    --berths chaozhou=7444071601:596563786,710709313,596563807,596563818,596563826,838283790,596563858,660882683,660882682,838281835,596563838,596563855 \
    --berths ankeng=6790847320:1140796069,1140796072,1140796071,1140796078,1140796077,1140796076,1140796075 \
    --berths beitun=4960911437:506315933,506315964,1595832860,506315961,1595832863,506315957,506315958,506315959,506315953,506315954,506315952,506315951,506315949,506315948,506315946,1595832878 \
    --berths daliao=1272674329:542835038,1316259188,1316259189,1316259190,1316259191,1316259193,1316259194,1316259196,1316259197,1316259198,1316259199,1316259200 \
    --berths hakataGeneral=267457957:111062779,111062764,111062760,111062774,111062784
```

檔尾手寫的兩個 `extension RealLineDepotSite`（潮州、安坑；大寮、北屯、博多）要接回去。

- 大寮機廠（用地 way 124981749）：兩條正線過大寮站在 node 1272674329／4575328166 結束，往東南進場。駐車廠 13 股（way 1316259188 到 1316259200，各 140 m）標 `tunnel=yes`、沒有 `layer`，和地面的股道直接相連，是有屋頂的駐車廠，所以加 `--decked daliao`。13 股裡第 5 與第 8 股離隔壁不到 4.3 m，不用；加上西側的 way 542835038（168 m）共 12 股。
- 北屯機廠：OpenStreetMap 這裡沒有 `landuse=railway` 的用地。北屯總站的月台就在入出庫線 way 506315968／506315967 上（正線的 way 在站南 30 m 的 node 4963787352／14493983310 結束），所以軌道表從月台北邊的 node 4960911437 起。駐車廠 20 股（各 136 m）四股一組，組內股距 3.6 到 4.4 m、組間約 6 m；`--suggest` 預設的一整排在 4.3 m 下只有 11 股，表裡是用 `--apart 4.0`（GameCore 的下限）挑的最多一組：駐車廠 15 股加南邊的留置線 way 506315933，共 16 股。
- 內湖機廠沒有做：從 node 3162283811 不折返、兩兩 4.0 m 以上最多 12 股（4.3 m 是 10 股），遊戲要 22；第一股分出的地方離線尾只有 380 m，高架線尾到地面的場差 9.25 m，限制坡度下也下不來（少掉那一股 11 股才鋪得出來，收購檢核「晚上沒有地方停」不讓買）。
- 博多綜合車輛所：真實的兩條引線在 node 267457957（下行線，way 549393292）與 node 1266176494（上行線，way 549393290）離開正線；上行線那一條跨過兩條正線，遊戲不鋪。軌道表從下行線的 node 267457957 起，5 股是 `--suggest … --count 5 --need 440 --apart 4.3` 建議的那一排。

怎麼數「最多幾股」：`--suggest` 只找同方向的一整排；跨排的最大組合用同一個檔裡的 `reach`、`berth`、`tail`、`beside` 四個函式兩兩比過再取最大的一組（候選各二十個上下，窮舉就夠）。

## 鳥飼、高雄南北機廠，臺東、花蓮、新大阪留置線（決策 1730）

同一份臺灣、九州、京阪神整包檔（sha256 見上兩節）。`RealLineDepotTraces.swift` 前半（九張軌道表）整份重產：

```sh
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --out traces/ \
    --site kaohsiungNorth=22.760,120.295,22.782,120.315 --site kaohsiungSouth=22.568,120.322,22.592,120.342 \
    --site taitung=22.790,121.110,22.815,121.135 --site hualien=23.990,121.595,24.012,121.615
python3 -I tools/rail-depots/extract_real_depot_tracks.py kansai.pbf --out traces/ \
    --site torikai=34.765,135.555,34.790,135.590 --site shinOsakaSidings=34.720,135.465,34.740,135.502
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/chaozhou.json traces/ankeng.json traces/beitun.json traces/daliao.json \
    traces/hakataGeneral.json traces/kaohsiungNorth.json traces/kaohsiungSouth.json traces/torikai.json \
    --decked ankeng --decked daliao --decked kaohsiungNorth --also 724086716,1140796057 \
    --berths chaozhou=7444071601:596563786,710709313,596563807,596563818,596563826,838283790,596563858,660882683,660882682,838281835,596563838,596563855 \
    --berths ankeng=6790847320:1140796069,1140796072,1140796071,1140796078,1140796077,1140796076,1140796075 \
    --berths beitun=4960911437:506315933,506315964,1595832860,506315961,1595832863,506315957,506315958,506315959,506315953,506315954,506315952,506315951,506315949,506315948,506315946,1595832878 \
    --berths daliao=1272674329:542835038,1316259188,1316259189,1316259190,1316259191,1316259193,1316259194,1316259196,1316259197,1316259198,1316259199,1316259200 \
    --berths hakataGeneral=267457957:111062779,111062764,111062760,111062774,111062784 \
    --berths kaohsiungNorth=4911919063:500029918,500030627,500030628,1316259176,1316259177,1316259178,1316259179,1316259180,1316259181,1316259182,1316259183,1316259184 \
    --berths kaohsiungSouth=254984227:500005865,1316259219,1316259220,1316259221,1316259222,1316259223,1316259224,1316259225,1316259226,1316259227,1316259228,1316259230,1316259231 \
    --berths torikai=6225469650:665118885,665119013,665119020,665119029,665119051,665119093,665119129
```

檔尾手寫的**三個** `extension RealLineDepotSite`（潮州、安坑；大寮、北屯、博多；鳥飼、高雄南、高雄北）要接回去。

- 鳥飼車輛基地：引線從東海道新幹線西北那條正線（way 490624935）的 node 6225469650 分出。真實股道是彎的，遊戲把彎不到 1 m 的股拉直鋪，所以 4.0 到 4.5 m 的兩股鋪出來會比兩列車能靠的還近；表裡的 7 股兩兩 5.0 m 以上。
- 高雄捷運南機廠：引線在小港北邊的隧道裡（node 254984227）從紅線第一條正線那一側分出，803 m 一直線斜斜離開正線、中間沒有節點（遊戲照這段直線每 60 m 補一點）。駐車廠的 way 1316259229 離隔壁太近，不用。
- 高雄捷運北機廠：駐車廠 9 股（way 1316259176 到 1316259184）標 `tunnel`，是有屋頂的駐車廠，加 `--decked kaohsiungNorth`。way 500029392 自己的直段只有 86 m，不用。
- 臺東機務分段：從北咽喉不折返到得了、4.0 m 以上最多 6 股（遊戲要 12）；沒進遊戲。
- 花蓮機務段：最多 8 股（遊戲要 16，14 輛各 272 m）；沒進遊戲。
- 新大阪引上線（way 1021548579 到 1021548582）：長 428 到 459 m，16 輛要 432 m 的只有 2 股（遊戲要 4）；沒進遊戲。

## 一股停多列：內湖、木柵、淡海，企救丘（決策 1740）

這個環境連不到 osmtoday.com 與 Overpass。臺灣三座改用 OSM 官方 API 的小範圍下載（`map` 一次最多 0.25 平方度、5 萬個節點，機廠一帶夠用），存成 `.osm`（XML，pyosmium 一樣讀）；九州用 download.openstreetmap.fr 的 `asia/japan/kyushu.osm.pbf`（356,877,544 bytes，2026-12-21）。

```sh
curl -o neihu.osm  'https://api.openstreetmap.org/api/0.6/map?bbox=121.61,25.048,121.63,25.068'   # 20,800,137 bytes, sha256 39eb3980…
curl -o muzha.osm  'https://api.openstreetmap.org/api/0.6/map?bbox=121.572,24.99,121.595,25.008'  # 8,049,087 bytes,  sha256 9e05c928…
curl -o danhai.osm 'https://api.openstreetmap.org/api/0.6/map?bbox=121.424,25.192,121.444,25.212' # 11,829,984 bytes, sha256 090a9e97…
for s in neihu=25.048,121.61,25.068,121.63 muzha=24.99,121.572,25.008,121.595 danhai=25.192,121.424,25.212,121.444; do
    python3 -I tools/rail-depots/extract_real_depot_tracks.py ${s%%=*}.osm --out traces/ --site $s
done
python3 -I tools/rail-depots/extract_real_depot_tracks.py kyushu.osm.pbf --out traces/ --site kikugaoka=33.81,130.868,33.83,130.89
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/danhai.json traces/muzha.json traces/neihu.json \
    --berths danhai=6359832296:690355138,690355139,1342597590 \
    --berths muzha=3125988494:1342641748,1342641750,1342641751,1342641753,1342641754,1342641756,1342641757,1342641759 \
    --berths neihu=3162283811:499749923,1316259201,1316259203,1316259205,1316259206,1316259207,1316259209,1316259210,1316259212,1316259213,1316259215
```

輸出是 `RealLineDepotTracesTandem.swift` 前半；檔尾手寫的 `extension RealLineDepotSite`（內湖、木柵、淡海）要接回去。這三座與北屯設 `tandem: true`：一股停多列（決策 1725）。怎麼數一股放幾列：

- 股道只算真實軌道**筆直**（離直線 1 cm 內）、離其他每一股 4.0 m 以上的那段，從那段起點往前 4 m 放節點、到車擋前 4 m；起點還要在這股最後一個道岔後 30 m 以上，旁邊 6 m 內的鄰股在那裡也已經是直線。一股放 n 列要（n − 1）×（車長＋32 m）＋車長（GameCore `GameWorld.stablingSlots`）。
- 內湖：停車棚 16 股（way 1316259201 到 1316259216）在 OSM 上相隔 3.6 到 5.2 m（實地應是等距，OSM 畫得不準），4.0 m 以上最多 10 股；216 和 215 相隔 4.07 m，加進去收購檢核擋。10 股各 2 列＋棚外 499749923 一列 = 21（要 22）。
- 木柵：8 股長股各 3 列 = 24（要 22）。497970111 標在橋上（場是平的）、1342641760 到 1342641763 太短或和鄰股疊在一起，不用。
- 淡海：從崁頂不折返到得了、4.0 m 以上的只有 3 股（690355138、690355139 各 4 列，1342597590 一列）= 9；棚下中間那幾股要在場內折返。
- 企救丘：到得了的 5 股（687710739、687710743、687710744 各 2 列，687710736、687710742 各 1 列）= 8，要 9；引線是穿過自己下方的螺旋。沒進遊戲。

## 一股停多列：臺東、花蓮；富合三角線坡度（決策 1767）

同決策 1740，改用 OSM 官方 API 的小範圍下載（2026-12-21）：

```sh
curl -o taitung.osm 'https://api.openstreetmap.org/api/0.6/map?bbox=121.110,22.790,121.135,22.815'  # 3,003,220 bytes,  sha256 923d66a8…c75564
curl -o hualien.osm 'https://api.openstreetmap.org/api/0.6/map?bbox=121.595,23.990,121.615,24.012'  # 14,351,520 bytes, sha256 877f9186…846b5
for s in taitung=22.790,121.110,22.815,121.135 hualien=23.990,121.595,24.012,121.615; do
    python3 -I tools/rail-depots/extract_real_depot_tracks.py ${s%%=*}.osm --out traces/ --site $s
done
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/taitung.json traces/hualien.json \
    --berths taitung=5695400084:598401938,598402040,598402068,598402072,966447380,966447381 \
    --berths hualien=3916782811:593232424,593232491,593232494,593232496,1352895850,1352895844,870561418,1352895840,1352895842,1352895843
```

輸出是 `RealLineDepotTracesEast.swift` 前半；檔尾手寫的 `extension RealLineDepotSite`（臺東、花蓮）要接回去。兩座都設 `tandem: true` 與 `throatTurnout: true`。

- 臺東機務分段：引線在臺東站北邊 240 m 的雙線上（node 5695400084）。6 股約 9 列（598401938 三列、598402040 兩列、其餘各一列），臺東線晚上要 10 列以上。還沒試：598402041（528 m，在場內從 598401938 分出）、598401962／598401963（站旁兩股，140 m 與 190 m）。
- 花蓮機務段：引線在花蓮站南邊 200 m 的雙線上（node 3916782811）。10 股約 15 列（5 長股各兩列、5 股各一列）。再加 1352895854、1352895845 或 1352895846 到 1352895849 任一股，鋪出來會和別股交叉而高差不到 8 公尺，收購被拒。
- 兩座的道岔都在站的咽喉：原本機廠道岔兩側要放的渡線，夾在站內待避線與第二條正線的坡道之間放不下，所以只放一個道岔、不放渡線（`RealLineDepotSite.throatTurnout`）。
- 富合（熊本綜合車輛所，決策 1082 的遊戲自己的場）：28‰ 的是三角線離開第二條正線的那一臂（13.8 m 降到 10.9 m、106 m），不是 1.4 km 的引線；三角線離場的月台中段 2.2 km，在稽核 800 m 之外。改成離月台中段 800 m 外的三角線照路線限坡（`RealLineDepotLayout.depotGradeReach`）。

## Phase 2g：三峽機廠；青埔、蘆竹與橋本引擎阻塞紀錄（決策 1777）

使用臺灣與九州整包檔（`taiwan.pbf` 329,297,018 bytes，sha256 `e9722f1fb49409660ac3c5e8deb9bf9d8d0d9308fbf1f6b16f4b3e36c09cc7bd`；`kyushu.pbf` 354,968,480 bytes，sha256 `b44db297c59e46149ac3578f90dab7688c3665d1c500c544cf05928284d842c9`）：

```sh
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --out traces/ \
    --site sanxia=24.9283,121.3791,24.9463,121.3971
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/sanxia.json \
    --berths sanxia=10596808385:1320105952,1320105951,1320105950,1320105949
```

輸出是 `RealLineDepotTracesSanying.swift` 前半；檔尾手寫 `extension RealLineDepotSite`（`sanxiaOnRealTracks`）。

- 三峽機廠（用地 way `619043484`）：南側高架引線 way `1320105943` 自 node `10596808385`（橫溪西北 438 m、龍埔東南 476 m）離開正線，平順降至地面進入主駐車棚 4 股筆直股道（ways `1320105952`、`1320105951`、`1320105950`、`1320105949`，股距 4.4–4.9 m，自有長 186–284 m）；4 個月台離真實軌道均 0.0 m、離地 0.0 m。`--suggest` 預設回傳的東南側 4 股維修線（ways `1320105962`–`1320105965`）因彎向正線分岔點後方（`run = -74.5 m < 20 m`）被 `placed` 拒絕，改取主駐車棚 4 股。因擬真規則單向西北引線清晨折返造成 36 班誤點與 6 列互等，留在開關後面（`onRealTracks`）。
- 青埔機廠、蘆竹機廠（`tymc:A`）：兩座真實高架引線皆於過站（領航／坑口）後立體下穿高架機場捷運正線（青埔 way `497402821` `layer=-1`、蘆竹 way `497336751` `layer=-1` 穿過 `layer=1` 正線），現行 `RealLineDepotLayout.Traced.placed` 拒絕跨正線引線，未納入。
- 橋本車輛基地（`fksubway:N`）：真實隧道引線（ways `826154325`、`707246450`、`826154326`，未標 `service`）接點位於橋本站 5 股終點道岔區內（0–118.5 m，站區道岔延伸至 180.1 m），且基地為折返式（switchback），不折返僅可達南端 4 股牽出線（滿足 4.0 m 股距僅 3 股 `168923190`/`168923184`/`168923179`，`tandem` 實測僅容 7 組，無法容納過夜 19 組），未納入。

## Phase 2h：日根野支所、西大寺檢車區；森之宮與浦上阻塞紀錄（決策 1784）

使用京阪神與九州整包檔（`kansai.pbf` 398,050,069 bytes，sha256 `15f7aa0f006bc34f81fc9d769268edd6331d7f9529bf5b63b1093be5651e7f98`；`kyushu.pbf` 354,968,480 bytes，sha256 `b44db297c59e46149ac3578f90dab7688c3665d1c500c544cf05928284d842c9`）：

```sh
python3 -I tools/rail-depots/extract_real_depot_tracks.py kansai.pbf --out traces/ \
    --site hineno=34.3765,135.3164,34.3945,135.3344 \
    --site saidaiji=34.6832,135.7770,34.7012,135.7950
python3 -I tools/rail-depots/extract_real_depot_tracks.py --swift traces/hineno.json traces/saidaiji.json \
    --berths hineno=1695506193:157351437,157351441,157351417,157351431,157351414,157351424,157351423,157351421,157351420,157351413,157351429,157351426,157351419,157351430,157351440,157351415,157351427,157351412 \
    --berths saidaiji=4452228786:296426159,296426165,296426162,296426152,618019975,618019970,618019974,296426146,296426167
```

輸出是 `RealLineDepotTracesKansaiPhase2h.swift` 前半；檔尾手寫 `extension RealLineDepotSite`（`hinenoOnRealTracks`、`saidaijiOnRealTracks`）。

- 日根野支所（`jrwest:R`，用地 way `360576809`）：西南側地面引線 ways `157339252`、`157339255` 自 node `1695506193`（日根野西南 233 m）離開正線，進入主駐車區 18 股滿足 ≥ 4.1 m 股距之真實駐車線（自有長 230–484 m）；18 個月台離真實軌道最大 0.01 m、離地 −1.33 至 +2.83 m、0 段超坡。因單向東北引線往和歌山折返造成簡易規則沒發 20 → 36 與擬真互等 1 → 7，留在開關後面（`onRealTracks`）。
- 西大寺檢車區（`kintetsu:A`，用地 way `161661566`）：引線 way `617981332` 自 node `4452228786`（大和西大寺東側 296 m）離開，進入 9 股滿足 ≥ 4.08 m 股距之真實駐車線（第 10 股 way `296426164` 離 way `296426162` 僅 3.98 m 被 GameCore 拒鋪）；9 個月台離真實軌道最大 0.80 m、離地 −1.66 至 +1.06 m、0 段新增超坡，保留 `stablesFor: "大阪難波"`。因實車長 8 節編組僅容 9 列（過夜需求 10 列）加單向引線致雙規則退步，留在開關後面（`onRealTracks`）。
- 森之宮支所（`jrwest:O`，用地 way `360576803`）：`RealLineRing.swift` 之 `ringOffer` 未支援 `traced`／`tandem`，且狹軌場內滿足 4.0 m 股距與實車長 8 節僅容 13–14 列（過夜需求 18 列），未納入。
- 浦上車庫（`nagasakitram:1`）：南引線 node `2597607619`（way `253888925`）距 `浦上車庫` 電停保護區僅 7.3 m（小於 `throatAt` 30 m 淨空），且單走南引線 `tandem` 僅容 13 列、北引線 node `2597607626`（way `253888939`）僅容 4 列（過夜需求 14 列），須待短淨空咽喉道岔與雙引線機廠支援，未納入。

## 潮州、宜蘭、蘇澳新重量：都還留在開關後（決策 1978）

2026-12-24，基於 `main` `1df07a95e`。每格是第二天體檢的「沒發／誤點／出庫誤點／尖峰空檔多幾分」，再加 51 小時內同時互等最多幾列。

| 機廠（一次開一座） | 簡易：`main` → 真實 | 擬真：`main` → 真實 |
| --- | --- | --- |
| 潮州基地 | 25／78／13／+18、4 列 → **82**／66／10／**+80**、**15 列** | 1／35／7／+21、3 列 → 1／29／6／+14、**4 列** |
| 宜蘭機務分段 | 2／12／7／+7、0 列 → 1／**20**／**8**／+7、0 列 | 0／14／5／+2、1 列 → **173 班全沒發**、**25 列** |
| 蘇澳新調車場 | 2／12／7／+7、0 列 → **4**／**29**／**14**／**+19**、**3 列** | 0／14／5／+2、1 列 → **2**／**17**／**7**／**+11**、**3 列** |

- 宜蘭、蘇澳新：真實道岔只接一條正線、旁邊沒有渡線（`throatTurnout`），空車會走上對向的軌，和班次迎頭。要先在道岔附近補渡線，再重量。
- 潮州：簡易規則第二天 15:01 起在枋寮端的單線互等，解不開。擬真規則只差互等多 1 列（一分鐘就解開）。
- 重量的指令：`DEPOT_RETURN_REPORT=1 DEPOT_RETURN_ONLY=line DEPOT_RETURN_LINE=tra:屏東線 DEPOT_RETURN_REAL_DEPOTS=1`（簡易規則再加 `DEPOT_RETURN_SIMPLE=1 DEPOT_RETURN_CONTROLLED=1`），跑 `DepotReturnReportTests/testARealLineByItsID`。宜蘭線這樣會兩座一起開；一次開一座要暫時改 `RealLineDepotSite.bought(with:onRealTracks:blockSections:)`。
- 和同一天量的 `main` 比，不要只看 `CheckupBudgets/`：那裡的上限比現況鬆，會放過退步。

## 熊本啟用；日根野、西大寺、鳥飼、川內留在開關後（決策 1990）

2026-12-24，基於 `main` `eab4563f1`，量法和上一節一樣。

| 機廠（一次開一座） | 簡易：`main` → 真實 | 擬真：`main` → 真實 |
| --- | --- | --- |
| **熊本綜合車輛所** | 1／9／6／+0、0 列 → 1／9／6／+0、0 列 | 0／2／1／+1、0 列 → 0／2／0／+1、0 列 |
| 川內留置線 | 1／9／6／+0、0 列 → **86**／6／4／**+19**、0 列 | 0／2／1／+1、0 列 → 0／**6**／**2**／+1、0 列 |
| 日根野支所 | 11／60／17／+16、0 列 → **23**／**85**／5／**+33**、0 列 | 1／31／12／+18、1 列 → 1／12／4／+17、**5 列** |
| 西大寺檢車區 | 3／89／0／+35、6 列 → **113**／**92**／**2**／**+62**、6 列 | 0／88／5／+5、2 列 → **270**／38／0／+3、**17 列** |
| 鳥飼車輛基地 | 不賣 | 0／1／1／+4、0 列 → **392**／**25**／1／+0、**11 列** |

- 熊本兩種規則都沒有退步，進 `boughtOnRealTracks`。決策 1794 把它和川內綁在一起量，所以那時沒開；川內單獨開就會退步，熊本不會。**同一條線有兩座時要分開量**。
- 川內、鳥飼：早上從場裡開出來的空車到站後沒有班次可接，停在正線月台擋住整條線。川內的報告互等是 0，因為鏈的盡頭是沒事做的車，不算互相等；要看沒發的班數。
- 日根野：引線只朝日根野站開口，往返和歌山的空車要多折返一次。
- 西大寺：真實用地只放得下 9 股，過夜要 10 列，第 10 列停在鶴橋的正線月台。
- 一次開一座：暫時讓 `boughtOnRealTracks` 多收一個環境變數點名的機廠，量完拿掉，不提交。用 release 建置（`-c release -Xswiftc -enable-testing`），一格 2 到 5 分鐘。

## 宜蘭、蘇澳新：道岔旁自動補一組渡線（決策 1991）

只有一條引線的真實機廠（`RealLineDepotSite.throatTurnout`），引擎會在道岔旁、引線開口的那一側補一組渡線：靠道岔的一端離道岔 30 公尺、在引線接的那條軌，另一端再往外 100 公尺、在另一條軌（`Sources/GamePresentation/RealLineDepotThroatCrossover.swift`）。不用逐座設定；最後才放，車站、待避線、坡道、別的渡線占了位置就不放。

| 機廠 | 補了嗎 |
| --- | --- |
| 宜蘭機務分段、蘇澳新調車場 | 有 |
| 花蓮、臺東、左營 | 放不下，和以前一樣 |
| 十四張 | 有第二引線，不需要 |

- 效果：宜蘭單獨開、擬真規則從 173 班全沒發變成只差 1 班，51 小時沒有兩列車互擋。蘇澳新的車沒有用到這組渡線，15:02 的迎頭還在；兩座一起開仍整條停擺。
- 兩座仍在 `onRealTracks`、不在 `boughtOnRealTracks`：體檢還有項目比 `main` 差，剩下的原因在 `RunDepot.swift` 的派車（要先折返的近機廠永遠排在直達的遠機廠後面），數字見 `docs/decisions/1991.md`。
- 新增一座 `throatTurnout` 機廠後，跑 `RealLineDepotThroatCrossoverTests`：它會列出哪幾座有渡線，多一座就要量過再改名單。

## 檢修庫套件蓋在真實股道上（決策 1820）

`depot_kit_sites.py` 離線算出 2 股／4 股檢修庫（`Map3DRealDepotKit`）在真實機廠的位置，寫成 `Sources/GamePresentation/RealDepotKitPlacements.swift`。股道讀遊戲自己的表（`RealLineDepotTraces.swift`），機廠範圍與沒鋪進遊戲的真實股道讀 `extract_real_depot_tracks.py` 的 JSON。真實座標不動，只移庫。

臺灣整包檔 2026-12-22 下載，360,747,780 bytes，sha256 `5b7de8ba980cc4ad6b30c69cea8b44738ceff0c812f70ff4ffee7fd11561421c`：

```sh
python3 -I tools/rail-depots/extract_real_depot_tracks.py taiwan.pbf --out traces/ \
    --site daliao=22.6100,120.3880,22.6230,120.4030 --site beitun=24.1840,120.7060,24.1930,120.7160 \
    --site kaohsiungSouth=22.5740,120.3240,22.5900,120.3400
# 這兩座沒有 landuse=railway 的外框，改用圍籬與圍牆的 way（要 pyosmium，約 15 秒）。
python3 -I tools/rail-depots/depot_kit_sites.py --add-ring taiwan.pbf traces/beitun.json 343357875
python3 -I tools/rail-depots/depot_kit_sites.py --add-ring taiwan.pbf traces/kaohsiungSouth.json 90424340
# 試擺、印每一組放不下的原因、寫 Swift 表（約 3 秒）。
python3 -I tools/rail-depots/depot_kit_sites.py traces/daliao.json traces/beitun.json traces/kaohsiungSouth.json \
    --swift Sources/GamePresentation/RealDepotKitPlacements.swift
```

- 規則：同一束股道方位差 2.5° 以內；先試 4 股再試 2 股；庫的全長每 1 m 量一次，每股離槽位（股距 5.2 m）0.40 m 以內（遊戲容許 0.41 m，留 1 cm 給座標取整）；遊戲鋪的其他股道離庫外框 1.84 m 以上；四角在機廠範圍內；庫不重疊；遊戲鋪成隧道的股道不放。
- 庫的一端離最近的股尾 1 m；股道在那裡偏太多時，沿股道往回滑，最多 35 m（真實股道不完全平行，大寮往回滑 31 m 才放得下）。
- 高雄南機廠的圍牆（way 90424340）在大門那一側沒有接起來，285 m 的缺口用直線連。
- 遊戲沒鋪的真實股道（離隔壁不到 4 m，軌道表本來就不用）不擋，但會列出離牆幾公尺；`--every-track` 讓它們也擋，三座就只剩高雄南的 2 座。

`depot_kit_check.py` 檢查庫本身：每個三角形對每股 4.4 m × 6.2 m 的淨空方框做分離軸測試，再量庫內最低的樑，印出哪些系統的機廠能用。不給參數就檢查遊戲裡的網格，也可以給 GLB：

```sh
python3 -I tools/rail-depots/depot_kit_check.py
python3 -I tools/rail-depots/depot_kit_check.py DIR/depot-shed-2track.glb DIR/depot-shed-4track.glb
python3 -B -m unittest discover -s tools/rail-depots   # 兩支工具的測試，含故意做錯的
```

## 高鐵、高雄捷運、高雄輕軌、環狀線七座重量：都還留在開關後（決策 1985）

> 2027-01-01：高鐵三座已由決策 2548 預設啟用，見檔尾；下面是當時的數字。其餘四座不變。

2026-12-25，基於 `main` `ccc3d3b94`。每格是第二天體檢的「沒發／誤點／出庫誤點／尖峰空檔多幾分」，再加 51 小時內同時互等最多幾列。高鐵只在擬真規則販售。

| 換成真實股道的 | 簡易：`main` → 真實 | 擬真：`main` → 真實 |
| --- | --- | --- |
| 高鐵左營＋燕巢 | 不販售 | 0／32／2／+11、2 列 → 0／30／2／+11、**3 列** |
| 高鐵烏日 | 不販售 | 0／32／2／+11、2 列 → 0／31／1／+11、**3 列** |
| 高鐵三座 | 不販售 | 0／32／2／+11、2 列 → 0／23／1／+2、**3 列** |
| 高雄捷運南機廠 | 0／0／0／+0、4 列 → **11**／**39**／**1**／**+43**、**6 列** | 0／0／0／+0、4 列 → 0／**6**／0／**+6**、4 列 |
| 高雄捷運北機廠 | 0／0／0／+0、4 列 → 0／**5**／0／**+2**、**6 列** | 0／0／0／+0、4 列 → 0／**4**／0／**+1**、4 列 |
| 高雄捷運南＋北 | 0／0／0／+0、4 列 → 0／**8**／**1**／**+2**、4 列 | 0／0／0／+0、4 列 → **9**／**37**／**2**／**+24**、4 列 |
| 高雄輕軌機廠 | 0／0／0／+0、0 列 → **158**／**9**／0／**+38**、**8 列** | 0／0／0／+0、0 列 → **84**／**39**／0／+0、**19 列** |
| 十四張機廠 | 0／16／3／+4、2 列 → **297**／**22**／2／+0、0 列 | 0／21／6／+4、3 列 → **11**／**82**／0／+0、**14 列** |

- 左營不能單獨開：21 股加左營站停不下 30 列，收購被拒後會**不出聲地**退回遊戲原本的場，跑出來和 `main` 逐位元相同。量測時要核對機廠的股數與座標，只看「沒有退步」會誤判。
- 燕巢可以單獨開，但 51 小時沒有一列車進出。
- 要一次只開一座，暫時讓 `boughtOnRealTracks` 依環境變數過濾。燕巢在 `all` 裡沒有對應的場；決策 2548 起，名單裡有它就會鋪。
- 「互等最多」只算互相等成一圈的。十四張簡易是一列空車停著不動、全線排隊等它，不成圈，所以是 0；要和「沒發」一起看。
- 用 `DEPOT_RETURN_WATCH` 看整條線的每一列時，直接用 `xcrun xctest` 執行測試包。經過 `swift test` 轉送，太長的中文輸出會整段不見，看起來像那裡沒有車。
- 根因與下一步在決策 1985。

## 高鐵烏日、燕巢、左營三座預設啟用（決策 2548）

2027-01-01，基於 `main` `f348edc30`，擬真規則，第二天，202 班。

| 高鐵機廠 | 沒發 | 誤點 | 最晚 | 出庫誤點 | 南港尖峰空檔 | 互等最多 | 空車公里 |
| --- | --: | --: | --: | --: | --: | --: | --: |
| 遊戲原本的場 | 0 | 23 | 11.7 分 | 1／46 | +3.7 分 | 0 列 | 813 |
| 真實三座 | 0 | 21 | 11.7 分 | 0／48 | +3.7 分 | 0 列 | 1,593 |

- 三座要一起開。只開左營會被拒，再不出聲地退回原本的場（決策 1985）；核對股數是不是 10／6／21。
- **關掉行車管制就不成立**：最近的機廠滿了，車不會改去別座，左營滿了以後燕巢只用 1 股，末班車在站外等到清晨。高鐵示範關著行車管制，所以示範仍用原本的場（`HighSpeedDemo.bought` 的 `realDepots`）。
- 左營機廠的股道離臺鐵最近 188 m。高鐵正線在左營站旁離臺鐵 10.1 m，和機廠無關，前後一樣。
- Android 的座標表在 `RealLineDepotTracesTHSREngine.kt`；改 Swift 的表要一起改。
