plugins {
    id("com.android.application")
    id("org.jetbrains.kotlin.plugin.compose")
}

// The repository's own files the app carries, copied in by the build rather
// than kept twice: Taiwan's base map tiles, hills and glyphs (the iOS app's
// Resources/BaseMap) and the save the game opens.
val repository = rootDir.parentFile
val gameAssets = layout.buildDirectory.dir("generated/gameAssets").get().asFile
val copyGameAssets = tasks.register<Copy>("copyGameAssets") {
    from(repository.resolve("RailwayGameApp/Resources/BaseMap")) {
        include("taiwan_terrain.pmtiles", "fonts/**")
        into("basemap")
    }
    from(repository.resolve("SaveFixtures/v107-terminal-platform-wait.json")) {
        into("saves")
        rename { "demo.json" }
    }
    into(gameAssets)
}

// Taiwan's tiles with the sea's square past each tile's buffer: MapLibre
// Android fills the tiles as built wrong (tools/basemap/sea_box.py, decision
// 1117). Needs python3, nothing else.
val gameTiles = layout.buildDirectory.dir("generated/gameTiles").get().asFile
val taiwanTiles = tasks.register<Exec>("taiwanTiles") {
    val tools = repository.resolve("tools/basemap")
    val source = repository.resolve("RailwayGameApp/Resources/BaseMap/taiwan.pmtiles")
    val target = gameTiles.resolve("basemap/taiwan.pmtiles")
    inputs.files(source, tools.resolve("sea_box.py"), tools.resolve("slim_tiles.py"), tools.resolve("build_basemap.py"))
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tools.resolve("sea_box.py").path, source.path, target.path)
}

// GameCore and the Swift runtime, built by tools/android-probe/build-jnilibs.sh.
val jniLibs = file("src/main/jniLibs")
val checkJniLibs = tasks.register("checkJniLibs") {
    val folder = jniLibs
    doLast {
        val built = folder.walkTopDown().any { it.name == "libGameCoreC.so" }
        check(built) { "No libGameCoreC.so in $folder: run tools/android-probe/build-jnilibs.sh first (Android/README.md)." }
    }
}

android {
    namespace = "io.github.a91453.railwaygame"
    // Compose 1.13 needs API 37.1 to compile against.
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    defaultConfig {
        applicationId = "io.github.a91453.railwaygame"
        // Decision 1103: Android 13.
        minSdk = 33
        targetSdk = 37
        versionCode = 1
        versionName = "0.6.0-spike3"
        ndk {
            // The two the Swift SDK for Android builds (decision 1103).
            abiFilters += listOf("arm64-v8a", "x86_64")
        }
    }

    buildTypes {
        // Decision 1704: the release build, unsigned, so that it builds with
        // no key here. Signing for Google Play is given from outside at release
        // time (environment, CI secrets), never written into the repository.
        // R8 stays off for now; proguard-rules.pro already keeps GameCoreNative,
        // which GameCore's JNI library binds by name, for when it is turned on.
        getByName("release") {
            isMinifyEnabled = false
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Decision 1737: the native libraries' symbol table goes into the
            // bundle, so Play Console can read a native crash's stack.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
            }
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
    }
    sourceSets {
        getByName("main") {
            assets.srcDir(gameAssets)
            assets.srcDir(gameTiles)
        }
    }
    androidResources {
        // MapLibre reads tiles at offsets inside the file: stored, not deflated.
        noCompress += "pmtiles"
    }
    packaging {
        jniLibs {
            // Keep the libraries as build-jnilibs.sh stripped them, page-aligned in the APK.
            useLegacyPackaging = false
        }
    }
}

