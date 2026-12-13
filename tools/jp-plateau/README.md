# `tools/jp-plateau/`：拿 PLATEAU LOD1 輪廓校對日本地標

決策 1411。日本國土交通省 Project PLATEAU 給每棟建物一個 LOD1 盒子（輪廓往上推到量測高度）。盒子不是模型：**不拿來畫、不拿來當遠景**，只拿來當尺，量遊戲裡照照片與 OpenStreetMap 自己建的地標有沒有放歪、轉歪、做大做小。

只用 Python 標準函式庫。

## 用法

```sh
# 看一個地標底下與周圍有哪些 PLATEAU 建物（決定哪幾棟算它）
python3 -I -B tools/jp-plateau/audit_lod1_footprints.py inspect jp-mojiko-station --cache /tmp/plateau

# 量清單裡每一個，寫出 lod1_audit.tsv、.json、.md 與每個地標的疊圖
python3 -I -B tools/jp-plateau/audit_lod1_footprints.py audit --cache /tmp/plateau --out /tmp/plateau/out --pictures

# 第二次起不連網
python3 -I -B tools/jp-plateau/audit_lod1_footprints.py audit --cache /tmp/plateau --offline --out /tmp/plateau/out

# 測試（不連網）
python3 -I -B tools/jp-plateau/test_audit_lod1_footprints.py
```

`--cache` 放在儲存庫外面：PLATEAU 的檔案是下載來的資料，不進版控。

## 它怎麼拿資料

問 PLATEAU 的目錄（`https://api.plateau.reearth.io/datacatalog/citygml/<市町村碼>`）這個市最新年度有哪些建物檔。目錄一個三次網格（約 1 km 見方，JIS X 0410）給一個 CityGML 檔，並寫明格內最細到 LOD 幾。工具只抓地標所在與碰到的那幾格（2–75 MB 一格），**不下載整個市的壓縮檔**（1–2.5 GB）。和 `tools/fukuoka-map/plateau_buildings.py` 用的是同一個目錄。

地標的位置與尺寸讀它的登錄（`Sources/GamePresentation` 裡 `id: "<id>"` 那一段的 `latitude`、`longitude`、`size`、`sink`），模型讀它的網格檔（`Sources/Map3DMeshData`），和遊戲讀的是同一份。

## 它量什麼

| 欄 | 意思 |
| --- | --- |
| `mesh_max_lod` | 碰到的每一格，格內最細的 LOD。 |
| `plateau_buildings`、`plateau_lod2_buildings` | 算成這個地標的 PLATEAU 建物有幾棟、其中幾棟有 LOD2。有 LOD2 的不屬「只有 LOD1」那條規則，照樣量，分開看。 |
| `game_box_*`、`plateau_box_*`、`box_*_diff` | 兩邊各自朝東、朝北的外框，與差（公尺、百分比）。 |
| `middle_*` | PLATEAU 外框中心在模型外框中心的東、北幾公尺。 |
| `crown_to_plateau_middle_*` | PLATEAU 外框中心在模型最高那一成（屋脊、塔尖）中心的東、北幾公尺。屋簷、舞台、階梯做得比輪廓大或小時，屋脊仍該落在原處。 |
| `game_bearing`、`plateau_bearing`、`bearing_diff` | 各自最窄外接矩形的長邊方位（北起順時針，0–180°）與差。兩邊都夠長（長邊 ≥ 短邊 1.15 倍）才以 180° 為週期，否則 90°。 |
| `overlap`、`model_on_plateau`、`plateau_under_model` | 把模型的平面（近景模型每個三角形從上往下看）和 PLATEAU 輪廓都畫成 0.5 m 的格子：兩邊都有的格子 ÷ 任一邊有的格子；模型有多少落在輪廓上；輪廓有多少被模型蓋住。 |
| `best_move_*` | 模型往東、往北移多少（±20 m 內，到 0.5 m）重疊最多，與那時的重疊。 |
| `best_turn*` | 再讓模型繞自己的中心轉（±8°，到 0.25°）並移動，重疊最多的那一組。 |
| `plateau_measured_height`、`plateau_lod1_height`、`plateau_lod2_height` | `bldg:measuredHeight`（各棟最大）、LOD1 盒最高一棟的頂減底、LOD2 幾何最高一棟的頂減底。 |
| `game_height`、`game_top_over_plateau`、`height_diff_measured` | 模型高（`size` 的高減 `sink`）、模型落在輪廓上那部分的最高點、模型高減 `measuredHeight`。 |
| `others_reached_over` | 模型壓到的其他 PLATEAU 建物合計幾平方公尺（每棟 5 m² 起算）。 |
| `plateau_latitude`、`plateau_longitude` | PLATEAU 外框中心的經緯度。 |

