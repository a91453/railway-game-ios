# 玩家的遊樂園（決策 398 補記，2026-11-29）

`before-after.jpg`：左起改前（決策 398：EstateKit 的大門、摩天輪、旋轉木馬、城堡、水上館、天文館六件散在廣場上）、改後 A 組（藍飛車、紅帳篷）、改後 B 組（紅褐飛車、藍帳篷）、改後的遠景版（A 組）。都從正面（大門）偏 20°、俯 40° 看，四格的地塊同樣 110 m，大小可以直接比。改前的屋頂畫成決策 398 四色中的第一色。這是 Linux 上用遊戲排好的網格畫的簡圖（平塗、有深度緩衝，`tools/layout-overview/`），**不是遊戲畫面**。

重畫：在改後的 commit 跑

```sh
LAYOUT_OVERVIEW_DIR=<dir> swift test --skip-build --filter LayoutOverviewDumpTests
python3 -I tools/layout-overview/render.py raw.jpg 4 <old>/amusementPark-0.bin@20 \
    <dir>/amusementPark-0-0.bin@20 <dir>/amusementPark-0-1.bin@20 <dir>/amusementPark-0-0-far.bin@20
```

`<old>` 是改前的網格：在改後的 commit 暫時拿掉 `placedKitLayouts` 裡 `park = studio` 那一行，同一個測試寫出的 `amusementPark-0.bin`（沒提交）。再在上面加一列標字、縮成 2/3，存 JPEG 品質 85。

模型、七向圖、和照片的並排圖在素材庫 `a91453/railway-assets-private-2` 的 `game-art-previews/docs/art/estate-amusement-park-2026-11/revision-4/`。
