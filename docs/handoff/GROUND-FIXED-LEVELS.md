# GROUND-FIXED-LEVELS（單 D：定高區與場景邊界接縫）

規劃4 工作串「修定高區與場景邊界接縫」，分支 `claude/project-thread-rigbrd`，決策 1054。存檔版本、golden schema、GameCore、fixture 都不動。派工單：`a91453/railway-assets-private-2` `docs/audits/all-objects-height-placement-2026-11-29/PLAN.md` 單 D（O13）。

## 做了什麼

- 新檔 `Sources/GamePresentation/Map3DSurfacesLevels.swift`：`Map3DFixedLevels`（`state.levels`）。一塊定高區 = 種類（水／地面）＋ 64 m 格 ＋ 高度規則（一點同高、兩點平面、多點沿線）。`Builder.fix(_:)` 登記，地面的角直接照它定（`groundCorner`、`ground(x:y:)`、`steadyGround` 同一條 `settledCorner`）。
- `Map3DGroundGrid`：場景範圍外的角改用場景同一條公式（定高區 → 決策 737 抹平 → 世界高程）。五個山坡地點邊界外的落差從 3.00 m 降到門檻 0.05 m 以內（`Map3DGroundGridSeamTests`，數字在決策 1054）。
- **這張單沒有登記任何定高區**，沒登記時場景和改前一樣（場景 digest 對照在 PR 描述）。

## 還留下什麼（給後面的單）

- 單 G（機場）：每條跑道登記 `Level.sloping(.ground, cells:, from:, to:)`，跑道先於滑行道、停機坪；鋪面要嚴格在平面上就讀 `fixedLevel(at:)`。
- 單 H（水域）：海 `Level.flat(.water, cells:, height: 0)`、湖一片一個高度、河 `Level.along`；海先登記。
- 單 I、J、飛機、渡輪：執行期讀 `scene.drawnGround.fixedLevel(x:z:)`。
- 登記要在任何東西讀地面之前（和 `levelGround` 同一個時機）；分開建的相鄰場景要用同樣的順序登記同種類的定高區，共用的角才會一樣。
- 定高區的格比場景範圍大時，範圍外的部分由快照照同一條規則回答（測試 `Map3DSurfacesLevelsTests` 有一格跨邊界的例子）。

## UNVERIFIED

- iPhone 上實際看公車、飛機過場景邊界不跳：這裡沒有 Simulator，只有 Linux 上的數字。
- 定高區登記後的畫面（跑道、水面）：這張沒有登記，要等單 G、H。
