# 終點站咽喉抽取工具（決策 1860）

從 OpenStreetMap（OSM）量出每個開賣終點站真正的樣子：幾條正線進站、月台有幾股、渡線在站外幾公尺、月台後面的尾軌多長、單線上哪裡可以待避。結果給填終點站咽喉表（決策 1835 的 `RealLineTerminalThroats*.swift`）的人用，遊戲不讀這個資料夾。

量和檢查只用 Python 3 標準函式庫；只有讀 `.pbf` 要 pyosmium（BSD 2-Clause，決策 93）。

| 檔案 | 做什麼 |
|---|---|
| `throat_sites.py` | 從遊戲自己的站點與線形產生輸入 `sites/<區>.json`，不手改 |
| `extract_throats.py` | 讀 `.pbf`（或預抽好的軌道），寫 `data/<區>.json` |
| `throat_contracts.py` | 檢查 `sites/`、`data/`、`approved.json` 和遊戲資料對得上 |
| `approved.json` | 人看過、同意的標記與理由 |
| `fixtures/taiwan_ways.json`、`fixtures/taiwan_answers.json` | 台灣 45 處的真實軌道與上次看過的答案，給離線測試用 |
| `test_*.py` | 合成車站、契約、台灣對答案三組測試 |

## 測試與檢查

不用網路，也不用 `.pbf`，全部幾秒鐘：

```sh
python3 -B -m unittest discover -s tools/station-throats
python3 -I tools/station-throats/throat_sites.py --repo . --out tools/station-throats/sites   # 跑完 git diff 應為空
python3 -I tools/station-throats/throat_contracts.py
```

- 改了地圖包的站點、線形或開賣路線，就重跑第二行，把 `sites/` 一起提交。
- `throat_contracts.py --whole-map` 另外檢查每個開賣終點站都在咽喉表或核可例外裡，不可兩邊都有。各區的表填完之前它一定是紅的，還不要放進 CI。

## 抽一區

Mac 和 Linux 都一樣。先裝 pyosmium、下載整包檔：

```sh
mkdir -p /tmp/st && python3 -m venv /tmp/st/venv && /tmp/st/venv/bin/pip install osmium
curl -fL -o /tmp/st/taiwan.pbf https://osmtoday.com/asia/taiwan.pbf
```

| 區（`sites/` 檔名） | 整包檔 | 大小 |
|---|---|---|
| `taiwan` | `https://osmtoday.com/asia/taiwan.pbf` | 361 MB |
| `hong_kong` | `https://osmtoday.com/asia/china/hong_kong.pbf` | 44 MB |
| `lapland`（羅瓦涅米） | `https://download.openstreetmap.fr/extracts/europe/finland/lapland-latest.osm.pbf` | 78 MB |
| `kansai`（京阪神，含米原） | `https://osmtoday.com/asia/japan/kansai.pbf` | 399 MB |
| `kyushu` | `https://osmtoday.com/asia/japan/kyushu.pbf`；新岩國在 `https://osmtoday.com/asia/japan/chugoku.pbf` | 357、265 MB |

`--osm-date` 填**資料本身的日期**，不是下載或執行的日期。問檔案裡最新的一筆：

```sh
/tmp/st/venv/bin/python -c 'import osmium, sys
print(max(o.timestamp for o in osmium.FileProcessor(sys.argv[1], osmium.osm.WAY | osmium.osm.RELATION)))' /tmp/st/taiwan.pbf
```

再抽，一區約一到兩分鐘：

```sh
mkdir -p tools/station-throats/data
/tmp/st/venv/bin/python tools/station-throats/extract_throats.py \
  --sites tools/station-throats/sites/taiwan.json --pbf /tmp/st/taiwan.pbf \
  --osm-date 2026-12-21 --out tools/station-throats/data/taiwan.json
python3 -I tools/station-throats/throat_contracts.py
```

- **用整包檔**，不要用裁過的：裁切框外的軌道會不見。
- 九州要兩個檔，先合成一個再抽：`osmium merge kyushu.pbf chugoku.pbf -o kyushu-chugoku.pbf`（要另裝 osmium-tool，macOS 是 `brew install osmium-tool`）。
- 只提交 JSON，**不提交 `.pbf`**。
- 沒有 pyosmium 時，`--pbf` 會說明怎麼裝就停下，不寫任何檔。
- 加一區：地圖包有 `metro_runs.json` 之後，在 `throat_sites.py` 的 `FOLDERS` 加一列。環狀線沒有終點站，會略過。

### 預抽的軌道

加 `--save-ways ways.json`，會把量到的那些軌道另存一份小檔。之後用 `--ways ways.json` 代替 `--pbf`，不用 pyosmium 也不用整包檔，輸出逐位元相同，來源仍寫原來那個 `.pbf`。`fixtures/taiwan_ways.json` 就是這樣來的。台灣換新的整包檔時：

```sh
/tmp/st/venv/bin/python tools/station-throats/extract_throats.py --sites tools/station-throats/sites/taiwan.json \
  --pbf /tmp/st/taiwan.pbf --osm-date <資料日期> --out /tmp/st/taiwan.json --save-ways tools/station-throats/fixtures/taiwan_ways.json
python3 -B tools/station-throats/test_taiwan_answers.py --write
```

`taiwan_answers.json` 的每一處變動都要看過、說得出原因才提交。它是「上次看過的答案」，不是真實配線圖。

## 輸出

