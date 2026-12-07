# `tools/jp-gsi` — 国土地理院最適化ベクトルタイル快速校正與測繪工具

本目錄提供純 Python 3 標準函式庫（零第三方套件依賴）的離線開發／校正／測繪工具，透過 HTTP Range 直接讀取日本國土地理院公開的 **最適化ベクトルタイル**（`optimal_bvmap-v1.pmtiles`，PMTiles v3 + MVT v2.1），供日本地圖（九州／福岡地圖包等）的地標測繪、建物對位、鐵道高架／橋梁／隧道核對與實測路寬比對使用。

> **App 執行期隔離**：本目錄僅為離線開發／校正工具，絕不接入 iOS App 執行期，App 也不會直連試驗公開 URL。

## 資料來源與授權

- 資料來源：`https://cyberjapandata.gsi.go.jp/xyz/optimal_bvmap-v1/optimal_bvmap-v1.pmtiles`
- 出典表記：**国土地理院最適化ベクトルタイル**（依「国土地理院コンテンツ利用規約」利用）

## 主要功能

### 1. 區域查詢與俯視校正圖（`query`）

透過 Hilbert curve `zxy_to_tileid` 只下載 127 B Header、Root Directory、目標 Leaf Directory 與涵蓋查詢範圍的 `z=16` 圖磚，搭配 `--cache DIR` 將 `header.bin`、`root_dir.bin`、`leaf_*.bin` 與 `z16_x_y.mvt` 快取至本機；二次查詢全離線完成（單磚 < 0.05 秒）。

```bash
python3 -I tools/jp-gsi/optbv_query.py query \
    --lat 33.5900 --lon 130.4204 --radius 220 \
    --layers BldA,RailCL,RailTrCL,RdCL,RdEdg \
    --cache /tmp/optbv-cache \
    --out /tmp/hakata.json \
    --svg /tmp/hakata.svg
```

支援解讀的關鍵圖層與語意欄位：
- `BldA`：`vt_code`（`3101` 普通建物、`3102` 堅ろう建物、`3111`/`3112` 無壁舎＝車站雨棚）、`vt_lvorder`
- `RailCL`：`vt_railstate`（`通常部`／`橋・高架`／`トンネル`／`地下`／`雪覆い`）、`vt_sngldbl`、`vt_rtcode`、`vt_lvorder`
- `RailTrCL`：個別股道中心線（`vt_code` 區分一般軌 `2801–2805`／新幹線 `2841–2845`／橋／隧道）
- `RdCL`：`vt_width`（公分 cm 自動換算 `width_m` 公尺）、`vt_rnkwidth`、`vt_rdctg`、`vt_lvorder`、橋梁 `2703/2713/2723/2733`、隧道 `2704/2714/2724/2734`
- `RdEdg`（道路真實邊緣線）、`RdCompt`（`2411` 中央分隔島、`2401` 隧道內道）、`StrctArea`、`StrctLine`、`WA`/`WL`、`Cntr`、`Anno`

### 2. 地圖包鐵道結構與軌跡核對（`audit-rail`）

抽樣比對地圖包 `track_lines.geojson` 與 `rail_structures.json` 對照官方 `RailCL`，自動列出高架／橋梁／隧道不一致候選與軌道偏移 `> 15 m` 候選：

```bash
python3 -I tools/jp-gsi/optbv_query.py audit-rail \
    --mappack RailwayGameApp/Resources/MapPacks/fukuoka \
    --line "fksubway|K,kyushushinkansen|NK" \
    --sample-step 80 \
    --cache /tmp/optbv-cache \
    --out /tmp/audit_rail.md
```

### 3. 地圖包道路等級與實測路寬比對（`audit-roads`）

直接讀取地圖包 `basemap.pmtiles`（含 `pack.json` 記錄的各縣分包 `fukuoka-*`）的 `z=14` `transportation` 圖層，對照 GSI `RdCL.vt_width`（公分實測寬度）與橋隧／層級：

```bash
python3 -I tools/jp-gsi/optbv_query.py audit-roads \
    --mappack RailwayGameApp/Resources/MapPacks/fukuoka \
    --hubs hakata,tenjin,nagasaki,kagoshima,kumamoto \
    --cache /tmp/optbv-cache \
    --out /tmp/audit_roads.md
```

### 4. 地圖包軌道中心線對齊校準（`snap_fukuoka_to_gsi.py`）

依路線類別濾取官方 `RailCL` 中心線（如路面電車 `vt_rtcode == "路面"`、JR 在來線 `vt_rtcode == "JR"`、預設排除 `側線` 並支援局部站場白名單 `include_sidings_near`），以圖磚精準裁剪＋跨磚接續＋方向相容 Viterbi 連續路徑投影，將暫存目錄中的 `shape`、站點座標與 `rail_structures.json` 對齊至 `RailCL` 中心線（保留站序、站距與單調 `d`），並於 JR／新幹線模式自動補齊距離與切線相容之漏標 `橋・高架` 橋梁（`recover_missing_bridges_for_line`），再搭配 `build_kyushu_shinkansen.py merge` 同步至地圖包：

```bash
python3 -I tools/jp-gsi/snap_fukuoka_to_gsi.py \
    --systems kumamoto-tram nagasaki-tram relay-kamome \
    --cache /tmp/optbv-cache --offline \
    --svg-dir /tmp/optbv-snap
```

## 與既有測繪／對位工具整合

- `tools/landmark-survey/survey.py --gsi-optbv [--optbv-cache DIR]`：可免 `--pbf` 單獨執行日本建築／車站測繪，或與 `--pbf` 並用疊加 GSI `BldA`（含 `3111/3112` 雨棚）、`RailTrCL` 股道與 `RdEdg` 路緣至 `survey.json`、`plan.svg` 與 `survey.md`。
- `tools/landmark-align/align.py --gsi-optbv [--optbv-cache DIR]`：針對日本地圖（如 `fukuoka`）可免 355 MB `kyushu.pbf`，直接以 GSI `BldA` 官方輪廓計算 `(dx, dy, turn, IoU)` 與疊圖，或與 `--pbf` 並用補齊空缺輪廓。

## 離線單元測試

```bash
python3 -I -m unittest discover -s tools/jp-gsi -p "test_*.py" -v
```
