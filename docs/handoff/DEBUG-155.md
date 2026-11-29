# DEBUG-155（2026-11-29）

## 進度

- 完成（前一張 PR）：155 範圍的程式檢查（沒有找到當機）、main 推送檢查三次紅的原因、DEBUG-154 沒收的項目、熊本市電誤入臺灣捷運體檢的測試修正。
- 完成（這張 PR，分支 `agy/debug-155-fixes`）：
  1. **155 full lane（run 46280325683）Xcode build 警告**：全數 job 皆綠（僅 `Remember that this change passed` 略過）；`Xcode build (iOS Simulator)`（job `141400976030`）log 中 **0 個 Swift／Clang 編譯器警告**（僅有 runner Node deprecation、`appintentsmetadataprocessor`、warm-up launch 與 UI test 執行期 SwiftUI `Environment<Bool>` 警告）。
  2. **收購九州、山陽新幹線變慢**：已定位並修正（詳見下節，完全不更動軌道幾何／縱斷面／`Map3DPlacementAuditBaseline.swift`）。`SharedStationLayoutShinkansenTests` 由 73.474 s 降至 47.660 s（−35.1%，比 #2856 之前 `taut: false` 的 61.540 s 還快），`SharedStationLayoutSanyoTests` 由 106.508 s 降至 64.996 s（−39.0%，比 #2856 之前 89.534 s 還快）。
  3. **時刻表整日體檢紅診斷**：已定位 `hk SIL realistic`（68→129）與 `hk EAL_LMC realistic`（15→24）的精確成因（詳見下節），待協調者決定要調預算（比照決策 1008）或另案調整縱斷面／月台對齊。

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
- **已定位與修正（`agy/debug-155-fixes`）**：
  - 驗證「多試幾次鋪設」假說：追蹤 `buildStepByStep` 後確認，在 `taut: true` 下 `jrkyushu:RK` 於 `alignsPlatforms = true` 時會在 `edge(478)`（博多附近與九州新幹線交會處）報 `trackConflict`，導致 `laidOfferInLanes` 一路退回 `clearingTrack: true`（`.viaducts` 與 `.viaductsAndShared`，單次收購呼叫 4 次 `crossingLevels`）並多試 5 次 `buildStepByStep` 才退到 `alignsPlatforms = false` 成功；原本 `taut: false` 僅試 2 次且完全不會進入 `crossingLevels`。
  - `RealLineLaying.crossingLevels` 原實作對全路網每條邊每 4 m 取點後線性掃描 `path.nearest`（`jrkyushu:RK` 約 3,000 段 × 50,000 點 ≈ 1.5 億次／次呼叫），單是這 4 次呼叫就吃掉本機 macOS 約 15 秒（Linux CI 約 50～60 秒）。
  - 另外在 `buildStepByStep`／GameCore 熱點上：`RailwayNetwork.planBox(of:)` 每次呼叫配置 7 個陣列（每條新幹線收購約 2,600 萬次配置），且 `addEdge`／`addPlatform` 每鋪一條邊就重算一次 `foulingAfterChange`（一條線 ~550 次而非整批一次）。
  - 修正（100% 保持原本幾何、縱斷面與規則不變）：
    1. `RealLineLaying.crossingLevels` 改用 256 m 格網空間索引（保留升冪段號順序，與 `WorldPath.nearest` 結果位元一致）並以邊的 2D 包圍盒先濾掉不交會的邊。
    2. `RailwayNetwork.planBox(of:)` 改為零配置 `min`/`max`。
    3. `RailwayNetwork` 新增批次延後 `foulingSpans` 更新（`beginDeferringFouling`／`endDeferringFouling`），由 `GameWorld.buildTrackEdges` 與 `GameWorld.deferringTrackFouling`（包覆 `RealLineLaying.buildStepByStep` 的鋪軌與月台段，且在 `editTrackAsOne` 失敗丟錯的 probe 上跳過 flush）呼叫，改為整批重算一次。
  - 本機 macOS（`-O`）前後對照：`SharedStationLayoutShinkansenTests` 73.474 s → 47.660 s（−35.1%，比 `taut: false` 的 61.540 s 還快）；`SharedStationLayoutSanyoTests` 106.508 s → 64.996 s（−39.0%，比 `taut: false` 的 89.534 s 還快）。
- 玩家也會感覺到（收購時畫面停住）。「提高熊本跟車時的 fps」串提醒：Chien 155 回報裡有一次 3D 重蓋等了 263 秒，時間和第三次收購重疊，很可能是被收購的運算搶走處理器；這次把收購運算大幅減輕（特別是省掉約 550 次重複 `foulingAfterChange` 與大量 `planBox` 配置），能直接緩解收購期間搶 CPU 的問題。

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

- **南港島綫（68→129）已確認成因（#2856 `taut: true`）**：只關掉 `taut`（其他不動）就會從 129／+7 回到 68／+6。對比 `TIMETABLE_CHECKUP_RUNS=1`：`taut: false` 時 `out of a depot 8`，全 68 班誤點都在早尖峰（07:39–09:48）、**晚尖峰 0 班誤點**；`taut: true` 時 `out of a depot 7`（少出庫 1 班），早尖峰 74 班誤點，且**晚尖峰（17:46–19:49，runs 284–361）多出 55 班誤點**（最長 13 分）。
- **東鐵綫落馬洲（15→24）已確認成因（`1fec9db29`／#2804，決策 1022 `alignsPlatforms = true`）**：`real_platforms.json` 移動了 `上水` 與 `落馬洲` 兩站月台沿線位置；只把 `alignsPlatforms` 關掉就會精確回到 `0／15／0／+7`。
- hk TCL realistic 單獨買在預算內（0／11／1／+6），AEL、DRL、TKL_LHP、hong-kong-simple 整組都綠。
- 還沒決定怎麼收：先例是決策 1008（規則改動讓數字移動時，把預算改成量到的值、逐項寫原因）。南港島綫少 1 班出庫導致晚尖峰連鎖 55 班誤點，東鐵綫落馬洲則屬決策 1022 月台對齊後的自然位移；兩者若改縱斷面或月台都會牽動 `Map3DPlacementAuditBaseline.swift`，交由協調者決定後續。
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
2. **Xcode 警告**：已看 155 full lane（run 46280325683，`Xcode build (iOS Simulator)` job `141400976030`），0 個 Swift／Clang 編譯器警告。
3. **完整 `ci.yml`**：`2f1cc5c` 還沒有；見上。
4. **full lane**：155（run 46280325683）全綠。

## UNVERIFIED

- 熊本市電篩選的效果（每晚體檢）。
- 時刻表整日體檢紅（SIL／EAL_LMC／TCL+AEL+DRL／tymc:A／trtc:BR）的收尾方式（等協調者決定調預算或另開 PR 調縱斷面／月台）。
- 實機、Metal、聲音。
