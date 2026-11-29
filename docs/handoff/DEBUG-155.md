# DEBUG-155（2026-11-29）

## 進度

- 完成：155 範圍的程式檢查（沒有找到當機）、main 推送檢查三次紅的原因、DEBUG-154 沒收的項目、熊本市電誤入臺灣捷運體檢的測試修正（這個 PR）。
- **沒做完，交給下一位（Antigravity）**：下面「收購變慢」與「時刻表整日體檢紅」兩節。兩件都已二分到 #2856（決策 1045 後段：所有收購的真實路線改成拉直的縱斷面），還沒修。雲端這週額度用完，所以停在這裡。
- 還沒看：155 的 full lane（ios-build run 46280325683，`2f1cc5c`，11-29 15:46 UTC 開的，寫這份時還在跑）與它 build job 的 Xcode 警告；`2f1cc5c` 沒有一輪完整的 `ci.yml`（今晚每晚那輪會跑）。

---

- 派工：協調者（155 發版後例行的除錯）。雲端 Linux，分支 `claude/project-thread-2rcabq`。
- 範圍：154→155（`1f5ef1a1..2f1cc5c89`，first-parent 53 個合併；`Sources/` 與 `RailwayGameApp/` +13,054／−4,110 行）。
- GameCore、存檔版本、golden schema、決策號都不動。這個 PR 只改一個測試的篩選條件與這份交接。

## 收購九州、山陽新幹線變慢（CIOPT-20 轉來）：二分到 #2856，沒修

同一台機器、單獨跑 `SharedStationLayoutShinkansenTests/testKumamotoToShinMinamataStandsBesideHakataKumamoto`：

| commit | 秒 |
|---|---|
| `1c69576`（#2856 之前） | 131（量的時候另有一支測試在收尾，可能略高估） |
| `74485e0`（#2856） | 213 |
| `953f356`（#2881） | 209 |
| `2f1cc5c`（155） | 253 |

- 所以主因是 **#2856**（`RealLineAcquisition.swift` 的 `laidRise` 對每條收購的線傳 `taut: true, held: depotTurnouts`），不是 CIOPT-20 猜的 #2875 或 #2886。CIOPT-20 寫「74485e0 還不慢」和這裡量到的不合，以這裡並排量的為準。`953f356` 之後還多約 20%（#2874、#2886 之後），沒有再分。
- 在 `2f1cc5c` 用 gdb 取 16 次堆疊：全部在 `RealLineLaying.buildStepByStep` 裡。約 9 次在 GameCore `buildTrackEdges`／`buildTrackEdge`（`RailwayNetwork.foulingAfterChange`、`firstConflict`→`TrackClearance.isClear`、`firstTooClose`→`TrackSpacing`），約 5 次在 `GameSession.readLand(roundStationsOf:)`→`GameWorld.expandLand`（`cityBuildingSide`、`Building.fitting`、`CityBuildings.append`），1 次在 `readGround`。**沒有一次在算縱斷面（`TrackRise`）或坡度接力**，所以不是拉直本身慢。
- 還沒驗的假說（下一步先做這個）：拉直後的高度讓出價時多試了幾次鋪設。`offer` 會在世界的副本上 `build`（`RealLineAcquisition.swift` 約 1421、1443、3067 行，`RealLineRing.swift` 384 行），一次不成就換一種再鋪；每次都是整條 `buildStepByStep`。在 `buildStepByStep` 進出各印一行（成功或丟哪個錯），比 `1c69576` 與 `74485e0` 的次數。次數一樣的話，再比兩邊鋪出的節點、邊數與高架／隧道邊數（結構不同會讓淨空與間距檢查變貴）。
- 玩家也會感覺到（收購時畫面停住）。「提高熊本跟車時的 fps」串提醒：Chien 155 回報裡有一次 3D 重蓋等了 263 秒，時間和第三次收購重疊，很可能是被收購的運算搶走處理器；修這個時請在 PR 提一句。

## 時刻表整日體檢紅（決策 844）：大多二分到 #2856，沒修

11-28 每晚那輪（run 46199050907，`74485e0`）五組紅四組。在 `2f1cc5c` 本機重跑（`TIMETABLE_CHECKUP=1 TIMETABLE_CHECKUP_RULES=… TIMETABLE_CHECKUP_ONLY="<名字>"`，直接跑 `.build/debug/GamePresentationTests-test-runner GamePresentationTests.TimetableCheckupFullTests`）數字一樣，所以是確定的、不是機器差異。沒發／誤點／出庫誤點／尖峰差：

| 世界 | 預算 | `1c69576` | `74485e0` | `2f1cc5c` |
|---|---|---|---|---|
| hk SIL realistic | 0／68／0／+6 | 0／68／0／+6 | 0／129／0／+7 | 0／129／0／+7 |
| hk EAL_LMC realistic | 0／15／0／+7 | 0／24／0／+7 | 0／24／0／+7 | 0／24／0／+7 |
| hk TCL+AEL+DRL realistic | 0／11／1／+5 | 0／15／1／+7 | （沒量完） | 0／15／3／+10 |
| tymc:A realistic | 1／5／2／+4 | 1／6／3／+5 | （沒量完） | 2／6／2／+8 |
| tymc:A simple | 13／92／9／+31 | 沒量 | 沒量 | 5／123／8／+32 |
| trtc:BR realistic | 0／149／0／+7 | 沒量 | 沒量 | 0／159／0／+10 |
| taiwan ntdlrt:V+ntdlrt:VB simple | 0／1／0／+7 | 沒量 | 沒量 | 每晚那輪 0／4／2（本機沒重跑） |

