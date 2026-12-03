# 新版火車為主 3D 場景分層規格、行動端效能護欄與建築小動畫系統研究（2026-12-03）

| 項目 | 內容 |
| --- | --- |
| 日期 | 2026-12-03 |
| 基準版本 | `origin/main` **`70a334a42`**（PR #3070 合併後） |
| 認領登記 | Issue #2878（分支 `gemini/map3d-train-first-tiering-perf-anim-spec`，Agent: Antigravity） |
| 變更範圍 | 僅新增本份研究文件；**不動任何程式碼、`GameCore`、存檔格式、`GoldenScenarios`、`SaveFixtures`、`ARCHITECTURE.md` 決策編號** |
| 對齊實讀檔案 | `RailwayGameApp/Views/Map3D/Map3DShaders.metal`、`Map3DMetalView.swift`、`Sources/GamePresentation/Map3DTurningParts.swift`、`Map3DQuality.swift`、`Map3DSunShadow.swift`、`FrameTimeBench.swift`、`Map3DMotionBudget.swift`、`Map3DSceneBudget.swift`、`Map3DFarDetail.swift`、`Map3DLook.swift`、`Map3DGlow.swift`、`Map3DSigns.swift`、`Map3DCrossingGate.swift`、`docs/research/FPS_DEVICE_2026-11-12.md`、`docs/research/ANDROID_PORT_STUDY_2026-11.md` |

---

## 0. 執行摘要與現況基準

### 0.1 核心轉向：從「城市建造為主」反轉為「鐵道列車為主」

傳統行動端城市建造 3D 遊戲將絕大多數幾何面數、貼圖解析度與動畫管線（常含上千組骨骼蒙皮 `.skel`/`.skin`）投入一般住宅／商業建築與地標，列車僅作為 300–1,000 面的背景陪襯；若直接套用該資源分配邏輯到鐵道經營遊戲，會造成兩大問題：

1. **視覺焦點稀釋**：滿畫面高飽和、高密度的城鎮建築會搶走列車與路網的閱讀優先權。
2. **行動端 GPU 爆預算**：實機量測（`docs/research/FPS_DEVICE_2026-11-12.md`）已顯示，大城遠景與 150 列車存檔在未嚴格控管前曾衝到 **564–892 萬三角形、1,035–1,515 Draw Calls、GPU 52 ms（24 fps）、記憶體 3.3 GB 瀕臨 OOM**。

本規格確立本專案新版原生 3D 地圖的三條設計主軸：

1. **三層反轉預算（第 1 章）**：把細緻面數、專屬材質反射、夜間保留亮度與高飽和色盤集中給 **Hero（列車與主力車站月台）** 與 **Midground（軌道、道碴、平交道、號誌、架空線、沿線小站）**；**Background（沿線城鎮建築與自然景觀）** 則壓低面數、共用 29 層材質陣列＋程序 AO、低飽和淡色化（`Map3DLook.city`），把舞台讓給鐵道主角。
2. **跨平台行動端效能護欄（第 2 章）**：延續已合併的 **PR #3070**（不透明管線無 `discard` 恢復 Early-Z ＋ 遠景簡化盒專屬 `map3dFarFragment`）與進行中的 **FP16／採樣最佳化**、**Draw Call 批次化**，定出同時適用於 **iOS Metal** 與未來 **Android Vulkan 1.1 / GLES 3.0–3.2**（對齊 `ANDROID_PORT_STUDY_2026-11.md`）的精簡 Shader、FP16 精度、跨 Chunk Instancing、ASTC 貼圖與熱度／省電分級規則。
3. **零骨骼剛體小動畫系統（第 3 章）**：以既有 `Map3DTurningParts`（決策 1110）與 `Map3DCrossingBooms`（決策 941）為骨幹，擴充 `.spin`、`.swing`、`.bob`、`.slide` 四種純剛體運動，燈光與動態看板 100% 復用 `Map3DGlow`／`Map3DSign`，不引入骨骼蒙皮；並綁定距離裁切、跨全城 Instancing（同型號 1 Draw Call）、`Map3DQuality`／熱度／Reduce Motion 連動與單幀硬上限。
4. **先效能、後加料的階段路線（第 4 章）**：小動畫系統必須排在 PR #3070（已完成）、FP16 與陰影分級（Phase 1）、Draw Call 跨 Chunk 批次化與 ASTC（Phase 2）完成並通過實機 `FrameTimeBench` 紅線驗收之後才落地。

### 0.2 現行程式碼基線盤點（`origin/main` `70a334a42`，VERIFIED by code reading）

| 面向 | 現況實作與確切常數 | 關鍵缺口／下一步 |
| --- | --- | --- |
| 不透明管線 Early-Z | **PR #3070 已修**：`map3dOpaqueFragment` 與 `map3dFarFragment` 零 `discard_fragment()`；僅有 opt-in `transparentGlass` 時才走 `map3dFragment` | 尚未開啟閉合網格背面剔除（目前 `setCullMode(.none)`）；chunk 尚未依 `nearestFirst` 由近到遠繪製 |
| Shader 精度與採樣 | `Map3DShaders.metal` 全為 `float`；近景 `max_anisotropy(8)`、遠景已降為 `4`；`map3dFinish` 無論亮暗皆執行兩次 `pow` | `claude/map3d-fp16-sampling` 已認領進行中（顏色／光照／霧／法線改 `half`、anisotropy→4） |
| 場景分塊與遠景 LOD | `Map3DScene.chunkSize = 512 m`；近景詳圖 `detailDistance = 1,600 m`；超近細節 `closeDistance = 450 m`；遠景 `Map3DBoxInstance`（88 B／盒，8–10 面）＋ `Map3DFarDetail` 18 級漸進剔除（2,000–12,000 m，預算 100 萬面） | `props`、`farBoxes`、`signs`、`signGlows` 仍為 **per-chunk Draw Call**，遠景可達 320–1,500+ DC |
| 三角形預算 | 靜態場景 `Map3DSceneBudget`：`.lower` 100 萬 / `.standard` 160 萬 / `.higher` 240 萬（硬上限 2×）；動態物件 `Map3DMotionBudget`：`.lower` 25 萬 / `.standard` 60 萬 / `.higher` 100 萬 | 動件尚未自 `Map3DMotionBudget` 單獨劃定次上限；部分實景建築近景立面仍偏重 |
| 貼圖與記憶體 | `Map3DSurfaces.png`（256×256 × 29 層 `.rgba8Unorm`，含 mipmap ≈ 10.1 MB）；`Map3DSigns.png`（2048×2048 `.rgba8Unorm`，5 mip ≈ 21.3 MB）；合計 ≈ 31.4 MB 未壓縮 | 尚未導入 ASTC（`.ktx2`），開啟 3D 時須在 CPU 解 PNG 並由 blit 即時建 mipmap |
| 陰影與抗鋸齒 | `Map3DQuality.samplesPerPixel`：Saving `1×`、其餘 `4×`；`Map3DSunShadow`：`depth16Unorm` 2048²（降級 1024²），重繪間隔 0.25 s（降級 1.0 s），範圍 220–1,800 m，固定 4-tap Castano 3×3 Tent PCF | 缺少 `2× MSAA` 中階檔位；缺少 `1-tap` 硬體雙線性陰影降級與依 `Map3DDeviceTier` 收斂陰影投影半徑 |
| 既有動件系統 | `Map3DTurningParts`（決策 1110）：純旋轉（`.vertical` / `.horizontal(facing:)`）＋ `carrier` 父子鏈、`nearReach = 600 m` / `farReach = 6,000 m`、`still: reduceMotion`；`Map3DCrossingBooms`（決策 941）：700 m 內依列車動態起降 | 僅支援連續旋轉，缺少 `.swing` / `.bob` / `.slide`、跨實例 `phaseOffset`、`Map3DQuality`／熱度分級與單幀動件上限 |

---

## 第 1 章：火車為主的三層 3D 資產與視覺預算

### 1.1 預算反轉：傳統「城市為主」對比本專案「火車為主」

以行動端 3D 城市建造遊戲的典型公開技術區間（城市建築為主角、鐵道為裝飾配角）對照本專案「火車與路網為主角、城市為舞臺背景」的資源配置：

| 資產類別 | 傳統「城市為主」行動端 3D 參考區間 | 本專案「火車為主」目標規格 | 資源配置反轉幅度 |
| --- | --- | --- | --- |
| **單節列車（近景 LOD0）** | 中位數 ~300–400 面（上限 ~1,600 面） | **頭車 2,500–5,500 面／中間車 1,500–3,500 面**（8 輛編組 ≤ 30,000 面） | **↑ 8×–14×**（視覺預算核心） |
| **主力車站建築＋月台** | 中位數 ~300–1,200 面（與一般商業建築同級） | **大型考據車站 3,000–8,000 面（近）／≤ 2,500 面（遠）**＋模組化月台雨棚 | **↑ 4×–8×** |
| **軌道／平交道／號誌** | 單段 ~100–430 面，僅基本條帶 | 道碴 0.6 m 枕木紋理＋實體鋼軌＋平交道動態桿（~240 面）＋多燈態號誌（~150–250 面） | **↑ 2×–3×**（強化鐵道敘事） |
| **一般城鎮建築（單棟）** | 中位數 **~1,080 面**、p90 **~4,230 面**、極值 ~17,000 面 | 程序近景 **10–120 面／棟**（單 chunk 合併靜態網格）；遠景 `Map3DBoxInstance` **8–10 面／盒** | **↓ 10×–100×**（大幅釋放 GPU） |
| **區域地標建築** | p90 ~9,900 面、極值 ~21,200 面 | 鐵道沿線重點地標 **1,500–5,000 面（近）／≤ 1,200 面（遠）**，非鐵道次要建築歸併一般樓群 | **↓ 2×–4×** |
| **街景車輛／小道具** | 車輛 ~100–440 面；建築附屬動件 ~200–1,330 面（大量骨骼蒙皮） | 機車 ~380 面（350 m 內）／汽車 ~110 面／行人 70 面；動件 **60–500 面純剛體零骨骼** | **↓ 2×–5×**（零蒙皮成本） |
| **主角：背景單體面數比** | 建築 : 列車 ≈ **3 : 1 ～ 10 : 1** | 列車單車 : 一般建築 ≈ **25 : 1 ～ 500 : 1** | **徹底反轉** |

