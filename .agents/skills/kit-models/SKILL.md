---
name: kit-models
description: 14 個原生 3D 素材 kit 的單一入口：車站與月台零件、公共建築與廟宇市場、商業店鋪與夜市、住宅街廓、自有建築與遊樂設施、海岸漁港露營、公園遊具、運動中心與泳池、工程車與貨場、動物植栽、場景細節零件，以及接駁小巴、中型、低地板、遊覽車四款公車。擴充、重建、匯出（原生模型、GLB、七向透明圖）或審查其中任何一個之前先讀。Use before extending, rebuilding, exporting or reviewing station-kit, civic-kit, commercial-kit, residential-kit, estate-kit, coastal-kit, park-kit, recreation-kit, works-kit, detail-kit, shuttle-bus, midi-bus, low-floor-bus or coach-bus: station and building assets, furniture, shops, playgrounds, gyms, construction machinery, freight yards, animals, vegetation, small props, mounting connectors, roof, wall and floor connections, buses.
---

# 素材 kit：14 個 kit 的單一入口

決策 1906 把 14 個只差名字的 kit skill 併成這一份。每個 kit 的工具、配方與測試都還在原處，名稱不變。

## 1. 動手前先讀

1. **這個 kit 自己的做法**：私有素材庫的 `docs/studio/skills/<kit>.md`（`<kit>` 是第 2 節表的第一欄）。配方、造型做法、座標與接點、審查重點與歷次教訓都在那裡，**動哪個 kit 就先讀哪一份**。私有素材庫是哪一個，看 `docs/ASSET_REPOSITORIES.md`。
2. [model-look](../model-look/SKILL.md)：做或改模型都要看圖，以及審幾輪、怎麼交付。
3. `tools/<kit>/README.md`：重建工具的說明與驗證。

## 2. 哪一個 kit

| kit（`tools/<kit>/`） | 做什麼 | 成品資料夾 | 自己的測試 |
| --- | --- | --- | --- |
| `station-kit` | 台灣車站完整站型、月台站廳、屋頂牆面地板等建築小零件 | `station-kit-2026-10-21` | `Map3DStationKitTests` |
| `civic-kit` | 公共建築、室內家具、台式廟宇與市場 | `civic-kit-2026-10-21` | `Map3DCivicKitTests` |
| `commercial-kit` | 台灣商業建築、街邊店鋪、夜市招牌、商用接駁載具 | `commercial-kit-2026-10-21` | `Map3DCommercialKitTests` |
| `residential-kit` | 台灣住宅街廓、界牆、庭院設施與四組景 | `residential-kit-2026-10-21` | `Map3DResidentialKitTests` |
| `estate-kit` | 玩家自有的遊樂設施、飯店、住宅與商業建築 | `estate-kit-2026-10-23` | `Map3DEstateKitTests` |
| `coastal-kit` | 海岸、漁港、露營休憩與完整組景 | `coastal-kit-2026-10-23` | `Map3DCoastalKitTests` |
| `park-kit` | 公園遊具、運動設施、庭園與四組景 | `park-kit-2026-10-21` | `Map3DParkKitTests` |
| `recreation-kit` | 社區運動中心、健身器材、泳池與室內組景 | `recreation-kit-2026-10-23` | `Map3DRecreationKitTests` |
| `works-kit` | 工程車、貨運機廠、動物與自然景物 | `works-kit-2026-10-21` | `Map3DWorksKitTests` |
| `detail-kit` | 鐵道、建築、站內、道路、生活的細節零件與可動零件 | `detail-kit-2026-10-21` | `Map3DDetailKitTests` |
| `shuttle-bus` | 高頂短車鼻小型接駁公車 | `shuttle-bus-2026-10-21` | 沒有自己的類別，跑 `Map3DCityBusTests`、`Map3DStreetLifeTests` |
| `midi-bus` | 圓弧中型公車 | `midi-bus-2026-10-21` | `Map3DMidiBusTests` |
| `low-floor-bus` | 大型前中雙門低地板公車 | `low-floor-bus-2026-10-21` | `Map3DLowFloorBusTests` |
| `coach-bus` | 三軸高車身遊覽車 | `coach-bus-2026-10-21` | `Map3DCoachBusTests` |

- 各 kit 的 `rebuild.sh` 會跑自己的測試；建築與場景 kit 另外都跑 `Map3DStationKitTests`（共用 station-kit 的 GLB 編碼與 renderer）。
- 四款公車一起出現在街景車流，改一款要連另外幾款與 `Map3DCityBusTests`、`Map3DStreetLifeTests` 一起跑。
- 列車不在這裡，看 [rolling-stock](../rolling-stock/SKILL.md)；地標與自然景點先看 [landmark-survey](../landmark-survey/SKILL.md)。

## 3. 重建

`PATH` 上要有 Swift 6.4。輸出資料夾一定在這個公開 checkout 之外。

```sh
export PATH=<swift-6.4>/usr/bin:$PATH
tools/<kit>/rebuild.sh <OUTPUT>/<成品資料夾>
```

station-kit 另有兩個指令：

```sh
python3 tools/station-kit/catalog.py      # 站點來源或對照有改時，先跑這個
bash tools/station-kit/rebuild-keelung.sh <OUTPUT>/station-exteriors-batch2/revision-2      # 只重建基隆站（決策 665）
```

## 4. 檢查與交付

- `swift build --build-tests -Xswiftc -warnings-as-errors`，再跑第 2 節表裡的測試：`swift test --skip-build --filter <類別>`。
- 大型成品（native、GLB、七向 PNG、viewer）放目前收新素材的素材庫（`docs/ASSET_REPOSITORIES.md`）的 `game-art-previews/docs/art/<成品資料夾>/`，不放這個 repo。
- 照 `CLAUDE.md` 寫 VERIFIED／UNVERIFIED：Linux 的 WebGL 預覽不是 Metal，實機效能與地圖接入另驗。
