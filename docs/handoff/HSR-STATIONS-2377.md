# HSR-STATIONS-2377：高鐵彰化、雲林、嘉義三站換 2.0 模型

## 做了什麼

- 分支 `claude/project-thread-2vbckg`，決策 2377，存檔版本（131）與 golden schema（79）沒有動。內容、數字與跑過的測試都在 `docs/decisions/2377.md`。
- 三站改走 `Map3DLandmarkRegistry` 與 `underStationLandmarks`，舊外殼（`Map3DHSRStudioStation`）移除。
- `HighSpeedMiaoliTracks` 改名 `HighSpeedStationTracks`（Swift 與 Kotlin），多了彰化與嘉義兩組數值。
- 這條工作串的上下文已經壓縮 2 次，照規定停手。後面的事由接手的人做。

## 還留下什麼

1. **CI**：Draft PR 開出後的紅綠還沒看。最可能紅的是 iOS／Android 建置與沒有在本機跑的分片。
2. **請總控裁決（已請示，還沒有回覆）**
   - 嘉義大廳用 `--centre` 置中、登記點補回原位（決策 §2）。要改回共用登記點，就得在 `Map3DLandmarkRegistryTests` 開例外。
   - 嘉義的軌道也對齊月台，超出簡報寫的彰化（決策 §3）。不要的話，刪掉 `HighSpeedStationTracks.chiayi`（Swift、Kotlin 各一處與 `all`）、更新三個雜湊鎖；站體會切掉約 2.3%，東月台間隙剩 0.56–0.96 m。
3. **實機**：iPhone 與 Android 的畫面、夜裡的亮度、幀數。
4. 已經買下高鐵的存檔不會重鋪，彰化舊軌道會切到多少沒有量。

## 重跑

- `swift test --skip-build --filter 'Map3DDecision2377StationsTests|HighSpeedStationRailsTests|Map3DLandmarkRegistryTests'`
- 模型有新輪次時：照決策 §1 的參數重轉，再用 `LANDMARK_LOCKS_WRITE=1` 跑 `Map3DLandmarkRegistryTests` 更新鎖檔，並確認只有自己的四個檔變了。
