# Android probe（決策 1103、1117）

把套件與測試用 swift.org 的 Swift SDK for Android 交叉編譯，在 Android 模擬器上跑存檔、重播、golden 與 3D 模型雜湊鎖。CI 是 `.github/workflows/android-probe.yml`；這裡是在 Mac 上自己跑的方法。

## Mac 上要的東西

- swift.org 的 Swift 6.4.3 工具鏈（`swift-6.4.3-RELEASE-osx.pkg`，裝到使用者目錄：`installer -pkg … -target CurrentUserHomeDirectory`）。Xcode 的 Swift 不能用 Android SDK，兩者版本要完全一樣。用完整路徑呼叫：`~/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin/swift`，不必改 PATH。
- Android SDK for Swift：`swift sdk install <swift-6.4.3-RELEASE_android.artifactbundle.tar.gz> --checksum <swift.org releases.json 的值>`。
- Android CLI（`android`），用它裝 `platform-tools`、`emulator`、`ndk/30.0.16248370` 與 `system-images/android-33/google_apis/arm64-v8a`（另外可裝 `android-37.0`）。
- 讓 SDK 認得 NDK：`ANDROID_NDK_HOME=~/Library/Android/sdk/ndk/30.0.16248370 <bundle>/swift-android/scripts/setup-android-sdk.sh`。
- 模擬器：沒有 JDK 時 `avdmanager` 不能用，AVD 可以手寫 `~/.android/avd/<name>.ini` 與 `<name>.avd/config.ini`（`image.sysdir.1` 指到映像）。要 `google_apis` 映像（`adb root` 才能用）。

## 跑

```sh
T=~/Library/Developer/Toolchains/swift-6.4.3-RELEASE.xctoolchain/usr/bin
$T/swift build --swift-sdk aarch64-unknown-linux-android33 --build-tests -Xswiftc -warnings-as-errors

# 一個放 .so 的資料夾：SDK 的執行環境與 NDK 的 libc++
mkdir -p /tmp/android-libs
cp <bundle>/swift-android/swift-resources/usr/lib/swift-aarch64/android/*.so \
   ~/Library/Android/sdk/ndk/30.0.16248370/toolchains/llvm/prebuilt/darwin-x86_64/sysroot/usr/lib/aarch64-linux-android/libc++_shared.so \
   /tmp/android-libs/

PATH=~/Library/Android/sdk/platform-tools:$PATH tools/android-probe/run-on-device.sh \
  .build/out/Products/Debug-android-aarch64/GameCoreTests-test-runner /tmp/android-libs \
  GameCoreTests.SavedGameTests GameCoreTests.ReplayFixtureTests GameCoreTests.GoldenScenarioTests
```

`GamePresentationTests-test-runner` 同樣跑 `Map3DPortableMathTests`、`Map3DEMU3000Tests`、`Map3DModelPackLockTests`。

## 為什麼要 chroot

測試用 `#filePath` 找 fixture，那是建置時主機上的絕對路徑；Android 的根目錄是唯讀的，建不了 `/Users/...`。`mkroot.sh` 在 `/data/local/tmp/hostroot` 建一個 chroot（綁進 system、apex、dev、proc、sys），`run-on-device.sh` 把測試要讀的檔放到 chroot 裡同樣的路徑再跑。`-file-prefix-map` 不會改 `#filePath`，所以沒走那條路。

## 注意

- 不要加 `--static-swift-stdlib`：Android SDK 的 XCTest 只有動態版，加了會找不到 `XCTest`。
- 不要用 `--build-system native`：它產生的測試清單在有 `@MainActor` 測試方法的類別上編不過。
- 這台 Mac 同時只跑一場重編譯：先看 `pgrep -fl "swift-frontend|xcodebuild"` 沒有別人的。
- Debug 建置：Golden 在 arm64 模擬器上約 9 分鐘、存檔約 5 分鐘。

## App 用的 `.so`（決策 1117）

`build-jnilibs.sh` 把 GameCore 的 C 介面（`Sources/GameCoreC`，產品 `GameCoreC`）用 release 編成 `libGameCoreC.so`，連同它需要的 Swift 執行環境（照 `llvm-readelf -d` 的 `NEEDED` 一路找，不整包複製）與 NDK 的 `libc++_shared.so`，strip 後放進 `Android/app/src/main/jniLibs/<abi>/`，並檢查每個 `LOAD` 段是 16 KB 對齊。接下來用 Gradle 建 APK，見 `Android/README.md`。
