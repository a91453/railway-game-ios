# SKY-GATE-BRIDGE：關西機場聯絡橋臨空城端的公路高度

關西機場聯絡橋已經做完（決策 2236，派工簡報 #291、#292）。這份只留還沒做的一件。

## 進度

- 做到哪：橋、軌高、公路、測試與決策檔都完成；下面這件還沒有人開始。
- 已驗證什麼：見決策 2236 §10。
- 下一步的第一個指令：在 `Map3DRoadBridgeBuilder.swift` 的 `deckRise(_:at:ground:)` 找出壓低主線的那一筆 `isFloor == false`。

## 問題

臨空城端橋外 130–240 m，往機場的車道從 JR 上方跨過去時太低，列車的上半部會碰到橋面。橋上沒有這個問題，改之前就有，現在比較短（決策 2236 §5 的表）。

## 原因

`Map3DRoadBridgeBuilder.swift` 把相連的公路橋當成一組，組裡任何一處「要從軌道底下鑽過」的上限，會以 5% 的坡度壓到整組。這裡是東側匝道在橋起點前 330 m、右側 65 m 鑽過南海高架，上限約 6.8 m，把主線在 -220 m 的地方壓到 13.1 m；JR 的軌條在那裡是 12.3 m。

`Map3DSkyGateBridge.roadApproach` 已經要求公路在橋前 250 m 就升到 23 m；沒買南海時有效，買了南海就被上面的上限蓋過。

## 怎麼做

1. 上限只壓它所在的那一條匝道，或沿著路走的距離算，不用直線距離。
2. `Map3DRoadBridgeBuilder.swift` 的雜湊被 Android 的 `Map3DRoadEnginesTest` 鎖住，Kotlin 那份要一起改，動 `Android/` 前先請總控核准。
3. 改完看全部地圖的公路立體交叉，不只這裡；`Map3DRoadBridgeTests` 要全過。
