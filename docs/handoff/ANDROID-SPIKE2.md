# ANDROID-SPIKE2

## 進度

- 做了什麼：Android App 殼（`Android/`，Compose＋MapLibre Android 13.8）經 JNI 與 `@c` C 介面（`Sources/GameCoreC`、`Sources/GameCoreJNI`）跑 GameCore；機場捷運的存檔在地圖上照班表跑。決策 1117，PR #3049。
- 已驗證：CI 建的 APK 在 Mac 的 arm64 模擬器 Android 13 與 17 開得起來，底圖、山影、軌道、站名、32 列車都對（截圖在 `Android/screenshots/`）；每 ABI 的 `.so` strip 後 24 MB，16 KB 對齊。
- 下一步的第一個指令：`gh run download <android-probe 的 run> -n railway-game-android-debug-apk`，照 `Android/README.md` 裝。

## 交接

- 派工單：作者 2026-12-03 在 Mac 本機交辦（claude-max 工作單 3），分支 `claude/android-spike2`。存檔版本、golden schema、GameCore 的規則都沒動；`Package.swift` 多了 `GameCoreC`、`GameCoreJNI` 兩個 target 與 `GameCoreCTests`。
- 還留下什麼（評分在決策 1117「下一步」，請規劃串寫進 `docs/priorities/`；這個 session 不能推私有庫）：
  - ANDROID-SPIKE3（3D 第一張圖）。
  - BASEMAP-SEA-BOX：海的方框在 `build_basemap.py` 根治，重出台灣與各地圖包，拿掉 Android 建置的 `sea_box.py` 那一步。
  - ANDROID-PRESENTATION-SIZE、ANDROID-CI-PATHS、ANDROID-REAL-DEVICE。
- 要作者決定的：Mac 的 Android SDK 要不要裝 platform 37.1 與 build-tools 36（本機建 APK 用，JDK 已有 `openjdk@21`；這張的 APK 都由 CI 建）、正式套件名與簽章、swift-java。
- UNVERIFIED：實機、16 KB 分頁的模擬器、x86_64 模擬器上跑 App；iOS 同一份存檔的每 tick 時間（沒量，無從比較）。
