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
    // Decision 1762: the base map labels' font licence (SIL OFL 1.1), the
    // iOS app's own copy, read offline by the sources tab's licence viewer.
    from(repository.resolve("RailwayGameApp/Resources/Licenses/NotoSans-OFL.txt")) {
        into("licenses")
    }
    // Decision 2381: earcut's (ISC), whose Kotlin port is in Map3DRealGroundEngine.kt; the iOS app's own copy too.
    from(repository.resolve("RailwayGameApp/Resources/Licenses/earcut-ISC.txt")) {
        into("licenses")
    }
    // Decision 2291: Taiwan's real railways, the iOS app's own files (RealRailwayData.TAIWAN_FILES,
    // which AndroidRealLineSourceTest holds this list to). The other maps' come in their packs.
    from(repository.resolve("RailwayGameApp/Resources/RealRailways")) {
        include(
            "track_lines.geojson", "track_stations.geojson", "station_names.json", "metro_runs.json", "rail_structures.json",
            "real_platforms.json", "tra_branch_runs.json", "tra_station_class.json", "tra_platforms.json", "tra_station_info.json",
            "tra_ridership.json", "thsr_ridership.json", "trtc_ridership.json", "ntmc_circular_ridership.json", "krtc_ridership.json",
            "tmrt_ridership.json", "tymc_ridership.json", "ntdlrt_ridership.json", "ntalrt_ridership.json", "sanying_ridership.json",
        )
        into("realrailways")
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

// Decision 2374: a mesh enum's Swift file, its pack once it has one, and what
// the tools below read either with. A file that is not there is no input.
val meshReader = repository.resolve("tools/meshpack/meshpack.py")
fun meshFiles(name: String) = repository.resolve("Sources/Map3DMeshData").let {
    listOf(it.resolve("$name.swift"), it.resolve("Packs/$name.m3mp"), meshReader)
}

// Decision 1853: the station cutaway's model, from the one copy of it in the
// repository. Needs python3, nothing else.
val cutawayAssets = layout.buildDirectory.dir("generated/stationCutaway").get().asFile
val stationCutawayMesh = tasks.register<Exec>("stationCutawayMesh") {
    val tool = rootDir.resolve("cutaway/pack_station_mesh.py")
    val source = repository.resolve("Sources/Map3DMeshData/Map3DMinquanWestMesh.swift")
    val target = cutawayAssets.resolve("cutaway/minquan_west.bin")
    inputs.files(meshFiles("Map3DMinquanWestMesh"), tool)
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, target.path)
}

// Decision 1973: Santa's sleigh, from the one copy of the studio's model in the
// repository. Needs python3, nothing else.
val sleighAssets = layout.buildDirectory.dir("generated/santaSleigh").get().asFile
val santaSleighMesh = tasks.register<Exec>("santaSleighMesh") {
    val tool = rootDir.resolve("sleigh/pack_sleigh_mesh.py")
    val source = repository.resolve("Sources/Map3DMeshData/Map3DReindeerMesh.swift")
    val target = sleighAssets.resolve("sleigh/santa_sleigh.bin")
    inputs.files(meshFiles("Map3DReindeerMesh"), tool)
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, target.path)
}

// Decision 2335: the 3D map's street vehicles, from the one copy of their meshes
// in the repository (street/README.md). Needs python3, nothing else.
val streetAssets = layout.buildDirectory.dir("generated/streetVehicles").get().asFile
val streetVehicleMeshes = tasks.register<Exec>("streetVehicleMeshes") {
    val tool = rootDir.resolve("street/pack_street_vehicles.py")
    val buses = rootDir.resolve("street/buses.bin")
    val source = repository.resolve("Sources/Map3DMeshData")
    val target = streetAssets.resolve("street/vehicles.bin")
    inputs.files(tool, buses)
    inputs.files(listOf("TaiwanCars", "JapanCars", "HongKongVehicles", "Scooter", "StreetVehiclesWaveB1").map { meshFiles("Map3D${it}Mesh") })
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, buses.path, target.path)
}

// Decision 1868: the iOS app's looping music as a WAV, which Android plays,
// from the one copy of it in the repository. Needs python3, nothing else.
val musicAssets = layout.buildDirectory.dir("generated/gameMusic").get().asFile
val gameMusic = tasks.register<Exec>("gameMusic") {
    val tool = rootDir.resolve("audio/caf_to_wav.py")
    val source = repository.resolve("RailwayGameApp/Resources/Audio/music-loop.caf")
    val target = musicAssets.resolve("audio/music-loop.wav")
    inputs.files(source, tool)
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, target.path)
}

// Decision 2478: the iOS app's short WAV sound effects, copied from the one
// copy in the repository (all 30 non-melody WAV cues; excludes melody-* samples).
val sfxAssets = layout.buildDirectory.dir("generated/gameSfx").get().asFile
val sfxFiles = listOf(
    "air-brake.wav",
    "brake-release.wav",
    "build-done.wav",
    "chime-local-motif.wav",
    "chime-metro-motif.wav",
    "chime-metro.wav",
    "chime-tourist-motif.wav",
    "chime-tourist.wav",
    "coins.wav",
    "door-lock.wav",
    "goal-met.wav",
    "horn-diesel.wav",
    "horn-electric.wav",
    "horn-highSpeed.wav",
    "horn-metro.wav",
    "horn-steam.wav",
    "line-acquired.wav",
    "line-opened.wav",
    "new-train.wav",
    "notch-click.wav",
    "passing-wind.wav",
    "rail-joint.wav",
    "refused.wav",
    "station-chime.wav",
    "ticket-issued.wav",
    "warning.wav",
    "whoosh.wav",
    "works-demolish.wav",
    "works-dismantle.wav",
    "works-heavy-place.wav",
)
val gameSfx = tasks.register<Copy>("gameSfx") {
    val expected = sfxFiles
    val targetDir = sfxAssets.resolve("audio/sfx")
    from(repository.resolve("RailwayGameApp/Resources/Audio")) {
        include(expected)
    }
    into(targetDir)
    doLast {
        val missing = expected.filterNot { targetDir.resolve(it).isFile }
        check(missing.isEmpty()) { "gameSfx missing expected WAV files: $missing (decision 2478)." }
    }
}

