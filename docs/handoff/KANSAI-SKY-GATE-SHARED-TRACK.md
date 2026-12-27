# KANSAI-SKY-GATE-SHARED-TRACK：關西機場聯絡橋，JR 與南海共用一對軌道

派工簡報 #336、#338，決策 2305（已在 #3733 認領，決策檔還沒寫）。分支 `claude/project-thread-v486gw`，接替 #4386（那張不合併）。這個工作階段也壓縮了 2 次，依決策 1895 停手交接。**還有一個退步沒修（先南海後 JR 時兩條線都刪不掉），測試、Android、3D 量測與文件也還沒做完，不能合併。**

## 進度

- 做到哪：兩種購買順序都買得到、都共用同一組雙軌；接不上時兩種順序也都買得到。先南海後 JR 時，關西機場線與空港線互相擋住、都不能刪，見「先修這個」。Kotlin 對應已改寫，**一次都沒編譯過**。
- 已驗證什麼：Linux 探針實跑 12 種購買組合、4 個整天時刻表（下面有數字），0 死結。這些都是探針量的，單元測試的結果以 PR 說明為準。
- 下一步的第一個指令：`grep -n "func passes" -A 20 Sources/GamePresentation/RealLineJoining.swift`，照「先修這個」改好，再跑 `swift build --build-tests -Xswiftc -warnings-as-errors -j 3` 與 `swift test --skip-build --filter KansaiSkyGateSharedTrackTests`。

## 先修這個：先南海後 JR 時，兩條線都刪不掉

最後一版的 NARS（真實與簡易規則都一樣）：刪關西機場線時說「請先刪除南海空港線」，刪空港線時又說「請先刪除關西機場線」。main 上兩條都刪得掉；這個分支較早的一版（v7）先刪關西機場線也可以，是後來改岔道位置之後才出現的。RSNA 沒有這個問題。

- 已確認：存下來的世界裡，兩條線的月台設定都沒有用到對方的軌道。所以擋住的不是 `lineRunning(onTrackOf:in:)` 的前半段，是後半段的 `passes`。
- 推測（還沒證實）：兩筆宣告方向相反，所以主線也會被當成客線問一次。`passes` 找的是「從自己的月台到下一站」的路，下一站的哪個月台都算，南海就可能找到開進 JR 月台的路，經過 JR 的軌道。
- 建議的修法：`passes` 的終點只算這條線自己的月台（`own` 裡的）。改完要確認原本靠它擋下的路線仍然擋得住：跑 `SharedStationLayoutTests`、`RealLineBundleTests`、`RealLineJoiningTests` 與所有用到 `lineRemovalRefusal` 的測試。
- `KansaiSkyGateSharedTrackTests.testTheSecondIsRemovedAndBoughtAgainOntoIt` 有測 NARS 刪掉後買的那條，修好前應該會紅。

## 設計

四條軌道在橋的兩端都是「一家的兩軌在外、另一家的兩軌在內」，所以每一軌各用一組普通道岔接上同方向的那一軌，不必做立體交叉。

- 臨空城：南海兩軌在 JR 第一軌的 −15.9 與 +11.1 m，軌道高 14.0 m。
- 橋上（沿線約 5,300–8,900 m）：只有一對軌道，走 JR 的線形，軌道高 9.2 m（軌條 10.0 m）。
- 過橋後：南海第二軌在約 9,750–9,950 m 從 JR 上方跨回來（南海 7.4 m，JR −1.8 m）。
- 後買的一家當客線，所以宣告兩筆方向相反的 `SharedCorridorSpec`（`nankaiOnKanku`、`kankuOnNankai`）；遙仍然跑在關西機場線上。簡易規則也共用（`sharesUnderSimpleRules`）。
- 有客線在跑的時候主線不能先拆（`LineRemoval` 原有的規則），這次不改。

要看懂這些改動，先讀這幾處：

