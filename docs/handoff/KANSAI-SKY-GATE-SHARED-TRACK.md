# KANSAI-SKY-GATE-SHARED-TRACK：關西機場聯絡橋，JR 與南海共用一對軌道

派工簡報 #336，決策 2305（已在 #3733 認領，決策檔還沒寫）。分支 `claude/project-thread-nf3920`。前一個工作階段壓縮 2 次，依決策 1895 停手交接。**還沒做完，不能合併。**

## 進度

- 做到哪：只買南海時，兩軌已經走在 JR 的橋面上；兩家都買時還接不起來。先買 JR 再買南海，會退回旁邊的舊高架（和 main 一樣有假高架）；先買南海再買 JR，**關西機場線會買不下來**（main 上買得到，這是這個分支的退步）。
- 已驗證什麼：Linux 探針實跑 NA、RSNA、NARS 三種順序的購買，數字在下面。沒有跑過任何單元測試，Kotlin 沒編譯過。
- 下一步的第一個指令：`grep -n "let crosses = switch error" Sources/GamePresentation/RealLineAcquisition.swift`，在它前面印出每次重試的 `error` 與相撞那段軌道的兩端高度，再照「卡在哪裡」一處一處修。

## 設計

四條軌道在橋的兩端都是「一家的兩軌在外、另一家的兩軌在內」，所以每一軌各用一組普通道岔接上同方向的那一軌，不必做立體交叉，也不會平面交叉。

- 臨空城：南海第一軌在 JR 第一軌右側 11 m，第二軌在左側 16 m（JR 在 0 與 −5 m）。南海第二軌在車站靠陸地那一側從 JR 底下鑽過（不高於 10.2 m，JR 那裡是 18.4–19.3 m）。
- 橋上：全部走 JR 的線形，軌道高 9.2 m（軌條 10.0 m）。
- 過橋後：南海兩軌先分在 JR 兩側，第二軌再從 JR 上方跨回來（不低於 7.4 m，JR 這時應該已經下到隧道）。
- 關西機場：南海在 JR 右側約 22 m 的相鄰月台。
- 後買的一家當客線，所以宣告兩筆方向相反的 `SharedCorridorSpec`（`nankaiOnKanku`、`kankuOnNankai`）；遙仍然跑在關西機場線上。簡易規則也共用（`sharesUnderSimpleRules`）。
- 有客線在跑的時候，主線不能先拆（`LineRemoval` 原有的規則），這次不改：先拆客線，主線繼續營運。

主要程式：`RealLineLane.Shared`（`OverseasMaps.swift` 的南海空港線）、`RealLineLaying.laysSharedTrack(of:)`、`keptInLane(… shared:)`、`offer(for:)` 裡鋪兩段外擴的區塊、`corridorPlan(… spread:)`、`corridorTurnouts`、`divergesBetweenStations`；`Map3DSkyGateBridge.systems` 改成 JR 與南海都放在橋面高度；`RealLineLeftover.sharingLines` 讓先拆的那家留下的軌道能被接回。

## 量到的數字

只買南海（真實規則）：改前 82 段、2,305,445,828，改後 84 段、2,213,387,767，買完當下 0 死結；整天時刻表還沒跑。沿南海線量，左右是對 JR 第一軌的距離，單位公尺：

| 位置 | 第二軌 | 第一軌 | 軌道高 |
|---|---|---|---|
| 4,400（臨空城） | −15.6 | +11.4 | 14.1 |
| 5,200 | −4.8 | +0.2 | 9.2 |
| 6,000–8,400（橋上） | −4.3 到 +0.7 | +0.7 到 +5.7 | 9.2 |
| 9,200 | −6.8 | +20.2 | 8.1 |
| 9,600 | +16.7 | +32.2 | 7.3 |
| 10,800（機場端） | +34.4 | +37.6 | 1.1 |

改前（main `a98da890`）的整天時刻表，給改後對照。R＝阪和線、S＝關西機場線、H＝遙、N＝南海本線、A＝南海空港線，照購買順序排；全部 0 死結：

| 世界 | 沒發車 | 誤點 | 出庫誤點 | 尖峰最大間隔增加 |
|---|---|---|---|---|
| NA 真實 | 0 | 0 | 0 | 0 分 |
| RSH 真實 | 1 | 34 | 11 | 27 分 |
| RSHNA 真實 | 1 | 34 | 11 | 27 分 |
| NARSH 真實 | 1 | 34 | 11 | 27 分 |
| NA 簡易 | 0 | 0 | 0 | 0 分 |
| RS 簡易 | 13 | 89 | 16 | 19 分 |
| RSNA 簡易 | 11 | 60 | 17 | 16 分 |
| NARS 簡易 | 11 | 60 | 17 | 16 分 |

