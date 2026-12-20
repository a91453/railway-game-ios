# R8 rules of the app (decision 1704). The release build type names this file
# with isMinifyEnabled = false: nothing is shrunk yet, and these rules are in
# place for the day it is turned on.

# GameCore's JNI library binds its functions by name: JNI_OnLoad calls
# FindClass("io/github/a91453/railwaygame/GameCoreNative") and RegisterNatives
# (Sources/GameCoreJNI/GameCoreJNI.c). A renamed or removed class or method
# makes the library fail to load.
-keep class io.github.a91453.railwaygame.GameCoreNative { *; }

# Every native method keeps its name and its class, whoever declares it.
-keepclasseswithmembernames,includedescriptorclasses class * {
    native <methods>;
}

# Filament and MapLibre ship their own consumer rules in their AARs; these
# add only what their native code reaches by name through JNI.
-keep class com.google.android.filament.** { native <methods>; }
-keepclassmembers class org.maplibre.android.** { native <methods>; }
