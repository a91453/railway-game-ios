# R8 / ProGuard rules of the app (decision 1704, hardened and enabled in
# decision 2509). Guarded automatically by ProguardRulesGuardTest and
# ReleaseAnd16KbGuardTest.

# ---------------------------------------------------------------------------
# 1. Play Console crash deobfuscation (mapping.txt)
# ---------------------------------------------------------------------------
# Keep SourceFile and LineNumberTable so Play Console can retrace obfuscated
# release stack traces with the uploaded mapping.txt; normalize source file
# names to "SourceFile" so local file layout is not leaked into DEX.
-keepattributes SourceFile,LineNumberTable
-renamesourcefileattribute SourceFile

# ---------------------------------------------------------------------------
# 2. GameCore JNI bridge (Sources/GameCoreJNI/GameCoreJNI.c <-> GameCoreNative)
# ---------------------------------------------------------------------------
# GameCore's JNI library binds its functions by name: JNI_OnLoad calls
# FindClass("io/github/a91453/railwaygame/GameCoreNative") and RegisterNatives
# for every @JvmStatic external fun. A renamed or removed class or method makes
# libGameCoreC.so fail to load.
-keep class io.github.a91453.railwaygame.GameCoreNative { *; }

# Every native method keeps its name, descriptor classes, and declaring class.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# ---------------------------------------------------------------------------
# 3. Android Manifest entry points
# ---------------------------------------------------------------------------
# Explicit defensive keeps alongside AAPT2's generated rules for components
# declared in src/main/AndroidManifest.xml.
-keep public class io.github.a91453.railwaygame.MainActivity { *; }
-keep class androidx.core.content.FileProvider { *; }

# ---------------------------------------------------------------------------
# 4. Google Filament 3D engine (com.google.android.filament.**)
# ---------------------------------------------------------------------------
# Filament's AAR keeps @UsedBy* classes, KTX1Loader and HDRLoader, but
# Platform.get() reflectively loads AndroidPlatform/AndroidPlatform21 via
# Class.forName and libfilament-jni.so looks up Material$ParameterType /
# Precision / SamplerType / SubpassType enums without @UsedBy*. Keep the
# Filament Java/JNI surface intact (64 classes).
-keep class com.google.android.filament.** { *; }

# ---------------------------------------------------------------------------
# 5. MapLibre Android SDK & GeoJSON (org.maplibre.**)
# ---------------------------------------------------------------------------
# MapLibre's AAR keeps Gson JSON types, RenderingStats, NativeMapOptions,
# TileOperation, enum helpers, and org.maplibre.geojson.**; libmaplibre.so
# also resolves ~78 org.maplibre.android.** classes and native methods via JNI
# and @androidx.annotation.Keep.
-keep class org.maplibre.android.** {
    native <methods>;
}
-keep class org.maplibre.geojson.** { *; }
-keep @androidx.annotation.Keep class org.maplibre.** { *; }
-keepclassmembers class org.maplibre.** {
    @androidx.annotation.Keep *;
}

# ---------------------------------------------------------------------------
# 6. Google Play Asset Delivery (com.google.android.play.core.**)
# ---------------------------------------------------------------------------
# com.google.android.play:asset-delivery:2.3.0 ships no consumer proguard.txt
# in its AAR, yet uses Manifest services/receivers, WorkManager's reflective
# ExtractionWorker, NativeAssetPackStateUpdateListener (JNI), Binder/AIDL IPC,
# and PlayCoreDialogWrapperActivity.
-keep class com.google.android.play.core.assetpacks.** { *; }
-keep class com.google.android.play.core.common.** { *; }
-keep class com.google.android.play.core.listener.** { *; }

# ---------------------------------------------------------------------------
# 7. Standard Android runtime reflection / Parcelable / @Keep safety net
# ---------------------------------------------------------------------------
# The app's own Kotlin models use pure-Kotlin JSON codecs (StyleJson) with zero
# reflection, kotlinx.serialization, or org.json. These rules protect @Keep and
# Parcelable contracts across AndroidX and third-party libraries.
-keep @androidx.annotation.Keep class * { *; }
-keepclassmembers class * {
    @androidx.annotation.Keep *;
}
-keepclassmembers class * implements android.os.Parcelable {
    public static final ** CREATOR;
}

# ---------------------------------------------------------------------------
# 8. AndroidX Room, WorkManager & App Startup under R8 full mode (decision 2562)
# ---------------------------------------------------------------------------
# com.google.android.play:asset-delivery brings in androidx.work:work-runtime,
# initialized automatically by androidx.startup.InitializationProvider before
# MainActivity.onCreate(). Room reflects on <Database>_Impl's no-arg constructor,
# which R8 full mode strips unless explicitly kept on RoomDatabase subclasses.
-keep class * extends androidx.room.RoomDatabase {
    <init>();
}
-keep class androidx.work.impl.WorkDatabase { *; }
-keep class androidx.work.impl.WorkDatabase_Impl { *; }
-keep class * extends androidx.work.ListenableWorker {
    public <init>(android.content.Context, androidx.work.WorkerParameters);
}
-keep class * extends androidx.startup.Initializer {
    <init>();
}