- **南港島綫（68→129）是 #2856**：`1c69576` 還在預算內，`74485e0` 就是 129。
- **東鐵綫落馬洲（15→24）在 #2856 之前就壞了**，機場三綫與桃園機捷也有一部分是。預算是 `f1da01c` 量的（決策 1008），上一輪完整體檢是 11-27 的 `1ed26fd`，之後到 `1c69576` 沒有一輪體檢（DEBUG-154 找到每晚那輪被跳過，#2855 修）。這一段要另外二分 `1ed26fd..1c69576`；先看動到鋪線或派車的幾張：`f196b62`（車站放到軌道經過的地方）、`1fec9db`（月台對準 OSM，決策 1022）、`9bc9d03`（TICK-HOLDERS-BY-CLAIM）、`52778f5`（決策 1038、1039）、`5f2ffb4`（#2853，高速線縱斷面）。東鐵綫一次只要 9 秒，適合拿來二分。
- hk TCL realistic 單獨買在預算內（0／11／1／+6），AEL、DRL、TKL_LHP、hong-kong-simple 整組都綠。
- 還沒決定怎麼收：先例是決策 1008（規則改動讓數字移動時，把預算改成量到的值、逐項寫原因）。但南港島綫誤點近兩倍，建議先看是哪一段變慢（拉直後某段坡度變陡、限速變低？）再決定是修縱斷面還是改預算；不要直接改預算讓它綠。
- 二分用的做法：另開一個 worktree 各自 `.build`，換 commit 後 `swift build --build-tests` 約 3～10 分鐘；`swift test` 會搶同一把鎖，直接跑 test-runner。

## 熊本市電誤入臺灣捷運體檢（這個 PR 修）

`TimetableCheckupFullTests.testTaiwanMetroLines` 的篩選沒有排掉 `kumamotocity:`（154 的 #2840 上架時漏的），所以每晚把熊本市電 A、B 各自單買在遊戲用的圓形地圖上玩：A 對著全零的預算紅（simple 0／24／5／+17、realistic 0／19／5／+8），B「這條線的列車晚上沒有地方停」。兩條本來就由 `fukuoka kumamotocity:A+B` 一起體檢。改：篩選加 `!$0.hasPrefix("kumamotocity:")`。本機只驗過編譯（見 PR），完整體檢要看每晚那輪。

## main 推送檢查三次紅

- `abda3e7`（#2882）、`157228e`（#2883）：`Map3DSuspensionBridgeTests.testASceneAmidTheSpanHoldsItsCables` 一支失敗，#2887（`fd9a8fd`）已修。
- `16bf1e9`（#2889）：完整 tier 的 `rest-1` 到 30 分被取消，不是測試失敗（`BoughtLineGroundTests` 256 s、`Map3DPlacementAuditTests` 147 s、`RealLineGradeCapTests` 104 s）。已把數字交給 CIOPT-20。
- `2f1cc5c`（155 的 commit）的 push run 46275781461 綠（presentation tier；`selected-5` 花了 27 分 06 秒，離 30 分很近，也已告訴 CIOPT-20）。

## DEBUG-154 沒收的項目

- `5f2ffb4` 的 full lane（46168070425）：全綠。11-28 每晚 full lane（`74485e0`，ios-build 46202621859）也綠。
- `selected-3` 逾時：CIOPT-19（#2857）已合。
- `head_full_run` 的修正（#2855）：有效。11-28 每晚 `ci.yml`（46199050907）完整跑了，包括體檢（也因此才看到上面的紅）。

## DEBUG 例行

1. **讀新增的程式找當機寫法**：新的都有守住。看過 `Map3DBuses` 的 `laid`、`Map3DScenePlatforms` 的 `curvedIsland`／`turns`、`RealLineDepot` 的 `within`、`Map3DRoadBridge`、`Map3DHongKongLandmarks` 的 `models[true]!`（固定兩鍵）、`Map3DGeometry.addRibbon` 的 precondition、`RealWorldDemoGround` 的 `taut`（距離嚴格遞增才除）、`Map3DRealBuildings.lowestGround`、`Map3DCablewayClearance`、`Map3DAircraft`。
2. **Xcode 警告**：沒看（等 155 full lane 的 build job）。
3. **完整 `ci.yml`**：`2f1cc5c` 還沒有；見上。
4. **full lane**：155 那輪還在跑。

## UNVERIFIED

- 熊本市電篩選的效果（每晚體檢）。
- 收購變慢的「多試幾次鋪設」假說。
- 155 full lane、Xcode 警告、實機、Metal、聲音。
