---
name: landmark-survey
description: 地標與自然景點建模前先「量」：做或改任何地標（城、廟、神社、車站以外的名建築、橋、塔）或自然景點（瀑布、峽谷、海岸、梯田）的 3D 模型之前先讀。先從 OpenStreetMap 量輪廓、分段、高度標籤、會取代哪些建物、附近不能清的名勝，從標高資料量地面落差，再補平面圖、立面圖、照片，每一格寫來源；交件前跑自動檢查（大小對實測、從上面看封頂、異色共面、地坪）。Use before building, rebuilding or porting a landmark or natural-spot model for the 3D map (castles, temples, shrines, towers, bridges, falls, gorges), when a brief for one is written, or when a landmark「比例不對」「太小」「蓋到旁邊」「浮在坡上」.
---

# 地標與自然景點：先量再建

模型的「像不像」照 [model-look](../model-look/SKILL.md)；這份管它之前的一步：**尺寸、位置、地面先從真實資料量好，每一格寫來源**，做的人與審的人才有同一把尺。憑印象估的長寬高，審查一輪只能退「比例不對」，下一輪又估一次。

做法借自 Pocket City（April Zhu 的等角小城 skill，作者 2026-11-26 上傳的 11/25 版）：抓 OSM 時不切到名建築、每個名建築先找平面圖與立面圖與照片、每個畫面上的事實都要有讀過的來源、示意的另外列、每一層都要封頂、從六個方向加俯視看。**它的授權是 PolyForm Noncommercial 1.0.0（只限非商業）**，所以只學做法，程式一行都沒搬：`tools/landmark-survey/` 是這個專案自己寫的。

工作室怎麼派單、去哪找平面圖與照片、研究紀錄怎麼寫、審查怎麼審，在私有素材庫 `a91453/railway-assets-private-2` 的 `docs/studio/skills/landmark-survey.md`。有權限的 session 先讀那份。

## 1. 先查舊版

新建模前先查作者舊版有沒有現成模型（私有素材庫 model-look §6 與 `docs/studio/README.md` 第 1 項）。有的話用第 2 步量出的長寬高去對舊版目錄的尺寸，挑最接近的那份起手；舊版只稱「舊版」。

## 2. 量（`tools/landmark-survey/survey.py`）

```sh
pip install osmium numpy        # 一次
python3 -I tools/landmark-survey/survey.py --pbf kyushu.pbf \
    --lat 33.8845 --lon 130.8741 --name 小倉城 --dem gsi --out work/kokura-castle
```

- OSM 讀整份 extract（osmtoday.com，九州 355 MB；CLAUDE.md 的規則，不問 Overpass），九州約 46 秒；切下來的那塊存成 `osm-slice.json`，之後 `--slice` 一秒重跑。
- `--osm way/<id>` 直接指定；不給就找名字含 `--name` 的，再不給就取點下的建物。
- `--dem gsi`：國土地理院標高タイル（雷射 5 m，沒有時 10 m）；`--dem terrarium`：AWS 的 Terrarium（台灣、其他地方，約 30 m）。出處文字寫在輸出裡，照抄進 README 與遊戲的資料來源。
- 輸出：`survey.json`（輪廓公尺座標、面積、最小外接矩形 L×W 與長邊方位、OSM 的高度／層數／屋頂／顏色標籤與來源、`building:part`、會被取代的建物、附近有名的、輪廓下地面最低最高）、`plan.svg`（俯視平面，含等高線與 10 m 比例尺）、`survey.md`（同一份的表，加「還要補」的空格）。

讀結果時注意：

