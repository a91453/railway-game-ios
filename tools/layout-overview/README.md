# layout-overview

簡圖：玩家建築排在地塊上的樣子、小站的站房，用遊戲實際的網格畫，**有深度緩衝**（和遊戲的 Metal 畫面一樣逐像素比遠近）。
不是遊戲畫面：沒有遊戲的光影、陰影與貼圖，只是平塗加一個方向的明暗。

```sh
LAYOUT_OVERVIEW_DIR=/tmp/layouts swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py OUT.jpg 3 /tmp/layouts/school-0@200 /tmp/layouts/school-0@20 /tmp/layouts/school-0@110
```

`LayoutOverviewDumpTests` 只在設了 `LAYOUT_OVERVIEW_DIR` 時寫檔（國小、醫院每一款的地塊網格，與香港、台灣一般小站幾種擴建），
平常 CI 跑到它會跳過。`render.py` 的格子寫 `檔名@偏航[,俯角]`（俯角預設 40°）。地塊有墊層時照遊戲畫（墊層 0.1 m，上面的東西站在墊層上）。

地標站在遊戲地面上的樣子（決策 1162 後記）：`LANDMARK_GROUND_DIR=/tmp/ground swift test --skip-build --filter LayoutOverviewDumpTests/testWriteTaipeiLandmarksOnTheirGround`
寫出台北地標那條路每個有場坪或台基的地標，連同腳下與四周 25 m 的地面（`drawnGround` 的格點），`<名稱>-before.bin`（站在四角最低、沒有台基）與 `<名稱>-after.bin`（現在）。

地標周邊樹林（決策 1165）：`LANDMARK_GROVES_DIR=/tmp/groves swift test --skip-build --filter LayoutOverviewDumpTests/testWriteGrovesOnTheirGround`
寫出每座 `drapes` 的樹林和它的建築，連同四周 20 m 的地面，`<樹林 id>-before.bin`（只有建築）與 `<樹林 id>-after.bin`（加上照遊戲方式鋪的樹林）。

公園組景（決策 1171）：`PARK_GROUND_DIR=/tmp/parks PARK_GROUND_AT=<緯度>,<經度> swift test --skip-build --filter LayoutOverviewDumpTests/testWriteParksOnTheirGround`
寫出台灣地圖那個位置四周 600 m 每個 512 m 區塊的公園組景，連同四周 5 m 的地面，`park-<n>.bin`（離中心近的在前），並印出每個腳下地面的高低。

碼頭與遊艇港（決策 1172）：`SHORE_GROUND_DIR=/tmp/shore SHORE_GROUND_AT=<緯度>,<經度> swift test --skip-build --filter LayoutOverviewDumpTests/testWriteShoresOnTheirGround`
在台灣地圖那個位置 600 m 內最近的岸邊擺玩家的碼頭與遊艇港（正好跨在岸線上、與退岸 6 m），連同四周 12 m 的地面，`<wharf|marina>-<0|6>.bin`，並印出腳下地面的高低。

城市公共地塊的診所與活動中心（決策 1173）：`CIVIC_GROUND_DIR=/tmp/civic CIVIC_GROUND_AT=<緯度>,<經度> swift test --skip-build --filter LayoutOverviewDumpTests/testWriteCivicLotsOnTheirGround`
寫出台灣地圖那個位置所在 64 m 格子中央的一塊公共地塊，診所（`clinic.bin`）與活動中心（`hall.bin`）各一，連同四周 6 m 的地面，並印出腳下地面的高低。

第一批車站外觀（決策 1174）：`STATION_STUDY_GROUND_DIR=/tmp/studies STATION_STUDY_GROUND=tra-taichung,tra-nangang swift test --skip-build --filter LayoutOverviewDumpTests/testWriteStationStudiesOnTheirGround`
寫出每個站的外觀（鋪了真實路線、切開軌道之後），連同四周 40 m 的地面與還站著的底圖建物（灰色方塊；被外觀壓到的畫紅色），`<站>.bin`，並印出留下的比例、腳下地面的高低、壓到幾棟。

**為什麼要深度緩衝（2026-11-25）**：決策 963、967 的總覽圖是把整個三角形照中心的遠近排序後依序塗上（畫家演算法）。
大片的平面三角形（操場、屋頂）會整片蓋到鄰居上或被蓋住，畫出模型裡沒有的斜切三角：國小操場分成深淺兩塊綠、醫院和香港站房屋頂有細長斜條，
被當成模型破圖。遊戲用深度緩衝，沒有這些。新的總覽圖請用這個工具，不要再用排序畫法。