疊圖（`--pictures`）：北朝上，一格一像素。藍是只有模型，紅是只有 PLATEAU 選中的輪廓，紫是兩邊都有，灰是其他 PLATEAU 建物，深藍是模型壓到其他建物。

## 判定

- `within limits`：外框差 ≤ 3%、中心差 ≤ 3 m、方位差 ≤ 3°，最佳重疊也不要求移動或轉。
- `boxes differ (...)，best overlap asks no move or turn`：外框數字超過門檻，但把模型移或轉並不會更貼。多半是兩邊涵蓋的東西不同（PLATEAU 把附屬屋、月台雨棚、石垣併進同一棟；模型多了屋簷、舞台、鳥居）。不用改位置，看疊圖確認。
- `beyond limits: ... best overlap asks a move／turn`：移 3 m 以上且重疊多 0.02 以上，或移 2 m 以上且重疊多 0.10 以上（兩個輪廓是同一個形狀、只是錯開）；轉 3° 以上且重疊再多 0.02 以上。**這一類才要動手**，而且要先看疊圖：模型比例和實物不同時，最佳重疊也會給出一個移動（清水寺就是，屋脊其實在正確位置）。
- `not comparable`：PLATEAU 的輪廓蓋不到模型的四分之一（量測年度比建物早，或模型大半是月台與高架）。
- `PLATEAU has no building here`：選不到建物。
- 判定後面的 `known:` 是清單裡寫下的已知原因，下次跑不用再查一次。

**高度不拿 LOD1 定案。** `measuredHeight` 是航空雷射量到的最高點：塔只量到塔基（福岡塔 5.1 m），樹、旗桿、屋頂設備也會算進去，基地有高低差時盒底取最低地面。高度對官方實高，這裡的數字只用來發現差很多的。

## 清單 `lod1_targets.json`

每個地標一項：

| 鍵 | 意思 |
| --- | --- |
| `id` | 遊戲登錄的 id。 |
| `town` | PLATEAU 的市町村碼（政令市用市碼，例如 `27100` 大阪市）。 |
| `ids` | 明指哪幾棟（`gml:id` 全名或開頭）。不寫就自動選：輪廓有一半以上（`under`，預設 0.5）在模型底下、且不小於 20 m²（`least`）的建物；一棟都沒有時，選模型中心所在的那一棟。 |
| `not` | 自動選時排除的 `gml:id` 開頭。 |
| `part`、`near` | 只量模型的一部分：`part` 是名字（結果的 id 變成 `id/part`），`near` 是公尺，只留三角形中心離選中輪廓這麼近的部分。大阪站的大屋頂、伏見稻荷的樓門（後面的鳥居不是建物）這樣量。 |
| `reach` | 找周圍建物的範圍，模型外框對角一半再加這麼多公尺（預設 30）。 |
| `known` | 已知而不必修的原因，接在判定後面。 |

## 新增一個日本地標時

1. 在清單加一項，跑 `inspect`，看選中的（`*`）是不是它。複合車站、PLATEAU 把一棟拆成好幾棟或把幾棟併成一棟時，用 `ids`、`not` 調。
2. 跑 `audit --pictures`，看判定與疊圖。
3. `beyond limits` 而疊圖確認是整個錯開的，改登錄的經緯度（照 `best_move_*`），再跑一次確認重疊上升、`others_reached_over` 沒有變多。
4. 比例不對、少了一段、多了一段的，是模型的事，交給工作室，不在這裡硬改。

## 出典與授權

PLATEAU 的資料依國土交通省的利用規約，與 CC BY 4.0 相容（<https://www.mlit.go.jp/plateau/site-policy/>）。出典：「3D都市モデル（Project PLATEAU）」（国土交通省）を加工して作成。這個工具只寫出量測數字，不把 PLATEAU 的幾何放進遊戲。