### 1.2 三層資產硬規格與視覺階層表

```mermaid
flowchart LR
    H["Tier 1: Hero 主角層<br/>列車車頭/車廂・主力車站月台<br/>滿飽和・專屬金屬玻璃反射・夜間保亮"]
    M["Tier 2: Midground 中景鐵道層<br/>軌道道碴・架空電桿・平交道・號誌・沿線小站<br/>功能色保留・近距 450-700m 精細化"]
    B["Tier 3: Background 背景舞台層<br/>沿線城鎮建築・樹林自然景觀<br/>低面數・共用調色盤+AO・低飽和退後"]
    H --> M --> B
```

#### Tier 1：Hero（視覺主角 — 列車車頭／車廂、主力車站月台）

| 項目 | 近景（LOD0）預算 | 遠景（LOD1）預算 | 極遠替身（LOD2） | LOD 切換距離（基準 `reach = 1.0`） | 材質、色彩與陰影規則 |
| --- | --- | --- | --- | --- | --- |
| **動力頭車／先頭車**（如高鐵、自強、普悠瑪、輕軌頭車） | **2,500–5,500 面**<br/>（測試硬上限 `Map3DModelPack.Model.maximumTriangles = 15,000` 僅為安全護欄，工作室減面目標 ≤ 5,500；參照現行普悠瑪 TED 5,064、輕軌頭車 ~2,650–2,830） | **1,100–2,500 面**<br/>（須 ≤ 近景 50%，保留集電弓／車頂設備與車頭剪影） | 程序簡化車廂盒（10–12 面／節，`Map3DTrains.Frame.boxes`） | `0 – Map3DTrainSet.reach(of:)` 畫近景；`< 900 m × scale.box`（`Map3DTrains.modelReach`）畫遠景；超過改畫車廂盒；`.higher` 遠景距離 `×1.5`、車盒 `×1.25` | **不經 `Map3DLook` 淡化**（100% 原始飽和度與車身塗裝色帶 `car.stripe`）；使用 `trainGlass (-13)`、`trainSteel (-14)`、`trainGlassLit (-15)` 與 opt-in `transparentGlass (-16/-17)`；決策 439 頂點烘焙 AO；夜間 `in.lit = 1` 不受 `nightDim (0.42)` 壓暗，且額外補亮 `stockLit = 0.30`、放寬色溫乘數（`keptGradeMix = 0.45`）；受 `Map3DSeeThrough` 透視錐保護不被前方高樓遮擋 |
| **中間車廂／無動力拖車** | **1,500–3,500 面**<br/>（8 輛全編組近景總面數建議 **≤ 30,000 面**；12 輛長編組 **≤ 42,000 面**） | **700–1,500 面**<br/>（8 輛全編組遠景 **≤ 13,000 面**） | 同上（10–12 面／節） | 同上（隨 `Map3DLoadStep.nearerFarModels` 可縮至 `0.5×`／`0.8×`） | 同上；首尾車由 `Map3DTrainLights` 與 `Map3DGlow.trainSpots`（單幀上限 `mostTrainSpots = 256`）加上頭燈／尾燈光暈 |
| **主力車站（大型樞紐／考據站體＋月台）** | 站體 **3,000–8,000 面**；月台＋雨棚＋跨站天橋依股道數 **1,000–3,000 面** | 站體 **800–2,500 面**（保留屋頂大剪影與進出口軸線） | 歸入 `farLevels` 最高優先 `always` 級（`Map3DFarDetail.appendAlwaysDrawn`，不隨拉遠消失） | 近景 `≤ 1,600 m`（chunk 詳圖）；月台細件／驗票口／候車椅 `≤ 450 m`（`closeDistance`） | 月台（`0xDCD6C8`）、黃色警戒線（`0xF2C94C`）、雨棚藍（`0x2F6DB5`）與玩家建物列入 `Map3DLook.kept`；月台邊緣使用 `nightLit (-20)`，夜間清晰可見；投射並接收太陽陰影 |

#### Tier 2：Midground（鐵道敘事中景 — 軌道、道碴、枕木、架空電桿、平交道、號誌機、沿線小站）

| 項目 | 單體／單位面數預算 | 繪製批次與距離門檻 | 視覺與材質規格 |
| --- | --- | --- | --- |
| **軌道、道碴與枕木** | 雙線每 16 m 區段 **32–64 面**（道碴梯形斷面＋雙股鋼軌帶；枕木採紋理法而非實體幾何，避免每公里增加數萬面） | 併入靜態 chunk `baseIndexCount`（地面與軌道層）；任何縮放級別均列為 `Map3DFarDetail.always`（必畫） | 道碴使用 `Map3DSurface.ballast`（layer 2，每 0.6 m 循環枕木紋理，5 m 寬路基），搭配 `nightLit` 同級保留亮度（`trackLit = 0.30`）；鋼軌頂面（`0xC9CED4`）與軌腰（`0x6E7379`）列入 `Map3DLook.kept` |
| **高架橋、橋梁與隧道口** | 單跨高架橋墩＋箱梁 **40–120 面**；大型桁架橋 **800–2,500 面**；隧道口 **80–250 面** | 高架／橋梁併入 chunk 靜態網格；隧道口暗牆列入 `kept` 確保洞口辨識度 | 水泥使用 `Map3DSurface.concrete`（layer 3）＋ `formConcrete` 細節紋理（200–600 m 漸隱，超過 600 m 零二次採樣） |
| **架空電桿、懸臂與電車線** | 單支電桿＋懸臂 **16–40 面**；架空接觸線極簡條帶 **4–8 面／跨** | 放進 `chunk.close`，僅在 **`Map3DCamera.closeDistance = 450 m`**（磁滯 `closeReach = 350 m`）內繪製；遠於 450 m 零消耗 | 鋼構灰（`Map3DPalette.steel`）保持細線反差；細長幾何對抗鋸齒敏感，搭配高／中階 4×／2× MSAA 避免閃爍 |
| **平交道（警告柱、閃燈、動態遮斷桿）** | 靜態警告柱 **≤ 180 面**；動態遮斷桿 `crossing-warning-arm` **≤ 60 面** | 柱體隨近景 chunk（或實例化）；動態遮斷桿在 **`Map3DCrossingBooms.reach = 700 m`** 內依 `Map3DCrossingCycle` 實例化繪製（全圖同模型 1 Draw Call） | 列入 `Map3DLook.functional`（保留 `barrierYellow`、`barrierBlack`、`barrierRed`、`crossingHatch` 高飽和警示色）；夜間紅燈標記 `Map3DVertex.glowing (-2)` 自動產生 `Map3DGlow` 光暈 |
| **鐵道號誌機／道路紅綠燈與小綠人** | 鐵道出發／閉塞號誌 **≤ 150 面**；道路三燈號誌 **≤ 220 面**；行人倒數號誌 **≤ 120 面** | 道路號誌於詳圖 chunk 內以 `Map3DSignalTiming` 燈態分群實例化；行人號誌僅在 `walksClose (≤ 450 m)` 且 `budget.drawsPedestrianSignals` 為真時繪製，**不投射太陽陰影** | 燈殼與紅黃綠燈珠屬 `Map3DLook.functional`（即使在 Saving 模式下仍保留號誌與變燈）；發光燈面用 `glowing (-2)` |
| **沿線小站（地方站、無人站、輕軌候車站）** | **600–1,800 面（近）／150–400 面（遠）**（由 `Map3DStationKit` 模組組合） | 併入 chunk 詳圖與遠景；超近配件（時刻表牌、自動販賣機、長椅）放進 `chunk.close`（≤ 450 m） | 保持站名牌與月台警戒黃色高辨識度；主牆可適度貼合在地色調但飽和度高於周邊民宅 |

#### Tier 3：Background（襯托舞台 — 沿線城鎮建築、樹林與自然景觀）

