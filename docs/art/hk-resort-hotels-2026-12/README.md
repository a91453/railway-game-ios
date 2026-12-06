# 香港大嶼山竹篙灣海濱三座度假酒店站上香港地圖地面（決策 1198，2026-12-06）

- `before-after.jpg`：三列分別為（上）海濱維多利亞度假酒店 `hk-resort-hotel-victorian`、（中）探險庭院度假酒店 `hk-resort-hotel-lodge`、（下）現代海濱度假酒店 `hk-resort-hotel-artdeco`。每列左起為接回前（香港 `heights.dat` 64 m 格網 `drawnGround`，45°, 35°）、接回後東南 45°（45°, 35°）、接回後斜低角度（維多利亞／探險庭院 135°, 16°；現代海濱 225°, 25°），確認三棟於海濱斜坡上以對應色票台基（`LANDMARK-PLINTH`）接住低側且無吃土、無下坡懸空。
- `osm-overlay-check.jpg`：工作室 `revision-4` 原版正射疊圖（2.5 px/m，模型軸向 `+X 東 / +Y 北`），紅線為 OSM 建物輪廓，藍線為周邊避讓建物，黃框為港府地政總署 GLTF0 底稿外框。

## 實測數字（DISPATCH-CHECKLIST §5 & §6）

| 地標 id | 港府底稿與座標（`--turn 0`，不加 `--centre`） | 尺幅 X × Y × Z（m） | `drawnGround` 腳底高程（最低–最高／落差） | 台基 `plinth` 與站立高程 | OSM 疊圖與避讓 |
| --- | --- | --- | --- | --- | --- |
| `hk-resort-hotel-victorian` | `10-NE-21A` `B225861878301063C1`（`22.3078093, 114.0438333`） | `286.94 × 155.44 × 40.02` | `5.98–10.04 m`（`4.06 m`，無台基四角最低 `4.01 m`、吃土 `6.03 m`） | `limestoneWarm`，立於 `10.04 m`，台基至 `5.68 m`（吃土 `0.00 m`） | 外框與底稿差 `0.00 m`；壓到 `way/295776702`、`way/295776709`（皆底稿固有 `building=roof`，比底稿多壓 `0.00 m²`） |
| `hk-resort-hotel-lodge` | `10-NW-25B` `B219831875701063C2`（`22.3074309, 114.0382341`） | `206.00 × 195.94 × 27.51` | `6.43–7.63 m`（`1.20 m`，無台基四角最低 `4.84 m`、吃土 `2.79 m`） | `limestoneWarm`，立於 `7.63 m`，台基至 `6.13 m`（吃土 `0.00 m`） | 外框與底稿差 `0.00 m`；壓到 `way/494334772`、`way/553434154`（底稿固有 `building=roof`，比底稿多壓 `≤ 0.29 m²`） |
| `hk-resort-hotel-artdeco` | `10-NW-25B` `B218051890801063C0`＋兩北低翼（`22.3089386, 114.0367144`） | `174.25 × 155.50 × 39.83` | `8.35–9.00 m`（`0.65 m`，無台基四角最低 `7.99 m`、吃土 `1.02 m`） | `concrete`，立於 `9.00 m`，台基至 `8.05 m`（吃土 `0.00 m`） | 外框與底稿差 `0.00 m`；6 條藍線全 `0.00 m²`，最近 `way/295776708` 間隔 `0.32 m` |

- **簡圖說明**：`before-after.jpg` 依香港 `heights.dat`（與 `LayoutOverviewDumpTests/testWriteRegisteredLandmarksOnTheirGround` 相同算法）以正交深度緩衝平塗加單向明暗繪製（JPEG 85），**不是遊戲的 Metal 實機畫面**；不含周邊底圖建物與道路。

本機重畫指令：

```sh
LANDMARK_STANDING_DIR=/tmp/hk-resort-hotels-ground \
LANDMARK_STANDING=hk-resort-hotel-victorian,hk-resort-hotel-lodge,hk-resort-hotel-artdeco \
  swift test --skip-build --filter LayoutOverviewDumpTests/testWriteRegisteredLandmarksOnTheirGround
G=/tmp/hk-resort-hotels-ground
uv run --with numpy --with pillow python3 tools/layout-overview/render.py \
  docs/art/hk-resort-hotels-2026-12/before-after.jpg 3 \
  $G/hk-resort-hotel-victorian-before@45,35 $G/hk-resort-hotel-victorian-after@45,35 $G/hk-resort-hotel-victorian-after@135,16 \
  $G/hk-resort-hotel-lodge-before@45,35 $G/hk-resort-hotel-lodge-after@45,35 $G/hk-resort-hotel-lodge-after@135,16 \
  $G/hk-resort-hotel-artdeco-before@45,35 $G/hk-resort-hotel-artdeco-after@45,35 $G/hk-resort-hotel-artdeco-after@225,25
```