- **OSM 的 `height` 常常不對或只是某一段**，層數換算的高度標「推估」。總高以立面圖、官方資料為準，OSM 只是起點（小倉城：OSM 18.8 m，史料的總高約 23–25 m，[範例](#5-範例小倉城)）。
- **輪廓常把相連的部分包在一起**（大天守＋小天守＋入口、本殿＋拜殿）。L×W 是整片的外框；要拆成幾個量體，看 `plan.svg` 的形狀、`building:part`，再對平面圖。
- **國土地理院的 5 m 標高把石垣、台基、堤防都算成地面**。輪廓下落差大（小倉城 8 m）多半是天守台：決定模型含不含台基，寫進 README；不含就由地圖的地面接住，含的話台基照坡分層（私有 model-look §6 搬舊版的第 2 件事）。
- **地圖的地面是 64 m 一格的斜面，比真實的地坪粗**：實景平坦的境內（太宰府天滿宮），地圖在本殿底下也可能斜 2.6 m。地標預設站在底下最低點，高的那側會被地面吃掉（153 本殿前的唐破風與欄杆被切掉）。平地上的建築在登記加 `plinth: <石材色>`（LANDMARK-PLINTH）：站在最高點、低的那側補台基；城的石垣從低處升起的才維持最低點。交件前在 `Map3DLandmarkPlinthTests` 的同一套量法量底下落差，超過 1 m 就決定加不加。
- **接進遊戲後在遊戲的地形上看**（決策 1162，作者 12-04「下次接入3d要看地形」：豐後森扇形車庫的轉車台坑、股道被地面蓋住）：`Map3DLandmarkGroundTests` 量每一個登記的地標「腳下地面最高處高過地板多少」，超過 0.5 m 就紅，要嘛加 `plinth` 站到最高點，要嘛寫進 `sunkByDesign` 說明為什麼（橋端、照決策 913 嵌進山坡的）。轉車台坑、股道、碎石這種只比地板高幾公分的東西最容易被吃掉；模型不要自帶裙腳（`sink`）讓地板落在中心點的地面，那樣高的一側還是在地下。
- **接進遊戲後疊 OSM 外框看對不對準**（決策 1175）：`tools/landmark-align/align.py` 用遊戲真正的擺法（登記的經緯度、轉角、地圖的座標換算）把模型俯視輪廓疊到 OSM 外框上，每個一張 2.5 px/m 的圖，算位移、轉角、重疊率與下坡側離地；命令與第一次結果在 `docs/art/landmark-osm-align-2026-12/README.md`。工具只標候選，每張疊圖要人看過才算（橋、雕像、遊樂設施在 OSM 沒有建物外框，標出來的多半是假警報）。
- 「會被取代的建物」是模型站到、遊戲要清掉的；「附近有名的」一個都不能被清掉或蓋到（OSM 的有名＝有 wikidata／wikipedia／文化財、historic、tourism 景點的面）。名建築沒標好時自己補看。

## 3. 補：平面圖、立面圖、照片

`survey.md` 的「還要補」每一格填值與來源：總高、各層高度、屋頂形式與屋脊方向、屋頂主色（俯視照或航照）、牆與重點色、認得出的三到五個特徵、照片（正面、另兩側、俯視）。寫不到來源的就寫「示意」，選樸素的做法；不憑記憶。照片與研究紀錄放私有素材庫，不進這個公開 repo。

自然景點（瀑布、峽谷、梯田）也是同一套：`--dem` 給地形，OSM 給水道、步道、觀景台；標高資料把瀑布、窄溪、石階抹平成斜坡是常態，要從照片補落差與寬度，標「示意」。

## 4. 交件前自動檢查（`tools/landmark-survey/landmark_check.py`，v2.1 強化門檻）

```sh
uv run --with numpy python -I tools/landmark-survey/landmark_check.py model.glb \
    --survey work/kokura-castle/survey.json --md model-check.md
```

查：離地 1 m 外框對實測 L×W（±5 %）、總高對有來源的高度（±5 %）、從正上方看沒有看到背面或圍起來的空洞（每一層封頂）、`--check-gamut building --max-custom-colors 0` 0 自訂色、異色共面與近共面（`port_check.py` 同一套）、退化面、三角形上限、沒有自帶地坪、地面落差。一項不過不送審；表照抄進送審的 REQUEST.md，審查就不用自己重量這些，專心看照片像不像。故意開著的天井給 `--allow-open <m²>`，碼頭這類真的要地坪的給 `--allow-ground-plate`，並在 README 寫原因。

高規地標進階必測項目（v2.1，2026-12-25）：
- **實照、公開尺寸、OSM 實測三方優先**：三方互相核對，優先於文字摘要與簡化底模。開工前以 OSM 輪廓、官方正射圖與多張晴天 CC 實照核實真實座標、朝向、屋頂重數與主色（素木或朱漆）；公開的城市 3D 底模平面準、屋頂常簡化偏矮，不能單獨拿來定高度。文字描述與三方衝突時改文字。
- **多照反算、疊照與盲測**：沒有圖說時以多張不同角度的實照聯合反算相機與關鍵高度，邊做邊把線框疊回實照；保留 1–2 張獨立實照不參與擬合，最後拿來盲測。門廊、匾額、雨庇、石燈籠的前後深度至少用兩張不同距離的斜角或側面照反算，不憑單張正面照；柱、墩、脊飾的粗細另外量，訂上下限。
- **高程**：日本優先用國土地理院 1 m 雷射 `dem1a_png`，沿石腳全周每 0.5 m 採樣，沒有 1 m 的地方以 `dem5a_png` 補。`survey.py --dem gsi` 只讀 5 m 與 10 m，1 m 圖磚用 `tools/map_pack_common/gsi_tiles.py` 取。台基底低於實測最低點 `> 1 m`；README 同時寫出地面低於與高於模型原點各多少。
- **園區切分與避讓**：明確區分園區內一體精雕之核心建物、境內參道／穿門步道與園區外鄰棟／公道／鐵軌／水域（原始與取整公分皆 `0` 侵佔）。門洞沿門軸全高每 5 cm 雙向打穿透射線驗貫通，並附封口反例；淨空另查落進範圍的頂點，防細桿漏網。
- **跨路鳥居與緊貼鄰棟**：跨鄰路的鳥居以笠木全長加道路半寬定尺，不只看兩柱的間距。離鄰棟 `< 0.5 m` 時，用遊戲的經緯度換算係數與當地真實緯度的係數各驗一次，兩次都要 `0` 侵佔。
- **六組共面與雙版轉檔**：`tools/hk-landmarks/coplanar_check.py` 對近／遠 GLB 各查原始、`--cm`、`tools/landmarks/glb_to_swift.py`（含 `--turn`、`--raise`）實際轉檔後解碼，6 組皆須 `overlap 0 / flush 0`；`tools/landmarks/` 與 `tools/train-models/` 兩版 `glb_to_swift.py` 皆通過語法檢查且解碼公分指紋一致。
- **單行程反例自測**：各案的反例自測必含具名殼體鎖定與逐殼實刪（真的刪三角形陣列再重新分殼）、局部驗色「留同色鄰居、單改目標構件」、`extras.glass` 以 `1`、`0`、`"true"`、`null` 冒充布林，且按 README 預設命令單一行程完整跑完 `0` 失敗。玻璃、glTF 預設值、出圖與 Blender 指令的規則見 [model-look §5](../model-look/SKILL.md)。

測試：`uv run --with numpy python -I tools/landmark-survey/test_landmark_survey.py`。

## 5. 範例：小倉城

私有素材庫 `game-art-previews/docs/art/jp-kokura-castle-2026-11/`（三縣景點 JP-CASTLES 派單前的第一步）：OSM 輪廓 55.3 × 27.9 m 其實是大天守加小天守與入口，主體 29.2 × 27.9 m；OSM 高度 18.8 m 比史料的總高少 4–6 m；國土地理院 5 m 標高在輪廓下落差 8.2 m，是天守台。三件事不量，都要到審查才會被退。

## 6. 對準：OSM 疊圖（作者 2026-12-05：「這樣接入地標才能對準」）

在 OpenStreetMap 上有輪廓的地標、車站外觀、建築，從派工到接回都拿同一張疊圖對準：

1. **派工單**附第 2 節量到的輪廓（這個模型的，和旁邊要避開的：舊站、名勝、鄰棟、軌道）。
2. **每一輪交件**附 `osm-overlay-check.jpg`：從正上方正交拍模型，2.5 px/m，模型軸向；紅線是這個模型的 OSM 輪廓，藍線是要避開的，黃框是派工尺寸。README 報外框和輪廓最大差幾公尺、離藍線最近幾公尺、有沒有壓到；沒對上輪廓或壓到藍線算主要問題。
3. **接回遊戲**用這張圖的那一組中心點與轉角，不另外估；PR 寫出用的中心、轉角，和在遊戲裡離藍線的東西實測幾公尺。和第 2 節在遊戲地形上的檢查是兩件事，都要。
4. **接回之後**用 `tools/landmark-align/align.py`（決策 1175）對遊戲實際的擺法再量一次：位移、轉角、重疊率，報告在 `docs/art/landmark-osm-align-2026-12/`。工具的轉角門檻是 5°，車站外觀另外對軌道方向看一次（臺中新站差 3°，是作者在遊戲裡看出來的）。
5. OSM 上沒有輪廓的（雕像、樹、自然景點的一部分）寫「OSM 無輪廓」，改附第 2 節量到的點位與周邊輪廓。