| 項目 | 面數與資料結構上限 | 距離分級與退化策略 | 低飽和襯托與共用材質規則 |
| --- | --- | --- | --- |
| **沿線一般城鎮建築（詳圖）** | 單棟程序樓體 **10–120 面**（視屋頂與凸窗複雜度，以 chunk 512×512 m 合併靜態緩衝）；實景騎樓／鐵窗立面 `Map3DRealFacade` 嚴格限額 **≤ 10,000 面／chunk**、每幀上傳 **≤ 2 chunks** | `≤ 1,600 m` 繪製 chunk 詳圖；`Map3DRealFacade` 僅在 `≤ 450 m` 且 `tier > .lower`、非省電、非高溫時啟用，離開近景立即釋放緩衝（決策 661） | **共用單一 29 層 `Map3DSurface` 2D Array（256×256／層）＋頂點著色**；Shader 內建 10 m 建築腳部 AO（`mix(0.70, 1.0, smoothstep(0.0, 10.0, y*3.2))`）與樓層開間格線（`map3dGridLine`）；全體經過 **`Map3DLook.city`** 低飽和淡化（HLS 亮度 `0.45 + 0.52·L`、飽和度 **`0.80×`**；遠距或大面積屋頂進一步收斂至 `#BABDC8`），確保前景列車色帶與黃色月台線一眼跳出 |
| **遠景城鎮建築（簡化盒）** | 每個體 **8–10 面**（無頂蓋時 8 面），每盒僅 **88 bytes** `Map3DBoxInstance`（零頂點緩衝，頂點著色器即時展開） | `> 1,600 m` 自動切入 `farBoxes` 並走 **PR #3070 `map3dFarFragment`**；`2,000 m → 12,000 m` 依 `Map3DFarDetail` 18 級面積排序（`slope = 0.0032`、`heightSeen = 0.755`）逐級丟棄小於 1.5 pt 的建築，總靜態面數硬鎖於 `Map3DSceneBudget`（100–240 萬面） | 使用 `map3dFarShade`：保留貼圖底紋、10 m 腳部 AO、D6 遠景夜窗均值（`nightWindowsFar`）與簡易天空 Fresnel；剔除次級 detail 貼圖、夜間街道光線追蹤與路燈光池 |
| **行道樹、公園林帶與綠籬** | 單株實例化行道樹 `Map3DProp.tree` **70–150 面**（6 邊樹幹＋3 團樹冠）；灌木叢 **≤ 40 面** | 樹冠透過頂點 `color.a = 0` 吃實例色 `instance.stripe.rgb`，1 個模型即可呈現多種樹冠綠；Saving 模式自動略過灌木叢與次要街道家具（`Map3DProp.modelsLeftOut`） | 樹冠色重映射為柔和粉綠（`0x8DC27A`，決策 370），避免刺眼高飽和螢光綠干擾綠色號誌或列車塗裝 |
| **地形網格與水體** | 地形採 `64 m` 網格（`Land.cellLength`，每格 2 面）；水體為平坦多邊形，波紋完全由 Fragment 程序計算法線（`map3dRipple` 4 組正弦波，低於像素尺度自動衰減） | 地形屬 `baseIndexCount` 必畫；水體波紋與天空反射於 Saving 模式關閉（`uniforms.mirror.x = 0`），Reduce Motion 時凍結波紋時間 | 日間底色 `#ECEEF6` 冷灰白、公園柔和綠；夜間背景壓暗至 `nightDim = 0.42` 並施加暖琥珀色底光（決策 1083），凸顯 `kept = 1.0` 的鐵道與列車 |

### 1.3 視覺階層量化摘要（確保「一眼先看到火車與鐵道」）

| 視覺維度 | Tier 1 Hero（列車／主力車站） | Tier 2 Midground（軌道／平交道／號誌） | Tier 3 Background（城鎮建築／自然景觀） |
| --- | --- | --- | --- |
| 日間飽和度倍率 | **1.00×**（原色，不進 `Map3DLook`） | **0.95×–1.00×**（功能色與軌道列入 `kept`） | **0.65×–0.80×**（`Map3DLook.city` 淡化） |
| 日間亮度區間（sRGB L） | **0.15 – 0.95**（高動態對比，車窗深、車頂亮） | **0.20 – 0.85**（道碴中灰、黃線／紅燈突出） | **0.45 – 0.92**（底部 AO 壓暗，整體柔和不搶眼） |
| 夜間亮度保留（`kept`） | **`1.0`＋自發補光 `stockLit 0.30`＋頭尾燈 `Map3DGlow`** | **道碴／月台邊緣 `1.0`＋`trackLit 0.30`；號誌 `glowing`** | **`0.0`（降至 `nightDim 0.42`），僅窗格隨機點亮** |
| 太陽陰影（Cast / Receive） | Cast ✅（近景）／Receive ✅ | 橋梁、小站 Cast ✅；細電桿／行人號誌 Cast ❌ | 近景建築 Cast ✅；極遠小盒依 `farLevel` 自動停投 |
| 視線遮擋保護 | **`Map3DSeeThrough` 透視錐切開前方大樓** | 依實際高度正常深度遮擋 | 位於列車與鏡頭間時自動半透明退讓（Alpha-to-Coverage） |

---

## 第 2 章：跨平台行動端效能護欄（iOS Metal + 未來 Android Vulkan 1.1 / GLES 3.0）

本專案未來 Android 端依據 `docs/research/ANDROID_PORT_STUDY_2026-11.md` 採 **Swift 共用 `GameCore`＋`GamePresentation`（幾何／預算／LOD 邏輯 100% 共用）＋自研 Vulkan 1.1 後端**，同時須相容行動端 Tile-Based Deferred Rendering（TBDR：Apple GPU、Qualcomm Adreno、ARM Mali）及 GLES 3.0／3.2（含 ANGLE）共通限制。以下訂定五項跨平台硬護欄。

### 2.1 不透明管線禁 `discard` 保護 Early-Z 與精簡 Shader 矩陣

#### 為什麼必須零 `discard`
在 TBDR 架構（Apple GPU 的 Hidden Surface Removal、Adreno 的 LRZ、Mali 的 Forward Pixel Kill）中，只要 Fragment Shader **靜態存在** `discard_fragment()`（Metal）或 `discard`（GLSL / SPIR-V `OpKill` / `OpDemoteToHelperInvocation`），即使執行期分支未命中，硬體也被迫延後深度寫入（Late-Z）並放棄像素級超前遮擋剔除，導致重疊大樓的每一層像素都被完整執行昂貴的 Fragment Shader。

對照業界成熟行動端 3D 渲染器統計：近 98% 以上不透明 Shader 均不含 `discard`，並明確切出無陰影／低階變體。本專案 **PR #3070（`70a334a42`）** 已完成第一步修正，拆分出 `map3dOpaqueFragment` 與 `map3dFarFragment`。

#### 跨平台硬規格

1. **靜態零 `discard` 門禁**：
   - 所有不透明管線（靜態 chunk、遠景 `farBoxes`、街景 `props`、無透明玻璃之列車／動件）**嚴禁出現 `discard_fragment()` / `discard`**。
   - iOS 端由 `Tests/GamePresentationTests/Map3DOpaqueFarShaderTests.swift` 持續守護；未來 Android SPIR-V 建置流程（`glslc` + `spirv-dis`）於 CI 加入靜態檢查：凡不透明 `.frag.spv` 出現 `OpKill` 或 `OpDemoteToHelperInvocation` 一律判紅。
2. **固定 6 條管線變體上限（防止 Shader 組合爆炸）**：
   - 不採用數百支排列組合式 Shader，保持可維護的精簡矩陣：
     1. **Opaque Near**（`map3dOpaqueFragment`）：近景 chunk、props、不透明模型／動件。
     2. **Opaque Far**（`map3dFarFragment`）：`!chunk.detailed` 遠景簡化盒；永久禁止水波紋、列車鋼／玻璃雙瓣高光、9-tap `map3dRoadPool`、次級 detail 貼圖、夜間街道反射光線追蹤。
     3. **SeeThrough（Near & Far）**：僅對 `seeThrough.cuts(...)` 命中的少量 chunk 啟用 Alpha-to-Coverage（需 MSAA ≥ 2×；1× MSAA / Saving 下改用 4×4 Bayer screen-door dither 或直接略過透視切洞以維持跨平台一致）。
     4. **Transparent Glass**（`map3dTransparentGlassFragment`）：集中排序後單一 Draw Call，深度測試開啟、深度寫入關閉。
     5. **Shadow Depth-Only**（無 Fragment Shader）：Vertex-only 寫入 `depth16Unorm`（Metal）/`VK_FORMAT_D16_UNORM`（Vulkan），零色彩寫入與頻寬。
     6. **Unlit / Additive Overlays**（Sky、Ground Shadow Blob、Glow、Rain、X-Ray）。
3. **Front-to-Back 繪製與背面剔除（Backface Culling）**：
   - `Map3DMetalView.draw(_:)` 已計算 `nearestFirst` 排序結果供 `Map3DSceneBudget` 使用；應直接沿用 `nearestFirst` 順序提交不透明 chunk，最大化 Adreno LRZ 與 Apple HSR 命中率。
   - 現況 `encoder.setCullMode(.none)` 讓所有閉合樓體與車廂的背面三角形都進入光柵化。**嚴禁一次全局硬開 `.back`**（部分手工地標或舊網格偶有個面繞序反掉，直接全局開啟會破洞）；Phase 2b 應採**分批啟用**：第一階段**僅對 100% 規則生成之 `boxPipeline`／`boxSeeThroughPipeline`（遠景簡化盒）開啟 `.back`**，其餘靜態 chunk 與模型須待逐批通過自動化繞序（CCW）稽核測試後方可開啟（雙面薄片如透明玻璃、看板永久保留 `.none`）。

### 2.2 FP16（Metal `half` / GLSL & Vulkan `mediump`）精度分層規則

行動端 GPU 的 FP16 ALU 具備雙倍吞吐（Apple GPU 單週期雙發、ARM Mali Valhall 與 Adreno 6xx+ 2× FP16 速率），且暫存器壓力減半能直接拉升 Wavefront／Threadgroup 並行度（Occupancy）。對照行動端參考 Shader 集，>99% 的 GLSL 行動端 Shader 都廣泛標註 `mediump`/`lowp`。

