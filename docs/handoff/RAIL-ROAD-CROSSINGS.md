# RAIL-ROAD-CROSSINGS：鐵路道路交會處的高度落差（道路盤點計畫第 2b 階段）

## 進度

- 2026-11-29：規劃4 工作串「修鐵路道路交會處高度落差」，分支 `claude/project-thread-flr7ac`，登記 #2878。這一串壓縮兩次，照規則停手，剩下的交給下一串。
- **做完**：
  - #2887：`main` 從 #2882 起紅的 `Map3DSuspensionBridgeTests.testASceneAmidTheSpanHoldsItsCables`（決策 391 的補正：纜索吊著的橋面不分層）。
  - D3 高架墩不落在車道上（決策 1052，`Map3DPierRoads.swift`、`addPiers(_:of:)`）。木柵 11 → 0、新光路 25 → 0、黃竹坑 5 → 0、烏日 7 → 0。
- D5 的平面段（決策 1055，下一串做的，見下面 D5）。
- **沒做**（下面各有量到的數字與想好的做法；評分在 assets-2 `docs/priorities/RAIL-ROAD-CROSSINGS.md`）：D5 市電與路面共面、D4 路從軌道下過的淨空、D6 路面切到月台、#2882 留下的支路高差、青馬大橋下層車道。
- 存檔版本、golden schema、GameCore、fixture：都沒動。決策 1052 已用。

## 怎麼量

臨時量測檔放在專案共用檔 `/mnt/project-files/rail-road-crossings/ZZCrossingProbeTests.swift`（不進 repo）。複製到 `Tests/GamePresentationTests/`，建好後用環境變數指定地點：

```sh
PROBE_MAP=taiwan PROBE_BUY=trtc:BR PROBE_AT="muzha:24.99802:121.57435;xinguang:24.99870:121.58023" \
  swift test --skip-build --filter ZZCrossingProbeTests/testProbe
PROBE_MAP=hongkong PROBE_BUY=hkmtr:SIL PROBE_AT="wch:22.24786:114.16933" ...
PROBE_MAP=taiwan PROBE_BUY=ntdlrt:V PROBE_AT="danhai:25.18910:121.43300;binhai:25.19800:121.43000" ...
PROBE_MAP=rovaniemi PROBE_BUY=vr:KJA,vr:MUL PROBE_AT="valtatie4:66.49696:25.71516" ...
PROBE_MAP=fukuoka PROBE_START=2 PROBE_BUY=kumamotocity:A,kumamotocity:B PROBE_TOGETHER=1 \
  PROBE_AT="karashima:32.80254:130.71183;suido:32.80290:130.70700;kumamoto-eki:32.78970:130.68996;tasaki:32.78591:130.68880" ...
```

它照場景的順序建到 `addViaducts()`，印 D3（墩在車道上）、D5（軌道沿著路時軌面和路面差多少）、D4（路在高架下淨空不到 4.6 m）、D6（月台上有路面）、`PROBE MEET`（地面路穿過地面軌道、12 m 內沒有平交道）。最後兩項（`meets`、還沒買的高架的 D4）寫了但還沒跑過。

三件量的時候才知道的事：

1. **盤點的數字混著「還沒買的實景」和「買下的線」。**買下的線高度存在存檔裡（要在畫的時候修，舊存檔才看得到）；還沒買的實景高度是建場景時 `TrackRise` 算的（`Map3DRealTrains.swift` 約 737～777 行）。兩邊要分開修。
2. **熊本的底圖在地圖包 `MapPacks/fukuoka-kumamoto/`**，要用 `OverseasGround.baseMaps`（複數）全部載入；只拿第一個會得到 0 條路。量測檔已改，但熊本還沒重量。
3. **路基（決策 865）在畫任何軌道之前就算好**（`roadBed(of:)`），所以「讓路去配合軌道」只能用已經知道的軌道（`trackCover`，買下的線）；還沒買的實景是之後才畫，只能反過來讓軌道配合路。

## 沒做的

### D5 市電、輕軌的軌面和路面共面（盤點 38 處，全在熊本）