// Decision 2491: five-language common cabin PA phrases (87 .m4a clips, ~1.40 MiB),
// copied from the single repository source without duplicating audio in Android/app/src.
// Station-name clips (~18.6 MB across 5 regions) stay out of the base APK for PAD packs;
// missing station files skip safely at runtime without stalling announcements.
val cabAnnouncerAssets = layout.buildDirectory.dir("generated/gameCabAnnouncer").get().asFile
val gameCabAnnouncer = tasks.register<Copy>("gameCabAnnouncer") {
    val sourceDir = repository.resolve("Sources/GamePresentation/Resources/CabAnnouncer")
    val targetDir = cabAnnouncerAssets.resolve("CabAnnouncer")
    from(sourceDir) {
        include("*/*.m4a")
    }
    into(targetDir)
    doLast {
        val copied = targetDir.walkTopDown().filter { it.isFile && it.extension == "m4a" }.toList()
        check(copied.size == 87) {
            "gameCabAnnouncer expected 87 common PA .m4a files, found ${copied.size} (decision 2491)."
        }
    }
}

// Decision 1907: Taiwan's townships and districts, from the iOS app's one copy
// of the place names, without its villages and wards. Needs python3, nothing else.
val placeAssets = layout.buildDirectory.dir("generated/placeNames").get().asFile
val taiwanTownships = tasks.register<Exec>("taiwanTownships") {
    val tool = rootDir.resolve("places/pack_townships.py")
    val source = repository.resolve("RailwayGameApp/Resources/RealWorld/taiwan_place_names.json")
    val target = placeAssets.resolve("places/taiwan_townships.txt")
    inputs.files(source, tool)
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, target.path)
}

// Decision 1950: where each map's people live and work, from the iOS app's one
// copy of the grids, for the network overview's layers. Needs python3, nothing else.
val populationAssets = layout.buildDirectory.dir("generated/population").get().asFile
val populationGrids = tasks.register<Exec>("populationGrids") {
    val tool = rootDir.resolve("population/pack_population.py")
    val resources = repository.resolve("RailwayGameApp/Resources")
    // By the region ids GameCore gives (NewRegionPicker.kt).
    val grids = mapOf(
        "taiwan" to resources.resolve("RealWorld/taiwan_population.json"),
        "hongKong" to resources.resolve("MapPacks/hongkong/population.json"),
        "fukuoka" to resources.resolve("MapPacks/fukuoka/population.json"),
        "jp-kansai" to resources.resolve("MapPacks/kansai/population.json"),
        "rovaniemi" to resources.resolve("MapPacks/rovaniemi/population.json"),
    )
    val target = populationAssets.resolve("population")
    inputs.files(grids.values, tool)
    outputs.dir(target)
    doFirst { target.mkdirs() }
    commandLine(listOf("python3", "-I", tool.path, target.path) + grids.map { (region, file) -> "$region=${file.path}" })
}

// Decision 2371: how high the ground is round each map, from the iOS app's one copy
// of its heights, for the mountains on the 3D map's horizon. Needs python3, nothing else.
val horizonAssets = layout.buildDirectory.dir("generated/horizon").get().asFile
val horizonHeights = tasks.register<Exec>("horizonHeights") {
    val tool = rootDir.resolve("horizon/pack_horizon_heights.py")
    val resources = repository.resolve("RailwayGameApp/Resources")
    // By the region ids GameCore gives, as populationGrids'.
    val grids = mapOf(
        "taiwan" to resources.resolve("RealWorld/taiwan_heights.dat"),
        "hongKong" to resources.resolve("MapPacks/hongkong/heights.dat"),
        "fukuoka" to resources.resolve("MapPacks/fukuoka/heights.dat"),
        "jp-kansai" to resources.resolve("MapPacks/kansai/heights.dat"),
        "rovaniemi" to resources.resolve("MapPacks/rovaniemi/heights.dat"),
    )
    val target = horizonAssets.resolve("horizon")
    inputs.files(grids.values, tool)
    outputs.dir(target)
    doFirst { target.mkdirs() }
    commandLine(listOf("python3", "-I", tool.path, target.path) + grids.map { (region, file) -> "$region=${file.path}" })
}