| 資料類別 | 強制精度（MSL / GLSL ES & Vulkan） | 對應欄位與計算項目 | 理由與跨平台防踩坑規則 |
| --- | --- | --- | --- |
| **世界／裁切座標與矩陣** | **FP32**（`float` / `highp`） | `position`, `world`, `eye`, `viewProjection`, `sunMatrix`, `car.transform` | 場景跨幅最高 500 km（相對原點仍達數十 km），FP16 最大僅 ±65,504 且精度不足 0.1 m，改半精度必產生嚴重抖動（jitter） |
| **深度與陰影偏移** | **FP32**（`float` / `highp`） | `at.z`, `depth`, `sunShadow.w`, `sunShadow.z`, Reversed-Z 計算 | 16-bit 深度貼圖跨越 8 km，陰影偏移 `0.3 m` 僅 `3.75e-5`，FP16 會直接下溢歸零導致嚴重 shadow acne |
| **大距離與雜湊種子** | **FP32**（`float` / `highp`） | `distance(world, eye)`, `surfaceAt`, `plane`, `hash12()` 輸入與 `floor`/`fract` | 樓面 UV 與 `plane` 可達數百至數千，FP16 造成跨樓層窗格雜湊亂跳與閃爍 |
| **色彩、材質與自發光** | **FP16**（`half3` / `half4` / `mediump vec3/4`） | `in.color`, `base`, `tinted`, `glow`, `mirrored`, `fogTint`, `windowWarm`, `amberPoolTint` | 色彩值域 `[0, 4]` 在 FP16 有 ≥ 10-bit 有效尾數，高於 8-bit `bgra8Unorm` 輸出精度，視覺無損 |
| **單位法線與視線方向** | **FP16**（`half3` / `mediump vec3`） | `normal`（正規化後）, `toEye`, `reflected`, `sunDirection` | 單位向量值域 `[-1, 1]`，FP16 精度約 `0.001`，足以支撐漫反射與 Fresnel 計算 |
| **光照係數、霧化與色調映射** | **FP16**（`half` / `mediump float`） | `sun`, `sky`, `light`, `sunSeen`, `lights`, `kept`, `fog`, `fresnel`, `map3dFinish` | 佔 Fragment ALU 60% 以上；`map3dFinish` 在 `peak < shoulderStart (0.76)` 時應走快速路徑（跳過兩次 `pow(2.2)`／`pow(1/2.2)`，數學近似等價） |
| **高次方鏡面反射防下溢** | **基數計算轉近似或局部 FP32** | `pow(s, 1400.0)`、`pow(s, 600.0)`（水體／玻璃太陽耀斑） | FP16 最小正規數 `6.1e-5`（`pow(0.99, 1400) ≈ 7.7e-7` 直接 flush-to-zero）；實作時保留該項 `float` 或以分段二次／Schlick 近似取代超高次 `pow` |
| **貼圖採樣器上限** | **跨平台一致** | `max_anisotropy(4)`（由現行近景 `8` 降為 `4`） | 行動端 TMU 於 8× 各向異性在斜角街道／鐵軌面易觸發雙倍採樣週期；4× 搭配 mipmap 在 35° 視角下畫質幾乎無差異 |

> **註記**：`claude/map3d-fp16-sampling`（已於 #2878 認領）正率先於 iOS Metal 落地上述顏色／光照／霧／法線 FP16 轉換與 `max_anisotropy(4)`；本節同時作為未來 Android Vulkan GLSL（`layout` 介面與 `mediump` / `GL_EXT_shader_explicit_arithmetic_types_float16`）的對齊規範。

### 2.3 Draw Call 批次化與跨 Chunk Instancing 規範

現行 `Map3DMetalView.swift` 在大視野下 Draw Call 達 459–1,515 次（`FPS_DEVICE_2026-11-12.md` §3、§7），主要瓶頸並非靜態地形本身，而是 **4 處按 Chunk 迴圈提交的重複 Draw Call**：

| 瓶頸來源（現行 `Map3DMetalView.swift`） | 現行提交方式 | 典型大視野 Draw Call 數 | 跨 Chunk 批次化改造方案 | 改造後 Draw Call 數 |
| --- | --- | --- | --- | --- |
| 1. 街景家具 `chunk.props`（第 1696–1721 行） | `for chunk in visible` × `for run in props.runs`（含太陽陰影 pass 重複一次！） | 30–100 chunk × 6–10 模型 = **200–800 DC** | 維護可見 chunk 的「依 `drawn` 模型編號分桶」壓縮實例緩衝（寫入 `Map3DFrameBuffers` 三重緩衝，或隨可見集變更才重建）；太陽陰影 pass 共用 `shapes` 分桶 | **10–25 DC**（全城每種街景模型 1 DC） |
| 2. 遠景簡化盒 `chunk.farBoxes`（第 1631–1643 行） | `for (instances, ...) in farBoxes`（每 chunk 1 DC） | **80–280 DC** | 可見 `!detailed` chunk 之 `Map3DBoxInstance`（88 B／盒）於可見集變動時串接為 2 段連續緩衝（實心盒＋透視盒）；實例數 ≤ 30,000 約 2.6 MB | **2 DC**（實心 1 ＋ 透視 1） |
| 3. 招牌與招牌光暈 `chunk.signs`（第 1733–1739、1864–1870 行） | `for chunk in visible` 各 1 DC（本體＋光暈共 2×） | **40–160 DC** | 可見詳圖 chunk 的 `Map3DSignIn`（64 B／面）合併至單一連續緩衝 | **2 DC**（本體 1 ＋ 光暈 1） |
| 4. 列車、街景人車、平交道桿、旋轉／小動畫動件 | 已全部併入 `carsSorted` / `lifeSorted` 依 `(model, paint, christmas)` 排序提交 | **25–60 DC** | 維持既有架構！確保所有新增小動畫零件直接寫入同一條 `frame.instances` 路徑，嚴禁按建築／chunk 分開送 Draw | **+4 ～ +16 DC**（全城同型號 1 DC） |

**跨平台 Draw Call 硬上限（含太陽陰影重繪幀）**：

| 裝置等級（`Map3DDeviceTier`） | 目標日常 Draw Call（跟車／環繞） | 硬紅線上限（超過即判效能回歸） |
| --- | --- | --- |
| `.lower`（A12–A14 / 中低階 Android Vulkan） | **≤ 100 DC** | **120 DC** |
| `.standard`（A15–A16 / M1 / 中階 Android Vulkan） | **≤ 180 DC** | **220 DC** |
| `.higher`（A17 Pro+ / M2+ / 旗艦 Android Vulkan） | **≤ 260 DC** | **320 DC** |

> **Vulkan / GLES 額外提示**：Vulkan 端若採多執行緒 Secondary Command Buffer 或 Push Constants 傳遞 `drawOffset`，跨 Chunk 合併後主執行緒錄製命令時間可壓至 **< 1.0 ms**，同時避免舊版 Adreno / Mali 驅動在高 Draw Call 數下出現 CPU 瓶頸。

### 2.4 貼圖尺寸上限與壓縮格式（ASTC）規範

現行 `Map3DMetalView.makeSurfaces` 與 `makeSignAtlas` 皆於啟動 3D 時以 CPU 解碼 PNG 並建立未壓縮 `.rgba8Unorm` 貼圖（合計約 **31.4 MB VRAM**），同時造成「從 2D 開 3D 第一格卡頓 270 ms+」與執行期較高的貼圖頻寬。

| 貼圖資產 | 現行規格 | 新版上限與格式規格 | 預估 VRAM 與頻寬節省 |
| --- | --- | --- | --- |
| **城市共用材質陣列**（`Map3DSurfaces`，29 層） | `256×256 × 29` `.rgba8Unorm`＋運行期 blit mipmap（≈ **10.1 MB**） | 維持單層 **≤ 256×256**；離線預烘焙 mipmap 封裝為 **`.ktx2`**：<br/>• 含窗戶／遮罩 Alpha 的立面層：**ASTC 4×4**（8 bpp，4:1 壓縮，精確保留 Alpha 玻璃遮罩）<br/>• 純不透明材質層（草地、道碴、水泥、屋頂、清水模等）：**ASTC 6×6**（3.56 bpp，9:1 壓縮） | ≈ **1.8–2.5 MB**（VRAM **↓ 75–82%**；零啟動期 PNG 解碼與 blit mipmap 停頓） |
| **招牌與 LED 圖集**（`Map3DSigns`，8×8 格） | `2048×2048` `.rgba8Unorm`（5 mip，≈ **21.3 MB**） | **`.standard` / `.higher`**：`2048×2048` **ASTC 4×4**（sRGB，5 mip，保留繁中看板筆畫銳利度）<br/>**`.lower` / 4 GB Android**：讀取 mip level 1 起（`1024×1024` ASTC 4×4） | **≈ 5.3 MB**（`.lower` **1.3 MB**），VRAM **↓ 75–94%** |
| **未來新增英雄貼圖（如特仕車徽／車站指示牌）** | 無（目前全頂點色） | 單張圖集嚴格 **≤ 1024×1024**、單一素材 **≤ 512×512**；**嚴禁任何 `4096×4096` 貼圖**；一律 ASTC 4×4／6×6 `.ktx2` | 全 3D 靜態貼圖總 VRAM 硬上限：**`.higher`/`.standard` ≤ 16 MB**、**`.lower` ≤ 8 MB** |

**跨平台壓縮格式相容性**：
- **iOS Metal**：自 `MTLGPUFamily.apple2`（A8）起全面硬體支援 ASTC LDR（`.astc_4x4_srgb` / `.astc_6x6_srgb`），本專案 3D 最低門檻為 A12／A14，100% 覆蓋。
- **Android Vulkan 1.1**：依 `ANDROID_PORT_STUDY_2026-11.md` §6 要求 Android Baseline Profile 2022（ABP 2022），`textureCompressionASTC_LDR` 為核心要求；若未來遇極少數僅支援 GLES 3.0 而缺 ASTC 擴充之裝置，僅於載入期以 `ETC2_RGBA8`（GLES 3.0 標準）作為退路，不重複打包兩套完整大圖於主 APK（可透過 Play Asset Delivery 依紋理格式分發）。