**平面段做完了**（決策 1055，規劃4 工作串「修完鐵路道路交會處剩下四項」，分支 `claude/project-thread-4y94gb`）：嵌入式軌道在車道裡順著路走的地方，路基填到軌頂（路讓軌），登記 `Map3DCrossings.Kind.tramOnRoad`；還沒買的實景反過來取路面高度。熊本買下 A、B 兩線，差超過 0.05 m 的取樣點：辛島町 378 → 158、水道町 494 → 112、熊本站前 357 → 187、田崎橋 142 → 20。

**剩下兩種，都沒做**：

1. **市電過河的橋**。馬路的橋面在 19～20 m，市電留在地面 15 m，從橋面和引道下面鑽過去：辛島町東側大甲橋（32.8019,130.7141 一帶，差 2～5 m）、熊本站東側白川橋（32.7925,130.6933 一帶，差 3～8 m）、水道町南側坪井川的橋（32.7985,130.7046，差 6.5 m）。量測檔裡是負的大數字、路面種類寫 `deck` 或被引道抬高的 `roadbed`。想法：橋面（`bridgeDecks`，決策 391）上有嵌入式軌道順著走時，橋面高度取軌頂；或收購時讓市電在這幾段上橋。
2. **縱斷面沒貼著路面**。軌道比地面高 1.5～2.5 m（水道町西側 32.8037,130.7092，33 個取樣點），或在地面下被當成路塹、橫街架橋跨過去（辛島町、水道町場景「跨過路塹」148 筆，熊本站前 48 筆）。淡海輕軌的地面段也是這一種（高 8 m 當路堤、低 2 m 當路塹）。要改收購時路面電車的鋪法（`TrackRise`：路面電車貼著地面，不拉平），舊存檔要重買才看得到；動之前和「坡度上限」那一串（#2886）對過。

量測檔多了兩樣：D5 印落差的分布（0.25 m 一格），`PROBE_REAL=1` 把還沒買的實景地面軌道也算進 D5。熊本還沒買的市電在量測場景裡沒有畫出地面軌道（`realSurfaceLines` 是空的），所以實景那一半只有 `streetTop` 的單元測試。

### D4 路從軌道下過要有 4.6 m（盤點 6 處：羅瓦涅米 Valtatie 4 0.17 m、香港警校道、熊本 3、台灣十分寮橋）

- 黃竹坑（買下南港島綫）：3 處三級道路在自己的路基上（約 30 m，地面約 14 m），從高架梁下 1.06～1.60 m 穿過。`roadMeetsTrack` 判成 `.underViaduct` 之後什麼都不做；要讓路基在高架下不填到梁底下 4.6 m 以內（路基的 `holds`）。
- 羅瓦涅米買下 `vr:KJA`、`vr:MUL` 後沒有量到淨空不足（判定：高架下 14、路塹上 2、並行 4）。盤點的 Valtatie 4 應該是還沒買的實景：地面軌道平面穿過幹道、沒有平交道（幹道不設平交道）。量測檔的 `PROBE MEET` 就是找這個。
- 想好的做法：`addJoins` 遇到快速道路或匝道和買下的地面軌道平面相交（`.level`）時，照 `.overEmbankment` 把路抬過去；還沒買的實景因為路已經鋪好，只能在 `TrackRise` 的 `levels` 讓軌道讓。
- 驗收：Valtatie 4 單元測試；D4 量到 0。

### D6 路面切到月台或站房（盤點 11 處）

沒開始。量測檔的 D6 在木柵、新光路量到 0，要到盤點列的地點量。

### #2882 留下的支路高差（`Map3DInterchangeTests` 的門檻 370）

沒開始。引道現在沿彎道一路下坡，碰到的支路照決策 607 留在地面，兩者相差 0.5～4.5 m 的地方從 257 增加到 370（決策 391 的 ROAD-STACK-RAMP 一節）。這是路對路，不是路對軌。

### 青馬大橋的下層車道

#2887 讓它回到 #2882 以前：下層兩條車道和上層畫在同一個高度（護欄從上層路面冒出一點）。要畫成真的上下兩層，懸索橋的橋面要自己有兩層（決策 869 的 `suspendedDeck` 只取最高的路）。另外，「哪些橋片算同一座橋面」會隨場景範圍變（橋片只在端點相接時），其他雙層橋在分塊場景也可能有同樣的不一致，沒有查。

## UNVERIFIED

- 門型墩、靠邊墩在實機上的樣子沒有截圖。
- 熊本、羅瓦涅米的墩沒有逐一重量。
