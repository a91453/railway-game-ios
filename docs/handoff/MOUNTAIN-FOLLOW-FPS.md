# MOUNTAIN-FOLLOW-FPS：豐肥本線阿蘇前駕駛室跟車 10× 掉到 35–47 fps

- 派工：規劃4 雲端串「查山區跟車 fps 偏低」，branch `claude/project-thread-4cwmn6`，決策 1166。
- 存檔版本、golden schema、GameCore、fixture：不動。

## 做了什麼

- 主因：畫面程式邊畫邊讀 UserDefaults（線色、3D 畫質、月台門、節慶），模擬器 Time Profiler 上占主執行緒 50%。
  新增 `SettingsCache`（GamePresentation），四處改讀它（決策 1166）。
- Debug 啟動參數 `-profile-follow-aso`：福岡圖熊本開局（示範模式）、買豐肥本線、跑到列車離阿蘇 6 km，駕駛室跟車、開 3D、10×。
  福岡圖包已在 Debug 包裡，模擬器不用下載。錄法：`xcrun xctrace record --template 'Time Profiler' --device <模擬器 UDID>
  --all-processes --time-limit 30s`（用 `--attach <pid>` 在模擬器上會「Cannot find process」），匯出後只留 RailwayGame。
- 報告測試 `MountainFollowCostReportTests`（`MOUNTAIN_FOLLOW_REPORT`、`MOUNTAIN_SCENE_REPORT`、`MOUNTAIN_CAB_REPORT`、
  `MOUNTAIN_LABELS_REPORT`）。

## 還留下的

1. **iPhone 上沒量**（UNVERIFIED）：下一版同一段看面板 main 與 fps。
2. 被 3D 蓋住的 2D 地圖每 tick 仍重算 body 與列車滑行（決策 1166 §4）。
3. FOLLOW-FPS-SWIFTUI（跟車列、標籤、司機列每 tick 重排）照舊。