| 位置 | 做什麼 |
|---|---|
| `RealLineLaying.laidOfferOnceClear` | 先只試共用。不成就在一份沒有列車的副本上再試：副本接得上，代表是列車壓在岔道位置，用既有文字請玩家等列車通過；副本也接不上，才照一般鋪法 |
| `corridorTurnoutNodes`、`isOnlyAtNodes` | 岔道優先放在主線既有的節點（140–380 m 內），避開貼著走的軌道 |
| `RealLineLane` 的 `besideHost` | 真的不能共用時改鋪在旁邊（關西機場線在南海左側 25 m），不再以 `invalidTrackGeometry` 被拒 |
| `keptToOwnPlatforms(_:stops:on:in:)` | 終點站列出自己公司的另一個月台。少了它，南海的車會停進 JR 的月台，整天誤點變成 2／53／11 |
| `RealLineBundle.on(_:)` | 換世界重算時要連 `lanes`、`trackLevels` 一起帶過去 |

容易踩到的一點：`RealLineLayingWork` 只用「買哪條線」當快取的鍵，不看是哪個世界。換了世界一定要用 `on(world)` 開新的，不然會拿到舊世界的拒絕理由。

## 量到的數字

R＝阪和線、S＝關西機場線、H＝遙、N＝南海本線、A＝南海空港線，照購買順序排。

**購買**（最後一版程式）：真實規則 NARSH、RSHNA、NRSHA、NARS、RSNA、RSH、NA、RS，簡易規則 NARS、RSNA、NA、RS，全部買得成，買完當下 0 死結。RSH 真實與 RS 簡易的整個世界和 main 逐位元組相同，所以沒買南海的玩家不受影響。

| 買什麼 | main 價格（段數） | 改後價格（段數） |
|---|---|---|
| 空港線，先買 | 2,305,445,828（82） | 2,213,346,842（84） |
| 空港線，JR 之後買 | 2,193,810,156 | 1,109,655,332（64） |
| 關西機場線，南海之後買 | 2,384,465,064 | 1,413,579,757（65） |

**整天時刻表**（沒發車／誤點／出庫誤點／尖峰最大間隔增加），全部 0 死結，機場各線與遙都是 0 誤點：

| 世界 | main | 改後 |
|---|---|---|
| RSHNA 真實 | 1／34／11／27 分 | 相同 |
| NARSH 真實 | 1／34／11／27 分 | 相同 |
| NARS 簡易 | 11／60／17／16 分 | 相同 |
| RSNA 簡易 | 11／60／17／16 分 | 11／58／16／19 分 |
| NA 真實 | 0／0／0／0 分 | 相同（較早一版量的） |

RSNA 簡易只有阪和線不同：少 2 班誤點，但和歌山 08:21 的間隔是 18.5 分（main 15.5 分）。這一項變差，請總控看能不能接受；沒有放寬任何預算。前四列是在較早一版量的：NARSH、RSHNA 的最後一版世界和那一版逐位元組相同；簡易規則的兩列沒有再比，要補跑一次。

**接不上時**（用探針強制不准共用）：先 JR 再買空港線 2,178,692,914（68 段）；先南海再買關西機場線 2,396,041,926（85 段），之後遙也買得到。

**白天買**：先南海時，10:16–10:31 每分鐘試買一次關西機場線，約一半的時刻買得成，其餘最多等 5 分鐘。先 JR 時，空港線 07:00 買得成，07:01–07:14 每分鐘都請玩家等候，07:15 又買得成。連等 14 分鐘偏長，要不要縮短請總控看。

**拆掉重買**（最後一版）：

| 世界 | 做什麼 | 結果 |
|---|---|---|
| RSNA 真實 | 拆空港線再買；兩條都拆，再照兩種順序買 | 都成功 |
| RSNA 簡易 | 兩條都拆，先買空港線 | 成功 |
| RSHNA 真實 | 拆空港線再買 | 成功 |
| main 存檔 NA | 拆空港線再買，接著買阪和線、關西機場線 | 成功 |
| main 存檔 RSHNA | 拆空港線再買 | 成功，改成共用 |
| main 存檔 NARS | 兩條都拆，先買空港線 | 成功，改成共用 |
| NARS 真實、簡易 | 先拆關西機場線 | **被拒，兩條都拆不掉** |