### 2.5 依 `Map3DDeviceTier`、熱度（`Heat`）與省電模式分級控制矩陣

#### 跨平台裝置分級對照

| `Map3DDeviceTier` | iOS / iPadOS 硬體對應（現行 `Map3DDeviceTier.forGPU`） | 未來 Android Vulkan 1.1 建議對應（對齊 `ANDROID_PORT_STUDY` §6） |
| --- | --- | --- |
| `nil` / `.off` | Apple GPU Family < 5（A11 以下）；A12–A13 預設 `.off`（`lowestFamilyFor3D = 7`） | 非 Vulkan 1.1、RAM < 4 GB、或驅動黑名單機型 |
| `.lower` | Family 5–7（A12–A14，如 iPhone 12 / SE 3） | Adreno 610–630 / Mali-G57–G68 / PowerVR 中低階（4–6 GB RAM） |
| `.standard` | Family 8（A15–A16）與 M1（Family 7 升一級） | Adreno 640–660 / Adreno 720–725 / Mali-G77–G710（6–8 GB RAM） |
| `.higher` | Family 9+（A17 Pro、A18、A19）與 M2+ | Adreno 730–750+ / Adreno 8xx / Immortalis-G715–G925（8 GB+ RAM） |

#### 動態效能護欄控制表（MSAA、Sun Shadow、解析度、特效與動件）

| 運行狀態（Tier × Quality × 熱度／省電／超預算） | 目標 FPS | MSAA（`init` 固定，註 1） | 渲染像素上限（`Map3DDrawScale`） | Sun Shadow 解析度／間隔 | Sun Shadow 投影半徑（`farthest`）／相機上限 | Shadow PCF 採樣數 | 立面／光暈／反射／小動畫 |
| --- | ---: | ---: | --- | --- | --- | --- | --- |
| **High Quality + `.higher`（`nominal`/`fair`）** | 60 | **4×** | 原生 3×（`overBudget` 僅於低電量降） | `2048²` / `0.25 s` | `1,800 m` / `4,000 m` | **4-tap** Tent PCF | 全開；小動畫 `.full`（≤ 120 件） |
| **Automatic + `.higher`（`nominal`）** | 60 | **4×** | 原生 3× | `2048²` / `0.25 s` | `1,500 m` / `3,500 m` | **4-tap** Tent PCF | 全開；小動畫 `.full`（≤ 120 件） |
| **Automatic + `.standard`（`nominal`）** | 60 | **4×**（或 `2×` 省頻寬選項） | 原生（超預算降 2×，上限 1.7M px） | `2048²` / `0.25 s` | `1,200 m` / `3,000 m` | **4-tap** Tent PCF | 全開；小動畫 `.full`（≤ 64 件） |
| **Automatic + `.standard`/`higher`（`fair` 或 `overBudget`）** | 60 | **維持啟動值**（`.lower` 啟動 2×，運行中不動 MSAA） | 降階 `2×`（≤ 1.7M px） | **`1024²` / `1.0 s`** | **`1,000 m` / `2,400 m`** | **1-tap** 硬體雙線性 | 光暈停、立面依負載；小動畫降 `.reduced` |
| **Automatic + `.lower`（`nominal`）** | 60→30 | **2×**（啟動固定） | 降階 `2×`（Android 另加 ≤ 1.2M px 上限） | **`1024²` / `1.0 s`** | **`800 m` / `1,800 m`** | **1-tap** 硬體雙線性 | 無實景立面、無光暈；小動畫 `.reduced`（≤ 24 件） |
| **Battery Saver 或 Low Power Mode 或 `Heat == .serious`** | **30** | **1×**（Saving 啟動；Auto 維持原值） | 降階 `2×`（≤ 1.7M px） | **關閉（`nil`）** | 改用決策 232 靜態 Blob Shadow | **0-tap** | 無立面／無光暈／無水鏡射；小動畫僅 `.railwayOnly`（平交道＋號誌） |
| **`Heat >= .critical`**（包含 High Quality） | **30** | **1×**（Saving 啟動；其餘維持原值） | 降階 `2×`（最省像素） | **關閉（`nil`）** | Blob Shadow only | **0-tap** | 全部背景裝飾關閉；小動畫 **`.off`**（全靜止，保護機身不降頻閃退） |

> **註 1（MSAA 切換實作備忘）**：現行 `Map3DMetalView` 的 `sampleCount` 在 `init` 時固定（4× 或 1×），切 `Map3DQuality` 會重建 view；因此 **2× MSAA** 適合依「啟動裝置 Tier（`.lower` 啟動即 2×）」綁定，而運行中因 `fair`／`overBudget` 動態降載則優先切 **Shadow 1-tap + `1024²` + `Map3DDrawScale` 降解析度**（無需重建 Render Pipeline State）。
> **註 2（Shadow 1-tap 省耗分析）**：將 `map3dSunSeen` 經由 `uniforms.sunShadow.x` 符號或 `Map3DUniforms` 新增旗標（或 Function Constant / Vulkan Specialization Constant）在降載時由 4 次 `sample_compare` 切為 1 次硬體雙線性 `sample_compare`，可立即減少 **75% 陰影貼圖採樣頻寬**，且不增加任何 Draw Call。

---

## 第 3 章：建築與沿線小動畫系統規格（零骨骼剛體架構）

### 3.1 設計原則：擴充 `Map3DTurningParts`，堅決不引入骨骼蒙皮

業界城市模擬遊戲常對建築附屬小動畫採用與角色相同的骨骼蒙皮流程（`.skel`＋`.skin`＋`.anim`，動輒上千組骨骼檔），但在鐵道／城市俯視與跟車視角下，95% 以上能帶來強烈「生活感」的建築與沿線動態皆屬於**純剛體變換**（旋轉、擺動、上下漂浮、往復平移）搭配**燈光／電子看板變化**：

- **零骨骼蒙皮**：頂點格式維持現行 **40 bytes `Map3DVertex`**（不增 `joints`/`weights` 屬性），不佔用任何 Bone Matrix Palette Uniform Buffer，Shader 零蒙皮矩陣乘加指令。
- **直接沿用現有骨幹**：`Sources/GamePresentation/Map3DTurningParts.swift`（決策 1110）已實作：
  1. 靜態母體與動態零件分離（母體併入靜態 chunk，動件以 `Map3DModelPack` 近／遠模型獨立管理）；
  2. Rodrigues 軸角旋轉矩陣（`Map3DTurn`）與父子 `carrier` 階層鏈（如咖啡杯盤載著茶杯自轉、摩天輪主輪載著車廂反向旋轉保持水平）；
  3. 逐幀寫入 `Map3DTrains.Frame.instances`，與列車共用同一套 `instancedOpaquePipeline` 批次排序繪製；
  4. 內建 `still: Bool`（對應系統 Reduce Motion 無障礙設定）。

### 3.2 擴充剛體運動模式與介面規格（`GamePresentation`）

在完全向後相容既有 `Map3DTurningPart` 建構子（確保 `Map3DHKDreamPark` 與 `Map3DOceanPark` 既有呼叫點不破版）的前提下，將單一旋轉參數推廣為 `Motion` 列舉，並補齊 `phaseOffset`、`category` 與可選外部驅動值（供平交道統一收口）：

```swift
/// 擴充既有 Map3DTurningPart（決策 1110）的純剛體微動畫規格。
/// 仍屬 GamePresentation 呈現層，不進 GameCore、不進存檔、不影響確定性模擬。
public extension Map3DTurningPart {
    /// 剛體運動模式（零骨骼、純 4×4 剛體矩陣）。
    enum Motion: Equatable, Sendable {
        /// 1. 既有連續旋轉（旋轉木馬、摩天輪主輪與車廂、風力發電機葉片、雷達、鐘面指針）。
        ///    secondsPerTurn < 0 表反向旋轉。
        case spin(axis: Axis, secondsPerTurn: Float)

        /// 2. 往復擺動（工地塔吊吊臂緩慢迴轉、海盜船/擺盪遊樂設施、港口吊臂俯仰、平交道遮斷桿）。
        ///    angle(t) = centerRadians + amplitudeRadians * wave(2π * (t / period + phase))
        case swing(axis: Axis, amplitudeRadians: Float, centerRadians: Float = 0,
                   periodSeconds: Float, easing: Easing = .sine)

        /// 3. 輕微上下漂浮＋可選微傾（觀光熱氣球、碼頭繫泊小船、噴泉水柱頂冠、航道浮標）。
        ///    translation = (0, amplitudeMetres * sin(ωt + φ), 0)，可疊加微傾 tiltRadians（沿橫軸）。
        case bob(amplitudeMetres: Float, periodSeconds: Float,
                 tiltAxis: Axis? = nil, tiltRadians: Float = 0)

        /// 4. 有界往復平移（觀景塔升降艙、貨運場龍門吊車小車橫移、車站景觀電梯、纜車往返）。
        ///    along 單位向量（east, north, up），dwellFraction 為兩端停等比例（0...0.45），中間走 smoothstep。
        case slide(direction: (east: Float, north: Float, up: Float),
                   travelMetres: Float, periodSeconds: Float, dwellFraction: Float = 0.2)
    }

    /// 往復波型：.sine 為自然簡諧（船、氣球、海盜船）；.smoothDwell 含端點停頓（塔吊、升降艙）。
    enum Easing: Equatable, Sendable {
        case sine
        case smoothDwell(dwellFraction: Float)
    }

    /// 動畫重要性分類，供 Map3DMicroAnim 分級護欄控管。
    enum Category: Int, Comparable, Sendable {
        /// 鐵道功能性動件（如平交道遮斷桿、列車連動指示）：Saving 模式仍保留，僅在暫停／Reduce Motion 靜止。
        case railwayFunctional = 0
        /// 沿線大型地標動件（直徑 > 25 m，如摩天輪、觀景塔）：遠距可視半徑較長。
        case landmark = 1
        /// 一般建築與沿線景觀動件（塔吊、風機、碼頭小船、噴泉）：依畫質與距離優先降載。
        case scenery = 2

        public static func < (a: Category, b: Category) -> Bool { a.rawValue < b.rawValue }
    }
}
```