簡報要求 0 誤點、0 沒發車，但只有 JR 時 main 本來就不是 0（決策 2236 也記過）。改後和這張表比，不放寬預算。

## 卡在哪裡

兩種順序都找得到兩端的岔道位置（NARS：沿關西機場線 4,989 到 9,221；RSNA：沿空港線 2,607 到 6,838），都是鋪下去時被拒絕：`trackConflict`，兩軌交會但高度差不到 8 m。

**先南海後 JR（NARS）**，每次重試撞到的地方不同：

| 重試 | 沿關西機場線 | 南海軌道高 | 關西機場線的高度 |
|---|---|---|---|
| 高架，不清空交會處 | 78–138（日根野，撞阪和線；JR 先買時同樣先撞再靠重試過關） | 40.6 | 39.6–40.5 |
| 高架與共用站一起抬高 | 9,832–9,979（南海第二軌跨回來的地方） | 7.4 到 6.7 | 5.9 到 5.3，要低於約 −0.6 |
| 清空交會處 | 9,114–9,248（機場端岔道，在 9,221 前後） | 8.7 到 8.5 | 7.9 到 7.8 |

要修的有兩件：關西機場線在岔道處的高度要等於它接上的南海軌道，不能差 0.7 m；岔出去之後要在 9,830 之前下到南海第二軌底下。JR 先買時自己就會下去（9,500 是 −1.0 m、9,600 是 −2.2 m），當客線時沒有。共用走廊都失敗後的退路也以 `invalidTrackGeometry` 被拒，所以整條買不下來；退路至少要能買到。

**先 JR 後南海（RSNA）**：撞到的是同一次鋪設中新產生的軌道（1433 號），退回後查不到位置。可能是 JR 被切開後的半段，也可能是南海自己的另一段，還沒確認。JR 在 9,500–9,600 是 −1.0 到 −2.2 m，南海第二軌在那裡要不低於 7.4 m，先查岔道到那裡爬不爬得上去。

最後一次改動讓清空交會處時略過岔道外 200 m 內的並行軌道（`corridorTurnoutBeside`），兩種順序都沒有因此成功，修好後要重看它還需不需要。

## 還沒做

1. 修好上面兩種順序，再跑 RSH、RSHNA、NARSH、拆掉其中一家、拆掉重買、舊存檔載入（軌道不動、不當掉），真實與簡易規則都要。
2. 整天時刻表，和上面的表比。
3. 測試：`KansaiWave2BKeihanNankaiTests`、`TokyoCorridorEngineATests.testKansaisStoreysAndLanesAreLaidAsBefore`（只准空港線的指紋變；現在是遙 `33b301ac1e4390d2`、空港線 `ee733df2dff90b83`）、`Map3DSkyGateBridgeTests`（補只有南海的順序）、`Map3DRinkuGateTowerTests`、`SharedStationLayoutKansaiTests`、`RealLineBoughtAgainKansaiTests`、`KansaiEveryLineDualGroundTests`、`RealLineBundleTests`、`Map3DPlacementAuditKansaiTests`、`Map3DOunaskoskenSiltaTests`（橋面高度現在也給南海，`held.count` 可能不再是 2）。
4. 3D：海上只剩一座橋；臨空門塔大樓每種順序都要站出來；重量決策 2236 §5（臨空城端被壓低的車道，見 `SKY-GATE-BRIDGE.md`，成因就是南海的假高架）與決策 2049 §6（機場站外坡道牆被穿過）改前改後。`Map3DRoadBridgeBuilder.swift` 被 Android 鎖雜湊，簡報不准改；假高架消失後若還需要改，先請總控裁決。
5. Android：Kotlin 對應的第一版已寫在 `RealLineJoiningEngine.kt`、`OverseasMapsEngine.kt`、`RealLineAcquisitionGeometry.kt`、`RealLineAcquisitionLaying.kt`、`RealLineAcquisitionRebuild.kt`，沒有編譯過。Swift 定案後才更新 `RealLineAcquisitionEngineTest`、`HighSpeedDemoAndJoiningEnginesTest`、`OverseasAndOvertakeLoopEnginesTest` 的雜湊，並補 Kotlin 測試。在那之前這三個測試一定紅。
6. 海面、臨空城、關西機場三處的改前改後圖，標明是 Linux 預覽。
7. `docs/decisions/2305.md`、決策 2049、2236、1349 的補註、`SKY-GATE-BRIDGE.md`、`WhatsNewNext/new/` 小卡（含日文）。
8. `doc_numbers.py --check`、`check_terms.py --check`、介面守則檢查，再請總控審。

存檔版本 131、golden schema 79 不動，GameCore 沒有改。要改 GameCore 時先停下來附數據請總控裁決。

量測用的探針（購買、匯出軌道、跑整天時刻表）與被拒紀錄沒有放進這個分支，交給總控一份，接手的人向總控拿。