// Decision 1737: permissions the merged manifest must never hold (Data safety
// says the game collects no location and no advertising id). A library update
// that brings one back fails the build of every variant, and the JVM tests.
abstract class VerifyMergedManifestPermissions : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val mergedManifest: RegularFileProperty

    @get:Input
    abstract val forbidden: ListProperty<String>

    @get:OutputFile
    abstract val report: RegularFileProperty

    @TaskAction
    fun verify() {
        val text = mergedManifest.get().asFile.readText()
        val declared = Regex("""<uses-permission(?:-sdk-\d+)?\b[^>]*android:name="([^"]+)"""")
            .findAll(text).map { it.groupValues[1] }.toSortedSet()
        val found = forbidden.get().filter { it in declared }
        check(found.isEmpty()) {
            "The merged manifest ${mergedManifest.get().asFile} holds $found: remove them with tools:node=\"remove\" in src/main/AndroidManifest.xml (decision 1737)."
        }
        report.get().asFile.writeText(declared.joinToString("\n", postfix = "\n"))
    }
}

val forbiddenPermissions = listOf(
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_WIFI_STATE",
    "com.google.android.gms.permission.AD_ID",
)
val verifyManifestTasks = mutableListOf<TaskProvider<VerifyMergedManifestPermissions>>()
androidComponents {
    onVariants { variant ->
        val suffix = variant.name.replaceFirstChar { it.uppercase() }
        val verify = tasks.register<VerifyMergedManifestPermissions>("verify${suffix}MergedManifestPermissions") {
            group = "verification"
            description = "Fails when the ${variant.name} merged manifest holds a permission the game must not ask for (decision 1737)."
            mergedManifest.set(variant.artifacts.get(com.android.build.api.artifact.SingleArtifact.MERGED_MANIFEST))
            forbidden.set(forbiddenPermissions)
            report.set(layout.buildDirectory.file("reports/manifestPermissions/${variant.name}.txt"))
        }
        verifyManifestTasks += verify
        tasks.matching { it.name == "assemble$suffix" || it.name == "bundle$suffix" || it.name == "check" }
            .configureEach { dependsOn(verify) }
    }
}

tasks.named("preBuild") {
    dependsOn(copyGameAssets, taiwanTiles, checkJniLibs)
}

// The JVM tests read the three languages' strings and the manifest as files
// (StringsAndWiringTest, decision 1419): a change to one of them alone, which
// changes no compiled class, runs the tests again. Decision 1421: so do the
// app's own Kotlin sources and the workflow that runs these tests, which the
// wiring guards read as text.
tasks.withType<Test>().configureEach {
    inputs.files(
        fileTree("src/main/res") { include("values*/strings.xml") },
        "src/main/AndroidManifest.xml",
        fileTree("src/main/kotlin") { include("**/*.kt") },
        repository.resolve(".github/workflows/android-probe.yml"),
        // Decision 1704: ReleaseAnd16KbGuardTest reads these two as well.
        "proguard-rules.pro",
        repository.resolve("tools/android-probe/check-apk-16kb.py"),
    )
        .withPropertyName("filesTheTestsRead")
        .withPathSensitivity(PathSensitivity.RELATIVE)
    // Decision 1737: MergedManifestPermissionsTest reads every variant's merged
    // manifest permissions, so they are made (and checked) first.
    dependsOn(verifyManifestTasks)
    inputs.files(provider { verifyManifestTasks.map { task -> task.flatMap { it.report } } })
        .withPropertyName("mergedManifestPermissions")
        .withPathSensitivity(PathSensitivity.RELATIVE)
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.0")
    implementation("androidx.lifecycle:lifecycle-runtime-compose:2.11.1")
    implementation("androidx.window:window:1.5.1")
    testImplementation("junit:junit:4.13.2")
    // BSD 2-Clause, as the iOS app's MapLibre (decision 97). It draws with
    // Vulkan (since 13.0); -Pmaplibre.opengl builds with its OpenGL ES
    // library instead, to tell a fault of the map from one of a device's Vulkan.
    val renderer = if (providers.gradleProperty("maplibre.opengl").isPresent) "android-sdk-opengl" else "android-sdk"
    implementation("org.maplibre.gl:$renderer:13.8.0")
    // Decision 1184 (Android Spike 3): Google Filament 3D engine (Apache-2.0,
    // Vulkan + OpenGL ES 3.0 backends, 16 KB page-aligned .so).
    implementation("com.google.android.filament:filament-android:1.81.1")
}