#### 數學計算與階層合成規則（100% 確定性、可在 Linux XCTest 逐幀驗證）

1. **相位錯開（Deterministic Phase Staggering）**：
   - 每個放置點 `Placement` 依其世界座標與零件序號計算固定相位（FNV-1a / 黃金比例雜湊，避免每次啟動不同）：
     $$\phi = \operatorname{fract}\!\big(0.61803399 \cdot \operatorname{hash}(\lfloor x_{\text{foot}} \rfloor, \lfloor z_{\text{foot}} \rfloor, \text{partIndex})\big) \in [0, 1)$$
   - 同城 20 座風力發電機或 15 座塔吊不會機械同步，且在相同時間戳與地圖下可完全重現。
2. **各模式運動方程式（`still == true` 一律回傳零位移與基準角 `centerRadians`，即乾淨靜止姿態）**：
   - `.spin`：$\theta = \pm 2\pi \cdot \operatorname{fract}(t / |T| + \phi)$，$\Delta \mathbf{p} = \mathbf{0}$。
   - `.swing`：
     - `.sine`：$\theta = \theta_0 + A \sin\!\big(2\pi (t/T + \phi)\big)$。
     - `.smoothDwell(d)`：令週期歸一化 $u = \operatorname{fract}(t/T + \phi)$，去程 $[0, \frac{1-2d}{2}]$ 由 $-1 \to +1$ 走 $3s^2 - 2s^3$，端點停等 $d$，回程走 $+1 \to -1$，使塔吊／吊臂有真實「轉動→停下吊掛→回轉」節奏。
   - `.bob`：$\Delta \mathbf{p} = (0, 0, A \sin(2\pi(t/T + \phi)))$（模型空間 $+z$ 朝上）；若有 `tiltAxis`，以相位差 $+\frac{\pi}{2}$ 施加 $\theta_{\text{tilt}} = A_{\text{tilt}} \cos(2\pi(t/T + \phi))$ 模擬船隻隨波俯仰。
   - `.slide`：將去程／停等／回程的 smoothstep 參數 $p \in [0, 1]$ 乘以 `travelMetres * unit(direction)` 得到局部平移 $\Delta \mathbf{p}$。
3. **父子 `carrier` 變換合成**：
   - 延續 `Map3DTurningRides.pose(...)` 的迭代鏈（限制 `at < index` 且用 `seen: Set<Int>` 防環）：
     - 零件先套用自身旋轉 $\mathbf{R}_{\text{own}}$ 與自身局部平移 $\Delta \mathbf{p}_{\text{own}}$（相對於自身 `pivot`）；
     - 往上每遇到一層 `carrier`（旋轉 $\mathbf{R}_c$、平移 $\Delta \mathbf{p}_c$、樞軸 $\mathbf{c}$），將目前樞軸點更新為 $\mathbf{c} + \Delta \mathbf{p}_c + \mathbf{R}_c(\mathbf{p} - \mathbf{c})$，方向矩陣更新為 $\mathbf{R}_c \cdot \mathbf{R}$。
   - 如此即可無痛支援複合機械（例如：**龍門吊大車橫移 `.slide` → 載著小車／吊鉤上下 `.bob`/`.slide`**，或 **塔吊旋轉臂 `.swing` → 載著小車前後滑動 `.slide`**），無須任何場景圖或骨骼系統。

### 3.3 燈光與動態招牌：零新管線復用既有 `Map3DGlow` 與 `Map3DSign`

| 視覺效果 | 復用既有系統 | 實作方式與零成本原因 |
| --- | --- | --- |
| **動件附帶常亮夜間燈泡**（如摩天輪車廂燈、旋轉木馬頂燈、塔吊駕駛室燈） | `Map3DVertex.glowing (-2)` ＋ `Map3DGlow.Table` | 只要動件模型內的燈珠三角形標記為 `Map3DVertex.glowing`，上傳模型時 `Map3DGlow.Table` 會**自動萃取光點**（每模型最多 16 點），繪製階段 `Map3DMetalView` 的 `glowRun(...)` 會直接沿用該動件的 `Map3DInstance` 矩陣畫出跟隨移動的柔光，**0 額外緩衝、0 新 Shader** |
| **閃爍警示燈／交替紅燈／航空障礙燈**（平交道雙閃紅燈、塔吊頂端紅閃燈、燈塔光束） | `Map3DTrains.Frame.lamps`（`[Map3DGlow.Spot]`）或 `Map3DSignalTiming` 雙模型切換 | • **做法 A（推薦用於平交道雙紅燈／塔吊頂燈）**：於 `add(to: &frame, ...)` 依 `Int(second * 2) % 2` 交替將左／右燈的 `Map3DGlow.Spot` 加入 `frame.lamps`（既有 `Map3DMetalView` 第 1484 行已與列車頭尾燈、飛機航燈合併成 **1 次 Draw Call** 畫完！）<br/>• **做法 B（用於大型燈箱）**：像紅綠燈以 2 個極小模型索引切換，不改任何 Shader |
| **車站 PIDS 電子看板／站前廣場動態廣告牆** | `Map3DSign`（`.screen`，`kind == 1`）＋ `Map3DSignAtlas` | `map3dSignFragment` 已內建依 `clock.x` 每 `6.25 s`（`screenPeriod = 1/0.16`）平滑掃描切換海報＋近景 LED 像素點矩陣效果，且 `reduceMotion == true` 時 `clock.x = 0` 自動定格；`map3dSignGlowFragment` 自動於夜間補上看板外暈。僅需於 `Map3DSigns.png` 預留車站時刻表／鐵道資訊格位即可，**0 新管線、0 新貼圖** |

### 3.4 小動畫效能護欄規格

#### 1. 距離裁切與兩段式靜止門檻

既有 `Map3DTurningRides.farReach = 6,000 m` 是針對直徑 60 m 級超大摩天輪設定的，若套用到一般 5–15 m 建築動件會浪費大量不可見更新。新版改依 `Category` 分流：

| 類別（`Category`） | 近景模型＋動畫距離（`nearReach × scale`） | 遠景模型＋動畫距離（`animReach × scale`） | 靜止姿態保留距離（不更新動畫／用靜態或凍結） | 完全裁切距離 |
| --- | ---: | ---: | ---: | ---: |
| `.railwayFunctional`（平交道桿） | `450 m` | `700 m`（對齊 `Map3DCrossingBooms.reach`） | — | `> 700 m` |
| `.landmark`（摩天輪、觀景塔等大型地標） | `600 m` | `2,400 m`（原 6,000 m 改為 2,400 m 內才動） | `2,400 – 6,000 m`（畫遠景靜止姿態，減少高空俯視時極微小抖動與更新） | `> 6,000 m` |
| `.scenery`（塔吊、風機、小船、噴泉、熱氣球） | `350 m` | **`600 m`**（超過 600 m 畫面位移 < 1 px，停止更新） | `600 – 1,200 m`（大型者如風機／熱氣球可留遠景靜態；小型者如小船／噴泉直接裁切） | `> 1,200 m`（小型 `> 600 m`） |

#### 2. 跨全城同型號共用 Instancing（只佔 1 Draw Call）

- 所有活躍動件產生的 `Map3DInstance` 統一寫入 `Map3DTrains.Frame.instances`；
- `Map3DMetalView` 第 1447 行已執行 `carsSorted = instances.sorted { ... $0.model < $1.model ... }`，並於第 1656–1681 行將相同 `model` 的連續區間以單一 `drawPrimitives(..., instanceCount: count)` 送出；
- **關鍵設計紀律**：
  - 同類型小動畫（例如全台灣海線 30 支風力發電機葉片、全台工地 20 支塔吊吊臂、各港區 40 艘繫泊小船）**必須共用同一個 `Map3DModelPack.Model` 名稱**（差異色可透過 `Map3DInstance.stripe.rgb` 實例色變化，如同行道樹與列車色帶！）；
  - 每個實例錯開的 `phaseOffset` 已在 CPU 算入該實例的 4×4 `transform`（120 個動件 CPU 成本實測等級 < 0.05 ms），GPU 端 **無論場上有 1 支還是 60 支同款風機，永遠只佔 1 個 Draw Call**，每個實例僅佔三重緩衝中 80 bytes。

#### 3. 綁定 `Map3DQuality`、熱度、省電模式與 Reduce Motion

定義統一開關閘 `Map3DMicroAnim`（鏡像 `Map3DGlow.draws` 與 `Map3DRealFacade.draws` 的介面風格）：

