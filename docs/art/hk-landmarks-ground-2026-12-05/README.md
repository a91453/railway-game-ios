# 香港舊地標站上地面（決策 798 後記，2026-12-05）

- `convention-centre-before-after.jpg`：會展，左 main（舊模型、腳 3.99 m），右這張單（工作室小修版、站腳下最高地面 6.0 m、石基座）；三個方向，下面是俯視的地面高出地板圖（紅＝被地面吃掉，藍＝由基座填）。
- `central-towers-before-after.jpg`：另外五棟加了基座的（長江、滙豐、中銀、文化中心、中環中心），模型不變，只換站的高度；從腳下地面最低的方向低角度看。

圖是雲端用 numpy 平塗三角形畫的（模型照 `Map3DHongKongLandmarkMeshes.swift` 解碼，地面是測試建出的香港地圖 `drawnGround` 每 2 m 一點，站法照 `landmarkFooting`），**不是遊戲的 Metal 畫面**；顏色是遊戲色票，沒有城市建物、道路與水面高度。