座標是 `[經度, 緯度]`，長度是公尺。**`s`、`from`、`to` 是沿線距離**：站中心是 0，往路線方向為正，過了月台往外為負。**`offset`** 是面向路線方向時離軸線多遠，右邊為正。同一份輸入永遠寫出同樣的位元組。

檔頭有 `schema`（1）、`region`、`attribution`、`source`（檔名、大小、SHA-256、`osm_date`）。`stations` 每站一行：

| 欄位 | 意思 |
|---|---|
| `status` | `ok` 或 `not_in_osm` |
| `needs_manual_verify`、`flags` | 要不要人看、為什麼（下一節） |
| `approach_tracks`、`tracks_at_centre` | 進站正線數；站中心的股道數（正線加側線） |
| `turnback` | 下一站之前，兩條正線能不能互換：`both_ways`、`one_way`、`none` |
| `crossovers` | `form`（`single`、`scissors`）、`from`、`to`、`hand`、`between`（`main-main` 或 `other`）、`beyond_next_stop`、`ways` |
| `main_runs`、`standing_runs` | 正線數、股道數沿線的變化，`{from, to, tracks}` 連續排列 |
| `profile` | 每 25 公尺一刀，切到的每一股：`offset`、`role`、`way` |
| `switches` | 道岔與菱形；`tagged: false` 是只看得出分岔、OSM 沒有標籤 |
| `tails` | 月台外每一股的盡頭：`from_centre`、`past_platform`、`buffer`（有沒有車擋） |
| `cut_mains`、`suspects` | 斷掉的正線；疑似漏了標籤的渡線 |
| `envelope` | 真實軌道的折線，給「遊戲軌道離真實軌道 15 公尺內」用（`throat_contracts.off_real_tracks()`） |
| `radius_used_m`、`looked_m` | 採用多大的範圍、最遠看到哪裡 |
| `snap_m`、`bearing_deg` | 遊戲站點離軌道多遠；出站方位角 |

輸入帶 `from`、`to` 的是找待避：輸出改成 `runs`（全線股道數）和 `passing_places`（`from`、`to`、`length_m`、`tracks`、兩端座標 `ends`、`switches`、`open_end`）。`open_end: true` 是貼著查詢範圍頭尾的車站，不算途中的待避。

`past_platform` 目前等於 `from_centre`，因為遊戲沒有每站真實的月台長度；要扣掉時在輸入加 `platform_half_m`。

## 要人看的標記

工具看不懂就標出來，**不猜、不補**。`flags` 裡只要有一個不是 `untagged_junction`，`needs_manual_verify` 就是 `true`，`throat_contracts.py` 會一直紅到有人核可。

| 標記 | 意思 | 人要做什麼 |
|---|---|---|
| `no_track_at_station` | 站點 80 公尺內沒有正線 | 查站點座標；也可能是 OSM 把月台股標成側線 |
| `approach_N_expected_M` | 進站正線數和預期不同 | 看是資料缺、旁邊並排別條線，還是預期錯了 |
| `approach_count_varies` | 最遠 200 公尺內正線數不一致 | 多半有別條線匯入 |
| `gap_in_main_track` | 路線側有一刀切不到正線 | 資料斷線 |
| `main_track_cut_at_junction` | 正線走到道岔，只剩渡線接出去 | 直行那一段漏畫 |
| `double_approach_no_crossover` | 雙線進站，看到 1,600 公尺都沒有正線間的渡線 | 看原始資料：真的沒有，還是標成側線、站場線 |
| `crossover_cut_by_radius` | 渡線超出看的範圍 | 手動加大半徑 |
| `crossover_beyond_next_stop` | 渡線都在下一站之後 | 核可並寫下真實位置 |
| `suspect_untagged_crossover` | 有一段沒標籤，但樣子像渡線 | 看那條 way；工具不會當它是渡線 |
| `station_N_m_off_track` | 站點離採用的軌道超過 15 公尺 | 確認沒有抓到別條線 |
| `no_passing_place`、`passing_place_without_switch` | 找不到待避；或待避的一端沒有道岔 | 看原始資料 |
| `untagged_junction` | 有道岔沒有標籤 | 只記錄，不用看 |

看過之後寫進 `approved.json`：

```json
{"stations": {"<id>": {"flags": ["double_approach_no_crossover"], "why": "為什麼可以", "source": "照片、航照或配線圖", "by": "誰看的"}},
 "ends": [{"end": ["<線>", "<站>"], "why": "為什麼不填咽喉表"}],
 "ends_without_site": [["<線>", "<站>"]]}
```

- `flags` 要和現在的標記**完全相同**（排序、不含 `untagged_junction`）。資料更新、標記變了，舊的核可就自動失效。
- `ends_without_site` 是 `sites/` 的 `missing`：產生不了輸入的終點站。
- 查不到就讓它紅著，不要寫「應該是」。

## 知道的限制

- 所有位置都只有 OSM 一個來源。
- 並排的別條線離軸線 12 公尺內、又用道岔連在一起時會一起算（京都、神戶、大阪梅田），標 `approach_N_expected_M`。
- 路面電車的站距短、正線在路口交錯，標記會特別多。
- 遊戲的剪式渡線固定 56 公尺長、放在最外側道岔外 30 公尺，真實的常常更遠（左營在 605 公尺外）。15 公尺的檢查用在軌道走向，不要用在渡線中心。

## 授權

`fixtures/`、`data/` 來自 OpenStreetMap，© OpenStreetMap 貢獻者，[ODbL 1.0](https://opendatacommons.org/licenses/odbl/1-0/)。每個檔都帶 `attribution` 與 `source`。