```swift
public enum Map3DMicroAnim {
    public enum Mode: Int, Comparable, Sendable {
        /// 全部靜止於基準姿態（Reduce Motion、3D 關閉、過熱 critical）。
        case off = 0
        /// 僅保留鐵道功能性動件（平交道遮斷桿與閃燈）；其餘景觀動件靜止。
        case railwayOnly = 1
        /// 降階模式（預算減半、動畫距離 0.7×）。
        case reduced = 2
        /// 完整模式。
        case full = 3

        public static func < (a: Mode, b: Mode) -> Bool { a.rawValue < b.rawValue }
    }

    public struct Budget: Equatable, Sendable {
        public let mode: Mode
        public let maxActiveParts: Int
        public let maxTriangles: Int
        public let reachScale: Float
    }

    public static func budget(
        quality: Map3DQuality,
        lowPower: Bool,
        heat: Map3DQuality.Heat,
        tier: Map3DDeviceTier?,
        overBudget: Bool,
        reduceMotion: Bool
    ) -> Budget {
        guard !reduceMotion, quality != .off, let tier, heat < .critical else {
            return Budget(mode: .off, maxActiveParts: 0, maxTriangles: 0, reachScale: 0)
        }
        if quality == .saving || lowPower || heat >= .serious || (tier == .lower && overBudget) {
            return Budget(mode: .railwayOnly, maxActiveParts: 16, maxTriangles: 4_000, reachScale: 0.85)
        }
        switch tier {
        case .lower:
            return Budget(mode: .reduced, maxActiveParts: 24, maxTriangles: 8_000, reachScale: 0.70)
        case .standard:
            if overBudget || heat == .fair {
                return Budget(mode: .reduced, maxActiveParts: 32, maxTriangles: 12_000, reachScale: 0.75)
            }
            return Budget(mode: .full, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 1.0)
        case .higher:
            if overBudget {
                return Budget(mode: .reduced, maxActiveParts: 64, maxTriangles: 24_000, reachScale: 0.85)
            }
            return Budget(mode: .full, maxActiveParts: 120, maxTriangles: 48_000, reachScale: 1.0)
        }
    }
}
```

#### 4. 單畫面動件、三角形與 Draw Call 硬上限（依距離由近到遠優先配額）

| 等級與狀態 | 單幀活躍動件上限 | 單幀動件三角形總上限 | 動件額外 Draw Call 上限 | 與 `Map3DMotionBudget` 扣帳順序 |
| --- | ---: | ---: | ---: | --- |
| `.off`（Reduce Motion／`.critical`） | **0**（維持靜止基準姿態） | **0**（不增動態成本） | **0** | — |
| `.railwayOnly`（Saving／低電量／`.serious`） | **≤ 16**（僅平交道桿） | **≤ 4,000 面** | **≤ 2 DC** | 與列車同級優先 |
| `.reduced`（`.lower` 常態／`.standard` 降載） | **≤ 24–32** | **≤ 8,000–12,000 面** | **≤ 8 DC** | 排在列車、玩家公車之後，街景人車之前 |
| `.full`（`.standard` 常態） | **≤ 64** | **≤ 24,000 面** | **≤ 12 DC** | 扣帳入 `Map3DMotionBudget`（60 萬內佔 ≤ 4%） |
| `.full`（`.higher` 常態） | **≤ 120** | **≤ 48,000 面** | **≤ 16 DC** | 扣帳入 `Map3DMotionBudget`（100 萬內佔 ≤ 4.8%） |

> 超過單幀上限時，依「`.railwayFunctional` → `.landmark` → `.scenery`，同級依離相機距離由近到遠」截斷，被截斷的遠處動件不進入該幀動態更新（直接省略或留靜態底盤），絕不突破上限。

### 3.5 第一批 5 個最能提升鐵道沿線生活感的優先實作清單

篩選標準：**「跟車／駕駛室視角高頻可見 × 鐵道與在地辨識度高 × 純剛體零骨骼 × 極低面數與 Draw Call」**。

| 優先序 | 項目名稱 | 運動模式與參數 | 單體面數（近／遠）與全城 DC | 燈光／看板復用 | 為何最能提升鐵道沿線生活感 |
| :-: | --- | --- | --- | --- | --- |
| **1** | **平交道雙閃紅燈＋動態遮斷桿整合** | `.swing`（依既有 `Map3DCrossingCycle.closed` 外部驅動，0°↔90° 起降）＋ 1 Hz 交替紅燈 | 遮斷桿 **≤ 60 面**；全城 **1 DC** | 雙紅燈寫入 `frame.lamps`（`Map3DGlow.Spot`），0 新管線 | 列車進站與市區行駛時最經典的鐵道互動瞬間；將既有 `Map3DCrossingBooms` 收斂至同一套動件介面，補齊夜間交替紅光暈後臨場感倍增 |
| **2** | **貨運站龍門吊車＆沿線工地塔吊** | 塔吊吊臂 `.swing`（`±45°`，週期 `32–48 s`，`.smoothDwell(0.25)`）＋ 龍門吊小車 `.slide`（`14–22 m`，週期 `24 s`） | 塔吊動臂 **≤ 240／100 面**；龍門吊小車 **≤ 260／110 面**；各 **1 DC** | 塔吊頂端航空障礙紅燈閃爍（`frame.lamps`） | 讓貨運場與成長中的高密度城市立刻「動起來」；高聳緩慢的機械律動從中遠景跟車視角就一眼可見，不搶列車風采 |
| **3** | **海線風力發電機＆港灣碼頭輕搖小船** | 風機葉輪 `.spin`（水平軸，週期 `5.5–8.0 s`，依位置錯開相位）；碼頭小船 `.bob`（`±0.12 m` 垂直起伏＋`±3°` 橫搖，週期 `4.2–5.8 s`） | 風機葉輪 **≤ 120／48 面**；小船 **≤ 180／70 面**；各 **1 DC**（船身可用 `stripe.rgb` 變色） | 風機塔頂夜間紅閃燈；小船可帶 1 點微小暖白船燈 | 台灣西部海線（苗栗、台中、彰化）與港灣線（基隆、高雄、香港維港、九州港區）最具代表性的沿線動態地景；極低面數卻極具地域辨識度 |
| **4** | **主力車站站前 LED 列車資訊看板＆車站大鐘** | 看板復用 `Map3DSign.Kind.screen`（掃描切換班次／廣告頁）；大型站體鐘樓指針 `.spin`（分針／時針連動遊戲時鐘或緩轉） | 看板 **2 面／片**（全城併入招牌 1 DC）；鐘針 **≤ 20 面**（1 DC） | `Map3DSign`＋`map3dSignGlowFragment` 夜間外暈全自動支援 | 強化 Tier 1 Hero「主力車站」的現代都會與歷史車站雙重氛圍；看板零新管線、鐘針面數幾近為零 |
| **5** | **沿線公園摩天輪擴充＆觀光熱氣球／觀景升降艙** | 摩天輪 `.spin`＋`carrier` 車廂（沿用海洋公園實作擴至美麗華／麗寶等沿線地標）；熱氣球 `.bob`（`±1.8 m`，週期 `14–20 s`）；觀景塔艙 `.slide`（上下升降＋`.spin` 緩轉） | 摩天輪輪＋車廂 **≤ 900／350 面**（共用車廂 1 DC）；熱氣球 **≤ 280／110 面**（1 DC）；升降艙 **≤ 220／90 面** | 車廂與熱氣球燃燒器標記 `glowing` 自動帶出暖黃 `Map3DGlow` | 為都會支線與東部觀光線（如花東縱谷、主題樂園支線）創造高辨識度遠景動態焦點，從跟車與俯視視角都能增添記憶點 |

---

## 第 4 章：分階段落地路線與 `FrameTimeBench` 驗收門檻

### 4.1 嚴格排程：先還效能債，再上小動畫

```mermaid
flowchart LR
    P0["Phase 0 (已完成)<br/>PR #3070<br/>Early-Z + 遠景精簡 Shader"]
    P1["Phase 1 (進行中)<br/>FP16 + Aniso 4<br/>+ Sun Shadow 分級 1-tap"]
    P2["Phase 2 (下一步)<br/>跨 Chunk Instancing<br/>+ Backface Cull + ASTC"]
    P3["Phase 3<br/>火車為主三層預算<br/>CI 面數/視覺門禁"]
    P4["Phase 4 (閘門後開工)<br/>小動畫骨幹 + 第一批 5 項<br/>(A/B FrameTimeBench)"]
    P5["Phase 5<br/>Android Vulkan 1.1<br/>對齊同一套護欄"]
    P0 --> P1 --> P2 --> P3 --> P4 --> P5
```