// Decision 2376: the letters of the trains' lit destination signs, from the one copy of the
// station boards' in the repository. Needs python3, nothing else.
val glyphAssets = layout.buildDirectory.dir("generated/boardGlyphs").get().asFile
val boardGlyphs = tasks.register<Exec>("boardGlyphs") {
    val tool = rootDir.resolve("glyphs/pack_board_glyphs.py")
    val source = repository.resolve("Sources/GamePresentation/Map3DBoardGlyphsData.swift")
    val target = glyphAssets.resolve("glyphs/board_glyphs.bin")
    inputs.files(source, tool)
    outputs.file(target)
    doFirst { target.parentFile.mkdirs() }
    commandLine("python3", "-I", tool.path, source.path, target.path)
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

// Decision 1739: what a release bundle is given from outside, never written
// here. The version for Play (-PandroidVersionCode, -PandroidVersionName, or
// ANDROID_VERSION_CODE, ANDROID_VERSION_NAME): without them defaultConfig's
// own values stand. The upload key only from the environment, all four or
// none: none builds the unsigned bundle of decision 1704; one to three stop
// the build, so a release meant to be signed never goes out unsigned.
fun releaseInput(property: String, environment: String): String? =
    providers.gradleProperty(property).orNull
        ?: providers.environmentVariable(environment).orNull?.takeIf { it.isNotEmpty() }

val releaseVersionCode: Int? = releaseInput("androidVersionCode", "ANDROID_VERSION_CODE")?.let { raw ->
    raw.trim().toIntOrNull()?.takeIf { it >= 1 }
        ?: throw GradleException("androidVersionCode must be a whole number of 1 or more, not \"$raw\" (decision 1739).")
}
val releaseVersionName: String? = releaseInput("androidVersionName", "ANDROID_VERSION_NAME")?.let { raw ->
    raw.trim().takeIf { it.isNotEmpty() }
        ?: throw GradleException("androidVersionName must not be blank (decision 1739).")
}

// Decision 2563: as the resource folders are named. values/ itself, the English
// one, has no locale and is always kept.
val packagedLocales = listOf("en", "zh-rTW", "ja")

// Decision 2605: Google Play release AABs ship arm64-v8a only (blocks native
// x86_64 PC emulator execution and halves bundle native-lib size). Pass
// -PandroidIncludeX86InRelease=true only when an x86_64 release test is needed.
val includeX86InRelease: Boolean = providers.gradleProperty("androidIncludeX86InRelease")
    .orNull?.trim()?.equals("true", ignoreCase = true) == true

class ReleaseKey(val path: File, val storePassword: String, val alias: String, val password: String)

val releaseKeyVariables = listOf("ANDROID_KEYSTORE_PATH", "ANDROID_KEYSTORE_PASSWORD", "ANDROID_KEY_ALIAS", "ANDROID_KEY_PASSWORD")
val releaseKey: ReleaseKey? = run {
    val given = releaseKeyVariables.associateWith { providers.environmentVariable(it).orNull?.takeIf(String::isNotBlank) }
    val missing = given.filterValues { it == null }.keys
    when {
        missing.size == releaseKeyVariables.size -> null
        missing.isNotEmpty() -> throw GradleException(
            "Release signing is half set: ${missing.joinToString()} missing. Set all four of ${releaseKeyVariables.joinToString()} or none (decision 1739)."
        )
        else -> {
            val path = File(given.getValue("ANDROID_KEYSTORE_PATH")!!)
            if (!path.isFile) throw GradleException("ANDROID_KEYSTORE_PATH names no file (decision 1739).")
            ReleaseKey(path, given.getValue("ANDROID_KEYSTORE_PASSWORD")!!, given.getValue("ANDROID_KEY_ALIAS")!!, given.getValue("ANDROID_KEY_PASSWORD")!!)
        }
    }
}

android {
    namespace = "io.github.a91453.railwaygame"
    // Compose 1.13 needs API 37.1 to compile against.
    compileSdk {
        version = release(37) { minorApiLevel = 1 }
    }

    // Decision 1739: the release workflow names the NDK (r30, the one
    // build-jnilibs.sh builds with) so that AGP strips the unstripped libraries
    // it is given and writes their symbol tables; AGP will not read symbols from
    // a library already stripped. Without it AGP's own default stands.
    providers.gradleProperty("androidNdkVersion").orNull?.let { ndkVersion = it }

    defaultConfig {
        applicationId = "io.github.a91453.railwaygame"
        // Decision 1103: Android 13.
        minSdk = 33
        targetSdk = 37
        versionCode = 1
        versionName = "0.6.0-spike3"
        // Decision 1739: a release bundle's version, when one is given.
        releaseVersionCode?.let { versionCode = it }
        releaseVersionName?.let { versionName = it }
    }

    signingConfigs {
        // Decision 1739: made only when the environment gives all four.
        releaseKey?.let { key ->
            create("release") {
                storeFile = key.path
                storePassword = key.storePassword
                keyAlias = key.alias
                keyPassword = key.password
            }
        }
    }

    buildTypes {
        getByName("debug") {
            ndk {
                // Decision 1103 & 2605: Debug keeps both ABIs so Linux CI x86_64
                // emulators and Apple Silicon arm64 emulators both run debug builds.
                abiFilters += listOf("arm64-v8a", "x86_64")
            }
        }
        // Decision 1704: the release build, unsigned, so that it builds with
        // no key here. Signing for Google Play is given from outside at release
        // time (environment, CI secrets), never written into the repository.
        // Decision 2509: R8 code shrinking/obfuscation and resource shrinking
        // are enabled for Play releases, guarded by proguard-rules.pro and
        // ProguardRulesGuardTest (mapping.txt is produced and bundled in AAB).
        getByName("release") {
            isMinifyEnabled = true
            isShrinkResources = true
            proguardFiles(getDefaultProguardFile("proguard-android-optimize.txt"), "proguard-rules.pro")
            // Decision 1737: the native libraries' symbol table goes into the
            // bundle, so Play Console can read a native crash's stack.
            // Decision 2605: release AABs package arm64-v8a only by default.
            ndk {
                debugSymbolLevel = "SYMBOL_TABLE"
                abiFilters += if (includeX86InRelease) listOf("arm64-v8a", "x86_64") else listOf("arm64-v8a")
            }
            // Decision 1739: the upload key when given, else unsigned (1704).
            signingConfig = signingConfigs.findByName("release")
        }
    }

    compileOptions {
        sourceCompatibility = JavaVersion.VERSION_17
        targetCompatibility = JavaVersion.VERSION_17
    }
    buildFeatures {
        compose = true
        // Decision 2605: compile-time BuildConfig.DEBUG lets runtime integrity
        // checks reject local entitlement caches if a release APK is repackaged
        // with android:debuggable="true".
        buildConfig = true
    }
    sourceSets {
        getByName("main") {
            assets.directories.add(gameAssets.path)
            assets.directories.add(gameTiles.path)
            assets.directories.add(cutawayAssets.path)
            assets.directories.add(sleighAssets.path)
            assets.directories.add(streetAssets.path)
            assets.directories.add(musicAssets.path)
            assets.directories.add(sfxAssets.path)
            assets.directories.add(cabAnnouncerAssets.path)
            assets.directories.add(placeAssets.path)
            assets.directories.add(populationAssets.path)
            assets.directories.add(horizonAssets.path)
            assets.directories.add(glyphAssets.path)
        }
    }
    androidResources {
        // MapLibre reads tiles at offsets inside the file: stored, not deflated.
        noCompress += "pmtiles"
        // Decision 2287: so are the 3D packs, mapped where they lie (InstalledSceneAssets.kt);
        // the bundle's settings carry this to the asset packs' APKs.
        noCompress += "m3da"
        // Decision 2491: common cabin PA phrases are already AAC-compressed; keep stored
        // so MediaPlayer opens AssetFileDescriptor directly without copying to cacheDir.
        noCompress += "m4a"
        // Decision 2615: and the short sound effects, so that SoundPool opens them where they lie.
        noCompress += "wav"
        // Decision 2563: only the languages the game is written in, so that Google
        // Play does not list the 80 or so its libraries bring. verify<Variant>PackagedLocales
        // reads what is left in the compiled resources.
        localeFilters += packagedLocales
    }
    // Decision 1986: an error stops the build, here and in a release's lintVital.
    // AGP always writes the text, XML and HTML reports that list every warning
    // (app/build/reports/lint-results-*); the switches for them are deprecated.
    lint {
        abortOnError = true
        checkReleaseBuilds = true
    }
    packaging {
        jniLibs {
            // Keep the libraries as build-jnilibs.sh stripped them, page-aligned in the APK.
            useLegacyPackaging = false
        }
    }
    // Decision 2232: on-demand Play Asset Delivery regional asset packs (4 / 100 quota).
    assetPacks += listOf(":pack_hongkong", ":pack_kyushu", ":pack_kansai", ":pack_rovaniemi")
    // Decision 2287: Taiwan's 3D landmarks, installed with the game (5 / 100 quota).
    assetPacks += listOf(":pack_taiwan_3d")
}

// Decision 1737 & 1799: strict allowlist for merged manifest permissions
// (Data safety says the game collects no location and no advertising id).
// Known dangerous/privacy permissions report an explicit message first; any
// other permission outside the allowlist (e.g. brought in by a library update)
// also fails the build of every variant, and the JVM tests.
abstract class VerifyMergedManifestPermissions : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val mergedManifest: RegularFileProperty

    @get:Input
    abstract val forbidden: ListProperty<String>

    @get:Input
    abstract val allowed: SetProperty<String>

    @get:OutputFile
    abstract val report: RegularFileProperty

    @TaskAction
    fun verify() {
        val text = mergedManifest.get().asFile.readText()
        val declared = declaredPermissions(text)
        val found = forbidden.get().filter { it in declared }
        check(found.isEmpty()) {
            "The merged manifest ${mergedManifest.get().asFile} holds $found: remove them with tools:node=\"remove\" in src/main/AndroidManifest.xml (decision 1737)."
        }
        val allowlist = allowed.get()
        val unexpected = unexpectedPermissions(declared, allowlist)
        check(unexpected.isEmpty()) {
            "The merged manifest ${mergedManifest.get().asFile} holds unexpected permission(s) $unexpected not in allowlist $allowlist: remove them with tools:node=\"remove\" in src/main/AndroidManifest.xml or review Play Data safety before allowlisting (decision 1799)."
        }
        report.get().asFile.writeText(declared.joinToString("\n", postfix = "\n"))
    }

    companion object {
        private val usesPermission = Regex("""<uses-permission(?:-sdk-\d+)?\b[^>]*android:name="([^"]+)"""")

        fun declaredPermissions(manifest: String): java.util.SortedSet<String> =
            usesPermission.findAll(manifest).map { it.groupValues[1] }.toSortedSet()

        fun unexpectedPermissions(declared: Collection<String>, allowed: Collection<String>): List<String> =
            declared.filter { it !in allowed }.sorted()
    }
}

// Decision 1938: the hardware floor of decision 1876 as Google Play reads it, in
// the merged manifest: a library's own manifest could lower it or make it
// optional, and the app's source file would not show it. Every variant's
// assemble and bundle, and the JVM tests, fail when it is not there as written.
abstract class VerifyMergedManifestFeatures : DefaultTask() {
    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val mergedManifest: RegularFileProperty

    @get:OutputFile
    abstract val report: RegularFileProperty

    @TaskAction
    fun verify() {
        val text = mergedManifest.get().asFile.readText()
        val problems = problems(text)
        check(problems.isEmpty()) {
            "The merged manifest ${mergedManifest.get().asFile} does not keep the hardware floor of decision 1876: ${problems.joinToString("; ")}."
        }
        report.get().asFile.writeText(features(text).joinToString("\n", postfix = "\n"))
    }

    companion object {
        private const val ANDROID = "http://schemas.android.com/apk/res/android"
        const val VULKAN = "android.hardware.vulkan.version version=0x00403000 required=true"
        const val GLES = "glEsVersion=0x00030000 required=true"
        const val TOUCHSCREEN = "android.hardware.touchscreen required=true"

        /** Each `<uses-feature>` in one line, as declared; Android takes one with no `required` for required. */
        fun features(manifest: String): List<String> {
            val factory = javax.xml.parsers.DocumentBuilderFactory.newInstance().apply { isNamespaceAware = true }
            val nodes = factory.newDocumentBuilder().parse(manifest.byteInputStream()).getElementsByTagName("uses-feature")
            return (0 until nodes.length).map { index ->
                val node = nodes.item(index) as org.w3c.dom.Element
                fun value(name: String) = node.getAttributeNS(ANDROID, name)
                listOfNotNull(
                    value("name").ifEmpty { null },
                    value("glEsVersion").ifEmpty { null }?.let { "glEsVersion=$it" },
                    value("version").ifEmpty { null }?.let { "version=$it" },
                    "required=${value("required").ifEmpty { "true" }}",
                ).joinToString(" ")
            }
        }

        /** What is wrong with the floor: Vulkan 1.3, OpenGL ES 3.0 and touchscreen (decision 1876, 2605), each declared once, required. */
        fun problems(manifest: String): List<String> {
            val all = features(manifest)
            return listOf(
                "android.hardware.vulkan.version" to VULKAN,
                "glEsVersion=" to GLES,
                "android.hardware.touchscreen" to TOUCHSCREEN,
            ).mapNotNull { (start, wanted) ->
                val found = all.filter { it.startsWith(start) }
                if (found == listOf(wanted)) null else "expected \"$wanted\", found $found"
            }
        }
    }
}

// Decision 2563: the languages in the compiled resources themselves, which is what
// Google Play counts: none beside the game's own, and every string of each still
// there. localeFilters alone does not show that a name in it is misspelt.
abstract class VerifyPackagedLocales : DefaultTask() {
    @get:InputFiles
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val linkedResources: ConfigurableFileCollection

    @get:InputFile
    @get:PathSensitive(PathSensitivity.NONE)
    abstract val aapt2: RegularFileProperty

    @get:Input
    abstract val expected: SetProperty<String>

    @get:OutputFile
    abstract val report: RegularFileProperty

    @get:Inject
    abstract val execOperations: ExecOperations

    @TaskAction
    fun verify() {
        val resources = linkedResources.files.singleOrNull()
            ?: throw GradleException("Expected one file of linked resources, found ${linkedResources.files} (decision 2563).")
        val dump = temporaryDir.resolve("resources.txt")
        dump.outputStream().use { out ->
            execOperations.exec {
                commandLine(aapt2.get().asFile.path, "dump", "resources", resources.path)
                standardOutput = out
            }
        }
        val texts = texts(dump.readText())
        val found = texts.keys - DEFAULT
        check(found == expected.get()) {
            "The compiled resources hold the languages $found, not ${expected.get()}: see localeFilters (decision 2563)."
        }
        report.get().asFile.writeText(
            texts.flatMap { (locale, names) -> names.map { "$locale $it" } }.joinToString("\n", postfix = "\n"),
        )
    }

    companion object {
        /** What the report calls a resource of no locale: `values/`, in English. */
        const val DEFAULT = "default"
        private val resource = Regex("""^\s+resource 0x[0-9a-f]+ (\S+)""")
        private val value = Regex("""^\s+\(([^)\s]*)\) """)
        private val locale = Regex("""^(?:mcc\d+-)?(?:mnc\d+-)?(b\+[A-Za-z0-9+]+|(?!car\b)[a-z]{2,3}(?:-r[A-Z0-9]{2,3})?)(?:-|$)""")

        /** Each locale's resources (`string/app_name`), from `aapt2 dump resources`. */
        fun texts(dump: String): java.util.SortedMap<String, java.util.SortedSet<String>> {
            val out = sortedMapOf<String, java.util.SortedSet<String>>()
            var name = ""
            for (line in dump.lineSequence()) {
                resource.find(line)?.let { name = it.groupValues[1] }
                    ?: value.find(line)?.let { found ->
                        val tag = locale.find(found.groupValues[1])?.groupValues?.get(1) ?: DEFAULT
                        out.getOrPut(tag) { sortedSetOf() } += name
                    }
            }
            return out
        }
    }
}

// Decision 1986: a signed release is one Google Play would take, so it must
// carry a version meant for players: defaultConfig's "0.6.0-spike3" (1) is the
// development build's. Read from the variant itself, after
// -PandroidVersionCode, -PandroidVersionName and the environment.
abstract class VerifyReleaseVersionForPlay : DefaultTask() {
    @get:Input
    abstract val versionCode: Property<Int>

    @get:Input
    abstract val versionName: Property<String>

    @TaskAction
    fun verify() {
        val problems = problems(versionName.get(), versionCode.get())
        check(problems.isEmpty()) {
            "This version cannot go to Google Play: ${problems.joinToString("; ")}. Give the release's own with -PandroidVersionName=1.0.0 -PandroidVersionCode=2, or ANDROID_VERSION_NAME and ANDROID_VERSION_CODE (decision 1986)."
        }
    }

    companion object {
        /** What keeps this version from being a release's; empty when nothing does. */
        fun problems(versionName: String, versionCode: Int): List<String> = listOfNotNull(
            "versionName is blank".takeIf { versionName.isBlank() },
            "versionName \"$versionName\" is a development build's (spike)".takeIf { versionName.contains("spike", ignoreCase = true) },
            "versionCode $versionCode is not above 1, the development build's".takeIf { versionCode <= 1 },
        )
    }
}

val forbiddenPermissions = listOf(
    "android.permission.ACCESS_FINE_LOCATION",
    "android.permission.ACCESS_COARSE_LOCATION",
    "android.permission.ACCESS_WIFI_STATE",
    "com.google.android.gms.permission.AD_ID",
)
val allowedBasePermissions = setOf(
    "android.permission.INTERNET",
    "android.permission.ACCESS_NETWORK_STATE",
    // Decision 2232: normal (non-dangerous, non-Data-safety) permissions merged by
    // com.google.android.play:asset-delivery:2.3.0 (ExtractionForegroundService + WorkManager).
    "android.permission.FOREGROUND_SERVICE",
    "android.permission.FOREGROUND_SERVICE_DATA_SYNC",
    "android.permission.WAKE_LOCK",
    "android.permission.RECEIVE_BOOT_COMPLETED",
    // Decision 2556: Google Play's own purchase permission (normal, asks the player
    // nothing), merged by com.android.billingclient:billing-ktx.
    "com.android.vending.BILLING",
)
val verifyManifestTasks = mutableListOf<TaskProvider<VerifyMergedManifestPermissions>>()
val verifyFeatureTasks = mutableListOf<TaskProvider<VerifyMergedManifestFeatures>>()
val verifyLocaleTasks = mutableListOf<TaskProvider<VerifyPackagedLocales>>()
androidComponents {
    onVariants { variant ->
        val suffix = variant.name.replaceFirstChar { it.uppercase() }
        val alwaysAllowed = allowedBasePermissions
        val verify = tasks.register<VerifyMergedManifestPermissions>("verify${suffix}MergedManifestPermissions") {
            group = "verification"
            description = "Fails when the ${variant.name} merged manifest holds any permission outside the strict allowlist (decision 1737, 1799)."
            mergedManifest.set(variant.artifacts.get(com.android.build.api.artifact.SingleArtifact.MERGED_MANIFEST))
            forbidden.set(forbiddenPermissions)
            allowed.set(variant.applicationId.map { appId ->
                alwaysAllowed + "$appId.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION"
            })
            report.set(layout.buildDirectory.file("reports/manifestPermissions/${variant.name}.txt"))
        }
        verifyManifestTasks += verify
        val verifyFeatures = tasks.register<VerifyMergedManifestFeatures>("verify${suffix}MergedManifestFeatures") {
            group = "verification"
            description = "Fails when the ${variant.name} merged manifest does not require Vulkan 1.3, OpenGL ES 3.0 and a touchscreen (decision 1876, 1938, 2605)."
            mergedManifest.set(variant.artifacts.get(com.android.build.api.artifact.SingleArtifact.MERGED_MANIFEST))
            report.set(layout.buildDirectory.file("reports/manifestFeatures/${variant.name}.txt"))
        }
        verifyFeatureTasks += verifyFeatures
        val verifyLocales = tasks.register<VerifyPackagedLocales>("verify${suffix}PackagedLocales") {
            group = "verification"
            description = "Fails when the ${variant.name} compiled resources hold a language the game is not written in, or lack one it is (decision 2563)."
            linkedResources.from(tasks.named("process${suffix}Resources").map { link -> link.outputs.files.asFileTree.matching { include("**/*.ap_") } })
            aapt2.set(sdkComponents.aapt2.flatMap { it.executable })
            // English is values/, which carries no locale.
            expected.set(packagedLocales - "en")
            report.set(layout.buildDirectory.file("reports/packagedLocales/${variant.name}.txt"))
        }
        verifyLocaleTasks += verifyLocales
        tasks.matching { it.name == "assemble$suffix" || it.name == "bundle$suffix" || it.name == "check" }
            .configureEach { dependsOn(verify, verifyFeatures, verifyLocales) }
        if (variant.name == "release") {
            val output = variant.outputs.single()
            val verifyVersion = tasks.register<VerifyReleaseVersionForPlay>("verifyReleaseVersionForPlay") {
                group = "verification"
                description = "Fails when the release's version is the development build's (decision 1986)."
                versionCode.set(output.versionCode.map { it ?: 0 })
                versionName.set(output.versionName.map { it ?: "" })
            }
            // Only with the upload key: an unsigned release (decision 1704) cannot
            // be uploaded and builds with any version. packageRelease and
            // signReleaseBundle are what sign, so no signed file is ever written.
            if (releaseKey != null) {
                val signing = setOf("packageRelease", "signReleaseBundle", "assembleRelease", "bundleRelease")
                tasks.matching { it.name in signing }.configureEach { dependsOn(verifyVersion) }
                // Before anything is built: a wrong version is known in seconds.
                tasks.named("preBuild") { mustRunAfter(verifyVersion) }
            }
        }
    }
}

// Decision 1799: self-test proving the merged-manifest allowlist guard rejects
// unexpected permissions (including uses-permission-sdk-NN) on synthetic XML.
val verifyManifestPermissionGuard = tasks.register("verifyManifestPermissionGuard") {
    group = "verification"
    description = "Checks that the merged-manifest permission guard refuses permissions outside its allowlist (decision 1799)."
    doLast {
        val sampleAllowed = setOf(
            "android.permission.INTERNET",
            "android.permission.ACCESS_NETWORK_STATE",
            "io.example.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION",
        )
        fun outside(xml: String) = VerifyMergedManifestPermissions.unexpectedPermissions(
            VerifyMergedManifestPermissions.declaredPermissions(xml),
            sampleAllowed,
        )
        val ok = """<manifest><uses-permission android:name="android.permission.INTERNET" /><uses-permission android:name="io.example.DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION" /></manifest>"""
        check(outside(ok).isEmpty()) { "allowlist guard refused a clean manifest: ${outside(ok)}" }
        val notifications = ok.replace("</manifest>", """<uses-permission android:name="android.permission.POST_NOTIFICATIONS" /></manifest>""")
        check(outside(notifications) == listOf("android.permission.POST_NOTIFICATIONS")) {
            "allowlist guard failed to reject POST_NOTIFICATIONS"
        }
        val camera = ok.replace("</manifest>", """<uses-permission-sdk-23 android:maxSdkVersion="40" android:name="android.permission.CAMERA" /></manifest>""")
        check(outside(camera) == listOf("android.permission.CAMERA")) {
            "allowlist guard failed to reject uses-permission-sdk-23 CAMERA"
        }
    }
}
tasks.named("check") { dependsOn(verifyManifestPermissionGuard) }

// Decision 1938 & 2605: and that the hardware floor guard refuses a floor that
// is missing, optional, lower, or declared a second time.
val verifyManifestFeatureGuard = tasks.register("verifyManifestFeatureGuard") {
    group = "verification"
    description = "Checks that the merged-manifest hardware floor guard refuses a weaker floor (decision 1938, 2605)."
    doLast {
        val vulkan = "<uses-feature android:name=\"android.hardware.vulkan.version\" android:required=\"true\" android:version=\"0x00403000\" />"
        val gles = "<uses-feature android:glEsVersion=\"0x00030000\" android:required=\"true\" />"
        val touch = "<uses-feature android:name=\"android.hardware.touchscreen\" android:required=\"true\" />"
        fun isRefused(features: String) = VerifyMergedManifestFeatures.problems(
            "<manifest xmlns:android=\"http://schemas.android.com/apk/res/android\">$features</manifest>",
        ).isNotEmpty()
        check(!isRefused(vulkan + gles + touch)) { "hardware floor guard refused the floor itself" }
        val weaker = mapOf(
            "no Vulkan" to gles + touch,
            "no OpenGL ES" to vulkan + touch,
            "no touchscreen" to vulkan + gles,
            "optional touchscreen" to vulkan + gles + touch.replace("true", "false"),
            "Vulkan only in a comment" to "<!-- $vulkan -->$gles$touch",
            "optional Vulkan" to vulkan.replace("true", "false") + gles + touch,
            "Vulkan 1.1" to vulkan.replace("0x00403000", "0x00401000") + gles + touch,
            "a second Vulkan" to vulkan + vulkan.replace("0x00403000", "0x00401000") + gles + touch,
        )
        for ((name, features) in weaker) check(isRefused(features)) { "hardware floor guard accepted $name" }
    }
}
tasks.named("check") { dependsOn(verifyManifestFeatureGuard) }

// Decision 1986: what the release version guard says of sample versions, for
// ReleaseVersionGuardTest: a build script's class cannot be called from a JVM test.
val releaseVersionSamples = listOf(
    "0.6.0-spike3" to 1, "0.6.0-spike3" to 42, "1.0.0-SPIKE" to 42, "1.0.0" to 1, "1.0.0" to 0, " " to 42,
    "1.0.0" to 2, "1.0.0-beta1" to 7, "1.2.3" to 2_100_000_000,
)
val releaseVersionGuardReport = layout.buildDirectory.file("reports/releaseVersionGuard.txt")
val verifyReleaseVersionGuard = tasks.register("verifyReleaseVersionGuard") {
    group = "verification"
    description = "Writes which sample versions the release version guard refuses (decision 1986)."
    val samples = releaseVersionSamples
    val report = releaseVersionGuardReport
    inputs.property("samples", samples.map { (name, code) -> "$name|$code" })
    outputs.file(report)
    doLast {
        report.get().asFile.writeText(samples.joinToString("\n", postfix = "\n") { (name, code) ->
            "$name|$code|${VerifyReleaseVersionForPlay.problems(name, code).size}"
        })
    }
}

tasks.named("preBuild") {
    dependsOn(copyGameAssets, taiwanTiles, stationCutawayMesh, santaSleighMesh, streetVehicleMeshes, gameMusic, gameSfx, gameCabAnnouncer, taiwanTownships, populationGrids, horizonHeights, boardGlyphs, checkJniLibs)
}

// The JVM tests read the three languages' strings and the manifest as files
// (StringsAndWiringTest, decision 1419): a change to one of them alone, which
// changes no compiled class, runs the tests again. Decision 1421: so do the
// app's own Kotlin sources and the workflow that runs these tests, which the
// wiring guards read as text.
tasks.withType<Test>().configureEach {
    inputs.files(
        fileTree("src/main/res") { include("values*/strings*.xml", "xml/*.xml", "mipmap-anydpi/*.xml", "drawable/ic_launcher*.xml") },
        "src/main/AndroidManifest.xml",
        fileTree("src/main/kotlin") { include("**/*.kt") },
        repository.resolve(".github/workflows/android-probe.yml"),
        // Decision 1704: ReleaseAnd16KbGuardTest reads these two as well.
        "proguard-rules.pro",
        repository.resolve("tools/android-probe/check-apk-16kb.py"),
        // Decision 1739: ReleaseBundleWiringTest reads these.
        "build.gradle.kts",
        rootDir.resolve("settings.gradle.kts"),
        rootDir.resolve("pack_hongkong/build.gradle.kts"),
        rootDir.resolve("pack_kyushu/build.gradle.kts"),
        rootDir.resolve("pack_kansai/build.gradle.kts"),
        rootDir.resolve("pack_rovaniemi/build.gradle.kts"),
        rootDir.resolve("pack_taiwan_3d/build.gradle.kts"),
        repository.resolve("tools/android-probe/build-jnilibs.sh"),
        repository.resolve("tools/android-probe/stage-pad-packs.py"),
        repository.resolve("tools/release/android-aab-local.sh"),
        repository.resolve("tools/release/verify-android-aab-emulator.sh"),
        repository.resolve(".github/workflows/android-release-aab.yml"),
        // Decision 1811: ClosedBetaPreflightTest checks brand patching and iOS product name parity.
        repository.resolve("tools/brand/apply_brand.py"),
        // Decision 2551: and runs it on a copy of the files it writes.
        repository.resolve("RailwayGameApp/Info.plist"),
        repository.resolve("RailwayGameApp/Resources/GameBrand.json"),
        fileTree(repository.resolve("RailwayGameApp/Resources")) { include("*.lproj/InfoPlist.strings") },
        // Decision 1762: DataSourceCreditsCatalogTest reads the licence texts.
        fileTree("src/main/assets/licenses"),
        repository.resolve("RailwayGameApp/Resources/Licenses/NotoSans-OFL.txt"),
        repository.resolve("RailwayGameApp/Resources/Licenses/earcut-ISC.txt"),
        repository.resolve("RailwayGameApp/Resources/Licenses/MIT-notices.txt"),
        fileTree("src/main/assets/basemap") { include("style-*.json") },
        // Decision 2265: the parity tests read the Swift sources the Kotlin ports follow.
        fileTree(repository.resolve("Sources/GameCore")) { include("**/*.swift") },
        fileTree(repository.resolve("Sources/GameCoreC")) { include("**/*.swift", "**/*.h", "**/*.c") },
        fileTree(repository.resolve("Sources/GameCoreJNI")) { include("**/*.h", "**/*.c") },
        fileTree(repository.resolve("Sources/Map3DTrackLayout")) { include("**/*.swift") },
        // Decision 2374: StationCutawayMeshTest reads the first of these.
        meshFiles("Map3DMinquanWestMesh"),
        fileTree(repository.resolve("Sources/GamePresentation")) { include("*.swift", "Translations/*.swift", "Map3DKit/*.swift") },
        // Decision 1853: FilamentShaderContractTest, StationCutawayMathTest and StationCutawayMeshTest read these.
        fileTree("src/main/assets/materials"),
        rootDir.resolve("materials"),
        // Decision 2371: whose numbers the material's are.
        repository.resolve("RailwayGameApp/Views/Map3D/Map3DShaders.metal"),
        cutawayAssets.resolve("cutaway/minquan_west.bin"),
        // Decision 1973: ChristmasSleighEngineTest reads the packed sleigh.
        sleighAssets.resolve("sleigh/santa_sleigh.bin"),
        // Decision 2335: StreetVehicleMeshesTest reads the packed vehicles.
        streetAssets.resolve("street/vehicles.bin"),
        // Decision 1868: AudioEngineTest reads these.
        rootDir.resolve("audio/caf_to_wav.py"),
        repository.resolve("tools/audio/manifest.json"),
        musicAssets.resolve("audio/music-loop.wav"),
        // Decision 2478: SfxCueRouterTest verifies every GameSfxCue against these.
        fileTree(sfxAssets) { include("audio/sfx/*.wav") },
        fileTree(repository.resolve("RailwayGameApp/Resources/Audio")) {
            include(sfxFiles)
        },
        // Decision 2491: AndroidRuntimeWiringTest verifies all 87 bundled common PA phrases.
        fileTree(cabAnnouncerAssets) { include("CabAnnouncer/*/*.m4a") },
        fileTree(repository.resolve("Sources/GamePresentation/Resources/CabAnnouncer")) {
            include("*/*.m4a")
        },
        // Decision 1907: CurrentPlaceNameTest reads this.
        placeAssets.resolve("places/taiwan_townships.txt"),
        // Decision 1950: PopulationGridTest reads these.
        fileTree(populationAssets) { include("population/*.bin") },
        // Decision 2371: Map3DHorizonKeeperTest reads these, and Hong Kong's as it was before it was packed.
        fileTree(horizonAssets) { include("horizon/*.bin") },
        repository.resolve("RailwayGameApp/Resources/MapPacks/hongkong/heights.dat"),
        // Decision 2376: TrainBoardGlyphFileTest reads this, and the Swift source it is packed from
        // (above); TrainBoardAnchorsTest the trains as they are drawn.
        glyphAssets.resolve("glyphs/board_glyphs.bin"),
        rootDir.resolve("glyphs/pack_board_glyphs.py"),
        "src/main/assets/scene3d/taipei_pack.m3da",
        // Decision 2291: AndroidRealLineSourceTest buys real lines from these.
        fileTree(repository.resolve("RailwayGameApp/Resources/RealRailways")) { include("*.json", "*.geojson") },
        fileTree(repository.resolve("RailwayGameApp/Resources/MapPacks")) {
            include(listOf("hongkong", "fukuoka", "kansai", "rovaniemi").flatMap { map ->
                listOf("track_lines.geojson", "track_stations.geojson", "station_names.json", "metro_runs.json", "rail_structures.json").map { "$map/$it" }
            })
        },
    )
        .withPropertyName("filesTheTestsRead")
        .withPathSensitivity(PathSensitivity.RELATIVE)
    // Decision 2478: SfxCueRouterTest verifies the packaged gameSfx output.
    dependsOn(gameSfx)
    // Decision 2491: AndroidRuntimeWiringTest verifies the packaged 87 common PA phrases.
    dependsOn(gameCabAnnouncer)
    // Decision 1737 & 1799: PlayComplianceGuardTest reads every variant's merged
    // manifest permissions and verifies the allowlist guard self-test runs first.
    dependsOn(verifyManifestTasks)
    dependsOn(verifyManifestPermissionGuard)
    inputs.files(provider { verifyManifestTasks.map { task -> task.flatMap { it.report } } })
        .withPropertyName("mergedManifestPermissions")
        .withPathSensitivity(PathSensitivity.RELATIVE)
    // Decision 1938: ClosedBetaPreflightTest reads every variant's merged hardware floor.
    dependsOn(verifyFeatureTasks)
    dependsOn(verifyManifestFeatureGuard)
    inputs.files(provider { verifyFeatureTasks.map { task -> task.flatMap { it.report } } })
        .withPropertyName("mergedManifestFeatures")
        .withPathSensitivity(PathSensitivity.RELATIVE)
    // Decision 2563: ClosedBetaPreflightTest reads every variant's compiled languages.
    dependsOn(verifyLocaleTasks)
    inputs.files(provider { verifyLocaleTasks.map { task -> task.flatMap { it.report } } })
        .withPropertyName("packagedLocales")
        .withPathSensitivity(PathSensitivity.RELATIVE)
    // Decision 1986: ReleaseVersionGuardTest reads what the version guard refuses.
    inputs.files(verifyReleaseVersionGuard)
        .withPropertyName("releaseVersionGuard")
        .withPathSensitivity(PathSensitivity.RELATIVE)
}

dependencies {
    implementation(platform("androidx.compose:compose-bom:2026.12.00"))
    implementation("androidx.compose.ui:ui")
    implementation("androidx.compose.ui:ui-tooling-preview")
    debugImplementation("androidx.compose.ui:ui-tooling")
    implementation("androidx.compose.material3:material3")
    implementation("androidx.activity:activity-compose:1.13.1")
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
    implementation("com.google.android.filament:filament-android:1.82.0")
    // Decision 2232: Google Play Asset Delivery for on-demand overseas regional packs
    // (zero public CDN URLs; Play-signed delivery).
    implementation("com.google.android.play:asset-delivery-ktx:2.3.0")
    // Decision 2556: Google Play Billing for the one all-maps unlock. Never connected
    // while the paywall is off (PlayBillingCoordinator).
    implementation("com.android.billingclient:billing-ktx:8.3.0")
}
