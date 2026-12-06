# 日本輕型車街車組（`jp-kei-cars-2026-12`，決策 1203）

- 來源：私有素材庫 `a91453/railway-assets-private-2` `game-art-previews/docs/art/jp-kei-cars-2026-12/revision-2/`（PR `#1165`），經驗檔 `docs/studio/lessons/jp-kei-cars.md`。
- 模型：
  - `life-keiWagon`（`jp-kei-wagon.glb`，3.40 × 1.48 × 1.76 m，910 面）
  - `life-keiTruck`（`jp-kei-truck.glb`，3.39 × 1.48 × 1.75 m，872 面）
- 預覽圖：`overview.png` 直接解碼 `Sources/GamePresentation/Map3DJapanCarsMesh.swift` 與 `Map3DTaiwanCarsMesh.swift`，以 `tools/layout-overview/render.py` 相同深度緩衝演算法繪製日本雙向道路（含微斜地形）與 `tw-sedan`／`tw-suv` 同比例並排圖。