| 階段 | 對應任務／PR 銜接 | 主要交付物 | 必要前置閘門（Entry Gate） | 備註（決策／架構界線） |
| --- | --- | --- | --- | --- |
| **Phase 0** | **PR #3070（`70a334a42`，已合併）** | `map3dOpaqueFragment`（零 `discard`）＋ `map3dFarFragment`（遠景簡化盒輕量著色）＋靜態回歸測試 | 已完成 | 不動 GameCore／存檔／golden |
| **Phase 1a** | 進行中 `claude/map3d-fp16-sampling`（#2878 已認領） | 顏色／光照／霧／法線改 `half`、`max_anisotropy(4)`、`map3dFinish` 快速路徑、精度測試 | Phase 0 合併 | 依本文件 §2.2 規則對齊 |
| **Phase 1b** | 新 PR：`perf(map3d): tiered sun shadow 1-tap & reach` | `Map3DSunShadow` 依 `Map3DDeviceTier` 收斂 `farthest`（1800/1200/800 m）＋ 降載切 1-tap 硬體雙線性 PCF ＋ `Map3DMetalView` chunk 依 `nearestFirst` 由近到遠提交 | Phase 1a 合併 | 只動 `GamePresentation` 與 `Map3D*` 渲染層 |
| **Phase 2a** | 銜接 `claude/map3d-draw-batching` | 跨 chunk `props`、`farBoxes`、`signs`、`signGlows` 實例合併，將台北重載 Draw Call 壓到 ≤ 260（`.higher`）／≤ 180（`.standard`） | Phase 1b 實機量測通過 | 核心降 CPU＋驅動開銷關卡 |
| **Phase 2b** | 新 PR：`perf(map3d): box backface culling & ASTC ktx2` | **背面剔除 `.back` 先從 100% 規則 CCW 的 `boxPipeline`（`farBoxes`）開刀，其餘網格過完繞序稽核再分批開啟**；`Map3DSurfaces` 與 `Map3DSigns` 改 ASTC 4×4／6×6 `.ktx2`（VRAM 31.4→≤ 8 MB，消滅開 3D 貼圖卡頓） | Phase 2a 合併 | 貼圖管線變更**建議另立 `ARCHITECTURE.md` 決策**（由 Claude Code 處理） |
| **Phase 3** | 新 PR：`chore(map3d): train-first poly/texture budget guard` | 依第 1 章三層表建立自動化單元測試（列車頭／中間車／小站／一般樓體／貼圖上限）與日夜對比截圖檢核 | Phase 2 實機紅線全綠 | 鎖住「火車為主」美術資產紀律 |
| **Phase 4a** | 新 PR：`feat(map3d): rigid micro-animation engine` | 擴充 `Map3DTurningPart`（`.spin`/`.swing`/`.bob`/`.slide`＋`phaseOffset`＋`Category`）＋ `Map3DMicroAnim` 畫質／熱度／Reduce Motion 護欄＋ `Map3DMotionBudget` 扣帳與 Linux 測試 | **Phase 1–2 實機 `FrameTimeBench` 全數達標** | 介面擴充**建議另立 `ARCHITECTURE.md` 決策** |
| **Phase 4b** | 分批 PR（每次 1–2 項）：第一批 5 項沿線生活感小動畫 | 依 §3.5 順序上線：1. 平交道雙閃燈整合 → 2. 塔吊／龍門吊 → 3. 海線風機／碼頭小船 → 4. 車站 LED 看板／大鐘 → 5. 摩天輪擴充／熱氣球 | Phase 4a 合併且 CI 綠 | 每項均須附 A/B `FrameTimeBench` 實機差值 |
| **Phase 5** | 銜接 `ANDROID_PORT_STUDY_2026-11.md` §8 Spike | 自研 Vulkan 1.1 後端，直接套用 §2.1–§2.5 規則（SPIR-V 零 `OpKill`、`mediump`/FP16、ASTC、跨 chunk instancing） | Phase 2 穩定 | Linux CI 以 `lavapipe` 驗證＋實機驗證 |

### 4.2 `FrameTimeBench` 實機驗收矩陣與硬紅線

所有實機驗收皆嚴格使用現行 `Sources/GamePresentation/FrameTimeBench.swift`（決策 421 V2）固定協議：
- **場地與種子**：台北車站實景（`anchor` 25.0478, 121.5170）、`eventSeed = 421`。
- **標準跑法**：每個情境於 App **冷啟動後連跑 3 次**（`runs = 3`），每次先穩定 `settleSeconds = 5 s` 再計時 `seconds = 60 s`；若 3 次 `p95` 離散度 > 20%（`steadyP95 = 0.2`）或嚴重停頓次數不一致（`isUnsteady == true`），**該批結果作廢重測**（先排查發熱或背景程序）。
- **核心代表情境**：
  - `5-follow3D`（主力遊玩情境：3D 跟車，驗證 Hero＋沿線中景＋小動畫）
  - `10-orbit3D`（中壓都市情境：3D 環繞台北車站，驗證城鎮背景＋陰影＋光暈）
  - `20-orbit3D`（高壓紅線情境：20 線重載環繞，驗證預算上限與記憶體／Draw Call）

#### 各階段硬紅線驗收表（實機，Release 組態；模擬器僅作 CPU 參考不計 GPU）

| 驗收指標 | 測試情境與裝置檔次 | Phase 0 基線參考（註） | Phase 1 完畢目標 | Phase 2 完畢目標（Phase 4 開工閘門） | Phase 4 小動畫全開紅線（任一超標即退回降載） |
| --- | --- | --- | --- | --- | --- |
| **GPU 每幀中位數 / p95（ms）** | `10-orbit3D` / `5-follow3D`<br/>• `.higher`（60 Hz，iPhone 15–17 Pro）<br/>• `.standard`（60 Hz，iPhone 13–15）<br/>• `.lower`（30 Hz Saving/Auto，iPhone 12） | • `.higher`: ~11–15 / 22–35 ms<br/>• `.standard` / `.lower`: 待實機補齊 | • `.higher`: ≤ 9.5 / 13.5 ms<br/>• `.standard`: ≤ 11.5 / 15.5 ms<br/>• `.lower`: ≤ 18.0 / 26.0 ms | • `.higher`: **≤ 8.5 / 12.0 ms**<br/>• `.standard`: **≤ 10.0 / 14.0 ms**<br/>• `.lower`: **≤ 16.0 / 24.0 ms** | • `.higher`: **≤ 9.0 / 12.5 ms**（紅線 > 10.0 / 14.5）<br/>• `.standard`: **≤ 10.5 / 14.5 ms**（紅線 > 12.0 / 16.0）<br/>• `.lower`: **≤ 16.5 / 24.5 ms**（紅線 > 20.0 / 30.0） |
| **上螢幕間隔 p95（ms）** | 全 3 個核心情境（3 次穩態中間值） | 25–45 ms（高壓區） | 60 Hz ≤ 22 ms；30 Hz ≤ 42 ms | **60 Hz ≤ 20.0 ms；30 Hz ≤ 40.0 ms**（對齊決策 421） | **60 Hz ≤ 20.0 ms；30 Hz ≤ 40.0 ms**（不退步） |
| **嚴重停頓（≥ 250 ms）與最長停頓** | 60 s 計時段內（扣除冷開 3D 第一格） | 高壓偶發 1–3 次 | 嚴重停頓 **= 0**；最長 ≤ 120 ms | **嚴重停頓 = 0；最長 ≤ 100 ms** | **嚴重停頓 = 0；最長 ≤ 100 ms** |
| **Draw Calls 峰值** | `20-orbit3D` 峰值 | 320–1,060+ DC | 同左（Phase 1 主打 Fragment） | `.higher` **≤ 260** / `.standard` **≤ 180** / `.lower` **≤ 100** | 全動畫總增量 **≤ +16 DC**（紅線：總數 > 320 / 220 / 120） |
| **Phase 4 動件 A/B 淨增耗** | 同一機型 `5-follow3D` ＋ `10-orbit3D`（小動畫開 vs 關，各 3 跑） | — | — | — | **ΔGPU 中位數 ≤ +0.5 ms**、**ΔCPU 中位數 ≤ +0.3 ms**、**ΔDraw Call ≤ +16** |
| **記憶體峰值與警告** | `20-orbit3D` `phys_footprint` | 1.9–2.6 GB（重載曾達 3.3 GB） | 同左 | **< 2.0 GB**（靜態貼圖 ≤ 16 MB）、**0 次記憶體警告** | 動件額外常駐記憶體 **≤ +12 MB**、**0 次記憶體警告** |
| **15 分鐘連續發熱浸泡測試** | 室溫 22–25°C、亮度 50%、由 `nominal` 開始連跑 `10-orbit3D`（`Automatic`） | 實機常進入 `serious` | 不惡化 | • 15 分鐘內 **不得進入 `.critical`**<br/>• `.higher` 前 10 分鐘維持 **≤ `.fair`**<br/>• 若進 `.serious`，10 秒內平穩降階至 30 fps（p95 ≤ 38 ms）無來回震盪 | 開啟小動畫後發熱階梯升溫時間較關閉基線 **不得提早 > 1 分鐘**，進入 `.serious` 時自動切 `.railwayOnly`、進 `.critical` 自動切 `.off` |

> **註**：Phase 0 基線欄之 iPhone 17 Pro 數值引用自 `docs/research/FPS_DEVICE_2026-11-12.md`（PR #3070 合併前之實機紀錄）；PR #3070 合併後與 `.standard`/`.lower` 裝置之精確 `FrameTimeBench` 三跑基線標記為 **UNVERIFIED**，應於 Phase 1 實機驗收時同步補錄作為對照基準。

### 4.3 驗證狀態（VERIFIED / UNVERIFIED）與後續交接

- **VERIFIED（靜態程式碼查核與分析）**：
  - `origin/main` `70a334a42` 下 `Map3DShaders.metal`、`Map3DMetalView.swift`、`Map3DTurningParts.swift`、`Map3DQuality.swift`、`Map3DSunShadow.swift`、`FrameTimeBench.swift`、`Map3DMotionBudget.swift`、`Map3DSceneBudget.swift`、`Map3DFarDetail.swift`、`Map3DLook.swift`、`Map3DGlow.swift`、`Map3DSigns.swift`、`Map3DCrossingGate.swift` 之實際常數、管線結構與預算邏輯全部實讀核對。
  - PR #3070 已確認合併，且確認 `claude/map3d-fp16-sampling` 已在 #2878 認領。
- **UNVERIFIED（留待後續實作 PR 與實機量測驗證）**：
  - PR #3070 合併後以及 Phase 1–4 各階段在實體 iPhone（`.higher` / `.standard` / `.lower`）與未來 Android Vulkan 1.1 實機上的 `FrameTimeBench` 三跑數據、ASTC 壓縮在繁中招牌小字上的肉眼畫質檢核、以及 15 分鐘發熱浸泡曲線。
- **需要正式 `ARCHITECTURE.md` 決策的未來里程碑（本純研究 PR 不佔用決策號）**：
  1. Phase 2b：靜態 3D 貼圖改採 `.ktx2` ASTC 壓縮格式與閉合網格背面剔除策略。
  2. Phase 4a：`Map3DTurningPart` 擴充為四模式剛體微動畫引擎與 `Map3DMicroAnim` 分級護欄。