已知一種邊角：main 時買的 NARS 存檔，兩條都拆、先買關西機場線再買空港線，空港線會鋪在旁邊而不共用，和 main 一樣（較早一版量的）。

## 還沒做

1. **Swift 測試**：新的 `KansaiSkyGateSharedTrackTests`（4 項）與改過的 `Map3DSkyGateBridgeTests` 要實跑。另外要跑 `TokyoCorridorEngineATests`（只准空港線的指紋變；現在是遙 `33b301ac1e4390d2`、空港線 `ee733df2dff90b83`，另有一份共用月台的清單）、`Map3DRinkuGateTowerTests`、`SharedStationLayoutKansaiTests`、`SharedStationLayoutAirportLinesTests`、`RealLineBoughtAgainKansaiTests`、`KansaiEveryLineDualGroundTests`、`RealLineBundleTests`、`Map3DOunaskoskenSiltaTests`（`held.count` 可能不再是 2）、`Map3DPlacementAuditTests` 的關西部分、`KansaiWave2BKeihanNankaiTests`、`KansaiHanwaKankuTests`、`RealLineJoiningTests`、`RealLineLaneRoundTripTests`、`RealLineQuadTrackTests`、`RealLineLayingPreferenceSweepTests`、`WhatsNewTests`。
2. **Android**：先編譯改過的五個 Kotlin 檔（`RealLineJoiningEngine.kt`、`HighSpeedDemoEngine.kt`、`RealLineAcquisitionGeometry.kt`、`RealLineAcquisitionLaying.kt`、`RealLineAcquisitionOffers.kt`）。再更新鎖 Swift 雜湊的測試：`HighSpeedDemoAndJoiningEnginesTest`、`RealLineAcquisitionEngineTest`、`OverseasCatalogLinesTest`、`ExplorationBountySpecTest`、`OverseasAndOvertakeLoopEnginesTest`、`KansaiWave3AWiringSpecTest`、`KansaiWave3JRWiringSpecTest`、`TrainAppearanceOverrideEngineTest`、`TaiwanBranchThroughSpecTest`，每個檔有原文與去掉註解空白兩個值。`HighSpeedDemoAndJoiningEnginesTest` 的 `corridors` 對照值會變，因為多印兩筆宣告；更新前先拿掉那兩行，確認其餘算回舊值。最後補岔道、坡度、終點月台的 Swift／Kotlin 對拍。Kotlin 的規劃從不鋪共用走廊，所以沒有搬 `laidOfferOnceClear`，決策檔要寫明。在這之前 Android 的測試一定紅。
3. **3D**：海上只剩一座橋、臨空門塔大樓每種順序都站出來；重量決策 2236 §5（main：只有 JR 時 36 m、兩家都買 156 m 的軌道上方有車道占到列車空間）與決策 2049 §6 改前改後。量測用的暫時測試已寫好，沒有編譯過，和探針放在一起。`Map3DRoadBridgeBuilder.swift` 被 Android 鎖雜湊，不准改。
4. 海面、臨空城、關西機場三處的改前改後圖，標明「Linux 預覽」。
5. `docs/decisions/2305.md`（五個角度、參考查核），決策 2049、2236、1349 與 `SKY-GATE-BRIDGE.md` 的補註，`WhatsNewNext/new/` 小卡（含日文）。
6. `doc_numbers.py --check`、`check_terms.py --check`、介面守則檢查、CI 全綠，再請總控審。做完後刪掉這個檔。

平地規則沒有量過。實機畫面沒有看過。存檔版本 131、golden schema 79 不動，GameCore 沒有改；要改 GameCore 時先停下來附數據請總控裁決。

探針、除錯補丁、3D 量測用的暫時測試與全部紀錄沒有放進這個分支，向總控拿（資料夾 `handoff-336`，這一輪的在 `v486gw`）。
