package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 1811 (`ANDROID-CLOSED-BETA-PREFLIGHT-A1-A3-P0A`):
 * - A1: Adaptive launcher icon (foreground + background + monochrome) wired in manifest,
 *   committed `app_name` kept strictly neutral in the public repository, and release brand
 *   injection handled via `tools/brand/apply_brand.py` + `android-release-aab.yml`.
 * - A3: Closed-beta New Game filtering to bundled/installed regions (Taiwan out of the box)
 *   while keeping `LaunchRegions.IDS`, `IapRegion`, `EntitlementContract`, and Load Save intact.
 * - P0-A: Fail-open `PlayStoreConfiguration.isPaywallEnabled` (default `false`) and trilingual
 *   product name alignment with iOS `MapUnlockCopy.swift`.
 * - A4: GLES 3.0 and, since decision 1876, Vulkan 1.3 are both required `<uses-feature>`s; the
 *   OpenGL ES 3.0 fallback stays for devices whose Vulkan driver fails.
 */
class ClosedBetaPreflightTest {
    @get:Rule
    val temp = TemporaryFolder()

    private fun mainDir(): File = StringsAndWiringTestSources.mainDir()

    private fun source(path: String): String = StringsAndWiringTestSources.source(path)

    private fun strings(folder: String): Map<String, String> {
        val file = File(mainDir(), "res/$folder/strings.xml")
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = document.getElementsByTagName("string")
        val out = LinkedHashMap<String, String>()
        for (index in 0 until nodes.length) {
            val node = nodes.item(index)
            out[node.attributes.getNamedItem("name").nodeValue] = node.textContent
        }
        return out
    }

    private fun writeValidPmtiles(file: File): File {
        file.parentFile?.mkdirs()
        val bytes = ByteArray(RegionalBasemapPackLocator.PMTILES_HEADER_BYTES)
        "PMTiles".toByteArray(Charsets.US_ASCII).copyInto(bytes, 0)
        bytes[7] = 3
        file.writeBytes(bytes)
        return file
    }

    // MARK: - A1: Adaptive App Icon & Brand Neutrality

    @Test
    fun adaptiveLauncherIcon_isWiredInManifest_andAllVectorLayersAreValidAndCompact() {
        val manifest = File(mainDir(), "AndroidManifest.xml").readText()
        assertTrue(manifest.contains("""android:icon="@mipmap/ic_launcher""""))
        assertTrue(manifest.contains("""android:roundIcon="@mipmap/ic_launcher_round""""))

        val parser = DocumentBuilderFactory.newInstance().newDocumentBuilder()
        for (iconFile in listOf("mipmap-anydpi/ic_launcher.xml", "mipmap-anydpi/ic_launcher_round.xml")) {
            val file = File(mainDir(), "res/$iconFile")
            assertTrue("$iconFile missing", file.isFile)
            val doc = parser.parse(file)
            assertEquals("adaptive-icon", doc.documentElement.tagName)
            val text = file.readText()
            assertTrue(text.contains("""@drawable/ic_launcher_background"""))
            assertTrue(text.contains("""@drawable/ic_launcher_foreground"""))
            assertTrue(text.contains("""@drawable/ic_launcher_monochrome"""))
        }

        for (layer in listOf(
            "drawable/ic_launcher_background.xml",
            "drawable/ic_launcher_foreground.xml",
            "drawable/ic_launcher_monochrome.xml",
        )) {
            val file = File(mainDir(), "res/$layer")
            assertTrue("$layer missing", file.isFile)
            val doc = parser.parse(file)
            val root = doc.documentElement
            assertEquals("$layer root", "vector", root.tagName)
            assertEquals("$layer viewportWidth", "108", root.getAttribute("android:viewportWidth"))
            assertEquals("$layer viewportHeight", "108", root.getAttribute("android:viewportHeight"))
            assertEquals("$layer contains no text elements", 0, doc.getElementsByTagName("text").length)
            val paths = doc.getElementsByTagName("path")
            assertTrue("$layer has at least one path", paths.length >= 1)
            for (i in 0 until paths.length) {
                val pathData = paths.item(i).attributes.getNamedItem("android:pathData")?.nodeValue.orEmpty()
                assertTrue("$layer path[$i] is empty", pathData.isNotBlank())
                assertTrue(
                    "$layer path[$i] exceeds 800-char lint threshold (${pathData.length})",
                    pathData.length < 800,
                )
            }
        }
    }

    @Test
    fun committedAppName_remainsStrictlyNeutral_andBrandScriptSupportsAndroid() {
        assertEquals("Railway Game", strings("values")["app_name"])
        assertEquals("鐵道遊戲", strings("values-zh-rTW")["app_name"])
        assertEquals("鉄道ゲーム", strings("values-ja")["app_name"])

        val brandScript = StringsAndWiringTestSources.repositoryFile("tools/brand/apply_brand.py").readText()
        assertTrue(brandScript.contains("Android/app/src/main/res"))
        assertTrue(brandScript.contains("""<string name="app_name">Railway Game</string>"""))
        assertTrue(brandScript.contains("""<string name="app_name">鐵道遊戲</string>"""))
        assertTrue(brandScript.contains("""<string name="app_name">鉄道ゲーム</string>"""))

        val releaseWorkflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val unitTestsIdx = releaseWorkflow.indexOf(":app:testDebugUnitTest")
        val applyBrandIdx = releaseWorkflow.indexOf("uses: ./.github/actions/apply-brand")
        val bundleIdx = releaseWorkflow.indexOf(":app:bundleRelease")
        assertTrue("unit tests run in release workflow", unitTestsIdx >= 0)
        assertTrue("apply-brand runs in release workflow", applyBrandIdx > unitTestsIdx)
        assertTrue("bundleRelease runs after apply-brand", bundleIdx > applyBrandIdx)
        assertTrue(releaseWorkflow.contains("secrets.GAME_BRAND_JSON"))
    }

    /** Decision 2553: player-facing 2D view labels use natural language with no internal engineering jargon. */
    @Test
    fun twoDimensionalViewStrings_containNoEngineeringJargon() {
        val keys = listOf("setting_legacy_2d_title", "setting_legacy_2d_sub", "legacy_2d_banner")
        val forbidden = listOf("spike", "fallback", "transitional", "maplibre", "過渡", "備援", "視圖", "移行")
        for (folder in listOf("values", "values-zh-rTW", "values-ja")) {
            val table = strings(folder)
            for (key in keys) {
                val value = requireNotNull(table[key]) { "$folder/$key missing" }
                assertTrue("$folder/$key must not be blank", value.isNotBlank())
                for (term in forbidden) {
                    assertFalse("$folder/$key must not contain '$term': $value", value.contains(term, ignoreCase = true))
                }
            }
        }
        assertEquals("Standard 2D map view", strings("values")["setting_legacy_2d_sub"])
    }

    // MARK: - Decision 2551: the released application ID, put in at build time

    private val brandedFiles = listOf(
        "RailwayGameApp/Info.plist",
        "RailwayGameApp/Resources/GameBrand.json",
        "RailwayGameApp/Resources/en.lproj/InfoPlist.strings",
        "RailwayGameApp/Resources/zh-Hant.lproj/InfoPlist.strings",
        "RailwayGameApp/Resources/ja.lproj/InfoPlist.strings",
        "Android/app/src/main/res/values/strings.xml",
        "Android/app/src/main/res/values-zh-rTW/strings.xml",
        "Android/app/src/main/res/values-ja/strings.xml",
        "Android/app/build.gradle.kts",
    )
    private val gradlePath = "Android/app/build.gradle.kts"
    private val neutralId = "applicationId = \"io.github.a91453.railwaygame\""

    /** A copy of the script and of every file it writes: the script works on the tree it stands in. */
    private fun brandTree(): File {
        val tree = temp.newFolder()
        for (path in brandedFiles + "tools/brand/apply_brand.py") {
            StringsAndWiringTestSources.repositoryFile(path).copyTo(File(tree, path))
        }
        return tree
    }

    private fun contents(tree: File): Map<String, String> = brandedFiles.associateWith { File(tree, it).readText() }

    /** Runs the script in [tree] with a made-up brand; [applicationId] is the field's JSON, or null to leave it out. */
    private fun applyBrand(tree: File, applicationId: String?): Pair<Int, String> {
        val field = applicationId?.let { ", \"androidApplicationId\": $it" }.orEmpty()
        val brand = File(tree, "brand.json")
        brand.writeText("""{"english": "Rail Test", "chinese": "測試鐵道", "saveExtension": "railtest"$field}""")
        val process = ProcessBuilder("python3", "-I", File(tree, "tools/brand/apply_brand.py").path, brand.path, "--github-mask")
            .redirectErrorStream(true).start()
        val output = process.inputStream.bufferedReader().use { it.readText() }
        return process.waitFor() to output
    }

    @Test
    fun brandScript_putsTheApplicationIdIntoGradleOnly_andMasksIt() {
        val tree = brandTree()
        val before = contents(tree)
        assertEquals(2, before.getValue(gradlePath).split(neutralId).size)

        val (status, output) = applyBrand(tree, "\"com.example.railtest\"")
        assertEquals(output, 0, status)
        assertTrue(output, "::add-mask::com.example.railtest" in output.lines())
        val after = contents(tree)
        // Nothing else in the build file changes: the namespace, which the classes are in, stays.
        assertEquals(
            before.getValue(gradlePath).replace(neutralId, "applicationId = \"com.example.railtest\""),
            after.getValue(gradlePath),
        )
        assertTrue(after.getValue(gradlePath).contains("namespace = \"io.github.a91453.railwaygame\""))
        assertEquals(listOf(gradlePath), after.filterValues { "com.example.railtest" in it }.keys.toList())
        assertFalse(after.getValue("RailwayGameApp/Resources/GameBrand.json").contains("androidApplicationId"))
        assertTrue(after.getValue("RailwayGameApp/Resources/GameBrand.json").contains("Rail Test"))

        // Applied twice, it stops; with the files it names put back, it applies again.
        assertTrue(applyBrand(tree, "\"com.example.railtest\"").first != 0)
        for ((path, text) in before) File(tree, path).writeText(text)
        assertEquals(0, applyBrand(tree, "\"com.example.railtest\"").first)
        assertEquals(after, contents(tree))
        // The undo command in the script's own text and in the README names every file it writes.
        for (guide in listOf("tools/brand/apply_brand.py", "tools/brand/README.md")) {
            val undo = StringsAndWiringTestSources.repositoryFile(guide).readText().substringAfter("git checkout -- ")
                .lineSequence().map { it.trim() }.takeWhile { it.startsWith("RailwayGameApp/") || it.startsWith("Android/") }.joinToString(" ")
            for (path in brandedFiles) assertTrue("$guide does not put back $path", path in undo)
        }
    }

    @Test
    fun brandScript_withoutAnApplicationId_leavesTheBuildFileAlone() {
        for (absent in listOf(null, "null")) {
            val tree = brandTree()
            val before = contents(tree).getValue(gradlePath)
            val (status, output) = applyBrand(tree, absent)
            assertEquals(output, 0, status)
            assertEquals(before, contents(tree).getValue(gradlePath))
            assertFalse(contents(tree).getValue("RailwayGameApp/Resources/GameBrand.json").contains("androidApplicationId"))
        }
        // A checkout with no Android app in it still takes the rest of the brand.
        val tree = brandTree()
        assertTrue(File(tree, "Android").deleteRecursively())
        val (status, output) = applyBrand(tree, "\"com.example.railtest\"")
        assertEquals(output, 0, status)
        assertFalse(File(tree, gradlePath).exists())
    }

    @Test
    fun brandScript_refusesAMalformedApplicationId_beforeItWritesAnything() {
        val tree = brandTree()
        val before = contents(tree)
        for (bad in listOf(
            "", "railtest", "com.", ".com.example", "com..example", "com.example.", "Com.example.railtest", "com.example.railTest",
            "com.1example", "com._example", "com.example.rail-test", "com.example rail", " com.example", "com.example ",
            "com.example\\n", "com.example\\\"", "com.example\$", "com.example/railtest", "com.鐵道.railtest",
        )) {
            val (status, output) = applyBrand(tree, "\"$bad\"")
            assertEquals("'$bad': $output", 1, status)
            assertTrue("'$bad': $output", output.startsWith("apply_brand: androidApplicationId must be"))
            assertEquals("'$bad'", before, contents(tree))
        }
        assertEquals("a number", 1, applyBrand(tree, "7").first)
        for (good in listOf("com.example", "com.example.rail_test2", "a.b")) {
            assertEquals(good, 0, applyBrand(brandTree(), "\"$good\"").first)
        }
    }

    /** Pull requests can read what main's runs save in the Actions cache, and Gradle's build cache holds the merged manifest. */
    @Test
    fun theReleaseWorkflowNeverSavesTheBrandInTheActionsCache() {
        val workflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-release-aab.yml").readText()
        val caches = Regex("""uses: (actions/cache\S*)""").findAll(workflow).map { it.groupValues[1].substringBefore('@') }.toList()
        assertEquals(listOf("actions/cache/restore"), caches)
    }

    // MARK: - A4 / Decision 1876: GLES 3.0 + Vulkan 1.3 Hardware Floor & Audio Settings Wiring

    @Test
    fun manifestDeclaresGles30AndVulkan13Required() {
        val manifest = File(mainDir(), "AndroidManifest.xml").readText()
        val glesFeature = Regex("""<uses-feature\s+[^>]*android:glEsVersion="0x00030000"[^>]*android:required="true"\s*/>""")
        val vulkan13Feature = Regex(
            """<uses-feature\s+[^>]*android:name="android\.hardware\.vulkan\.version"[^>]*android:version="0x00403000"[^>]*android:required="true"[^>]*/>""",
            setOf(RegexOption.DOT_MATCHES_ALL),
        )
        assertTrue("GLES 3.0 feature missing in AndroidManifest.xml", glesFeature.containsMatchIn(manifest))
        assertTrue("Vulkan 1.3 (0x00403000) required feature missing in AndroidManifest.xml", vulkan13Feature.containsMatchIn(manifest))
    }

    /** Decision 1938: what the build wrote of each merged manifest, the one packed and the one Google Play reads. */
    @Test
    fun everyMergedManifestRequiresVulkan13AndGles30() {
        val reports = File(mainDir().absoluteFile, "../../build/reports/manifestFeatures").canonicalFile
        for (variant in listOf("debug", "release")) {
            val features = File(reports, "$variant.txt").readLines()
            assertEquals(
                variant,
                listOf("android.hardware.vulkan.version version=0x00403000 required=true"),
                features.filter { it.contains("vulkan") },
            )
            assertEquals(variant, listOf("glEsVersion=0x00030000 required=true"), features.filter { it.contains("glEsVersion") })
        }
    }

    /** Decision 2563 & 2605: Wi-Fi stays optional while touchscreen is required on Google Play. */
    @Test
    fun everyMergedManifestLeavesWifiOptionalAndRequiresTouchscreen() {
        val reports = File(mainDir().absoluteFile, "../../build/reports/manifestFeatures").canonicalFile
        for (variant in listOf("debug", "release")) {
            val features = File(reports, "$variant.txt").readLines()
            assertEquals(variant, listOf("android.hardware.wifi required=false"), features.filter { it.startsWith("android.hardware.wifi") })
            assertEquals(variant, listOf("android.hardware.touchscreen required=true"), features.filter { it.startsWith("android.hardware.touchscreen") })
        }
        // Said by the app itself, and over any library: the merger otherwise picks another library's required attribute.
        val manifest = File(mainDir(), "AndroidManifest.xml").readText()
        val wifi = Regex("""<uses-feature\s[^>]*"android\.hardware\.wifi"[^>]*>""").findAll(manifest).single().value
        assertTrue(wifi, wifi.contains("""android:required="false""""))
        assertTrue(wifi, wifi.contains("""tools:replace="android:required""""))
        val touch = Regex("""<uses-feature\s[^>]*"android\.hardware\.touchscreen"[^>]*>""").findAll(manifest).single().value
        assertTrue(touch, touch.contains("""android:required="true""""))
    }

    // MARK: - Decision 2563: The Languages Google Play Lists

    @Test
    fun localeFilters_nameTheGamesThreeLanguagesOnly() {
        val gradle = File(mainDir().absoluteFile, "../../build.gradle.kts").canonicalFile.readLines()
            .filterNot { it.trim().startsWith("//") }.joinToString("\n")
        assertTrue(gradle.contains("""val packagedLocales = listOf("en", "zh-rTW", "ja")"""))
        assertEquals(listOf("localeFilters += packagedLocales"), Regex("""localeFilters\s*[+=].*""").findAll(gradle).map { it.value }.toList())
        // English is values/; a language added as a folder must be added to the filter too, or it is cut out.
        val folders = File(mainDir(), "res").list()!!.filter { it.startsWith("values") }.toSet()
        assertEquals(setOf("values", "values-zh-rTW", "values-ja"), folders)
    }

    /** What the build found in each variant's compiled resources: the libraries' other languages gone, no text of ours lost. */
    @Test
    fun theCompiledResources_keepEveryTextOfTheThreeLanguages_andNoOtherLanguage() {
        val reports = File(mainDir().absoluteFile, "../../build/reports/packagedLocales").canonicalFile
        for (variant in listOf("debug", "release")) {
            val compiled = File(reports, "$variant.txt").readLines().filter { it.isNotEmpty() }
                .groupBy({ it.substringBefore(' ') }, { it.substringAfter(' ') }).mapValues { it.value.toSet() }
            assertEquals(variant, setOf("default", "ja", "zh-rTW"), compiled.keys)
            for ((folder, locale) in mapOf("values" to "default", "values-zh-rTW" to "zh-rTW", "values-ja" to "ja")) {
                val ours = textNames(folder)
                assertTrue("$folder holds only ${ours.size} texts", ours.size > 1_000)
                assertEquals("$variant lost texts of $folder", emptySet<String>(), ours - compiled.getValue(locale))
            }
        }
    }

    /** `string/…` and `plurals/…` of every file of texts in a folder, as the compiled resources name them. */
    private fun textNames(folder: String): Set<String> =
        File(mainDir(), "res/$folder").listFiles()!!.filter { it.name.startsWith("strings") }.flatMap { file ->
            val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
            listOf("string", "plurals").flatMap { tag ->
                val nodes = document.getElementsByTagName(tag)
                (0 until nodes.length).map { "$tag/${nodes.item(it).attributes.getNamedItem("name").nodeValue}" }
            }
        }.toSet()

    @Test
    fun settingsDisplayTabMountsAudioSettingsSection() {
        val panels = File(mainDir(), "kotlin/io/github/a91453/railwaygame/ui/panels/InteractivePanels.kt").readText()
        val displayTabStart = panels.indexOf("if (selectedTab == 0)")
        val savesTabStart = panels.indexOf("else if (selectedTab == 1)", startIndex = displayTabStart)
        assertTrue("Display tab block not found in InteractivePanels.kt", displayTabStart >= 0 && savesTabStart > displayTabStart)
        val displayTabBody = panels.substring(displayTabStart, savesTabStart)
        assertTrue("AudioSettingsSection() must be mounted in settings display tab", displayTabBody.contains("AudioSettingsSection()"))
    }

    // MARK: - 212 P0-A: Fail-Open Paywall Master Switch & Trilingual Product Name Parity

    @Test
    fun playStoreConfiguration_defaultsOff_andFailsOpenOnInvalidProductId() {
        val current = PlayStoreConfiguration.current
        assertEquals(PlayStoreConfiguration.PLACEHOLDER_ALL_REGIONS_PRODUCT_ID, current.allRegionsProductId)
        assertEquals("unlock_all_maps", current.allRegionsProductId)
        assertFalse("closed beta must ship with paywall disabled", current.isPaywallEnabled)
        assertTrue(current.validationIssues.isEmpty())
        assertFalse(current.isPaywallActive)

        val key = TEST_LICENSING_KEY
        val enabledValid = PlayStoreConfiguration("unlock_all_maps", isPaywallEnabled = true, licensingPublicKey = key)
        assertTrue(enabledValid.validationIssues.isEmpty())
        assertTrue(enabledValid.isPaywallActive)

        val emptyId = PlayStoreConfiguration("", isPaywallEnabled = true, licensingPublicKey = key)
        assertEquals(listOf(PlayStoreConfigurationIssue.EMPTY_PRODUCT_ID), emptyId.validationIssues)
        assertFalse("empty product id must fail open", emptyId.isPaywallActive)

        for (badId in listOf(
            "Unlock_All_Maps",
            "unlock-all-maps",
            "unlock all maps",
            ".unlock_all_maps",
            "_unlock_all_maps",
            "a".repeat(151),
        )) {
            val broken = PlayStoreConfiguration(badId, isPaywallEnabled = true, licensingPublicKey = key)
            assertEquals(badId, listOf(PlayStoreConfigurationIssue.MALFORMED_PRODUCT_ID), broken.validationIssues)
            assertFalse("$badId must fail open", broken.isPaywallActive)
        }
    }

    /** Decision 2580: on without a key purchases can be checked with, Play would take the money and nothing would unlock. */
    @Test
    fun playStoreConfiguration_failsOpenWithoutAUsableLicensingKey() {
        for (noKey in listOf("", "  ", "not base64 !", "AAAA", TEST_LICENSING_KEY.dropLast(40))) {
            val on = PlayStoreConfiguration("unlock_all_maps", isPaywallEnabled = true, licensingPublicKey = noKey)
            assertEquals(noKey, listOf(PlayStoreConfigurationIssue.UNUSABLE_LICENSING_KEY), on.validationIssues)
            assertFalse("'$noKey' must fail open", on.isPaywallActive)
            assertEquals("the key is asked for only while the paywall is on", emptyList<PlayStoreConfigurationIssue>(), on.copy(isPaywallEnabled = false).validationIssues)
            assertTrue("a copy is judged by its own key", on.copy(licensingPublicKey = TEST_LICENSING_KEY).isPaywallActive)
        }
        assertEquals(
            listOf(PlayStoreConfigurationIssue.EMPTY_PRODUCT_ID, PlayStoreConfigurationIssue.UNUSABLE_LICENSING_KEY),
            PlayStoreConfiguration("", isPaywallEnabled = true).validationIssues,
        )
    }

    @Test
    fun paywallOff_opensEveryRegionWithoutSpendingFreePick_orShowingLockedRows() {
        // Default RegionEntitlement() is fail-open (paywallActive == false).
        assertFalse(RegionEntitlement().paywallActive)

        for (chosen in listOf(null, IapRegion.TAIWAN, IapRegion.HONG_KONG)) {
            val entitlement = RegionEntitlement(chosenFreeMap = chosen, unlockedAll = false, paywallActive = false)
            val state = NewRegionPicker.state(LaunchRegions.FALLBACK, entitlement)
            assertFalse(state.paywallActive)
            assertFalse(state.freePickOpen)
            assertTrue("every row must be startable when paywall is off", state.rows.all { it.canStart })
            assertTrue("no locked rows when paywall is off", state.rows.none { it.status == RegionPickStatus.LOCKED })
            assertTrue("no free-pick prompt when paywall is off", state.rows.none { it.status == RegionPickStatus.FREE_PICK_AVAILABLE })

            for (id in LaunchRegions.IDS) {
                val decision = NewRegionPicker.decide(id, entitlement)
                assertEquals(RegionLaunchDecision.Launch(id, null), decision)
                assertNull("paywall off must never spend starterFreeMap", (decision as RegionLaunchDecision.Launch).claimedFreeMap)
            }
        }
    }

    @Test
    fun playStoreConfigurationIsPureKotlin_andDebugExtraIsGatedOnDebuggableFlag() {
        val configSource = source("PlayStoreConfiguration.kt")
        assertFalse(configSource.contains("import android"))
        assertFalse(configSource.contains("import androidx"))
        assertFalse(configSource.contains("billingclient"))
        assertFalse(configSource.contains("import org.json"))

        val activity = source("MainActivity.kt")
        assertTrue(activity.contains("ApplicationInfo.FLAG_DEBUGGABLE"))
        assertTrue(activity.contains(""""iapPaywall""""))
        assertTrue(activity.contains("storeConfiguration = storeConfiguration"))

        val panels = source("ui/panels/InteractivePanels.kt")
        assertTrue(panels.contains("if (picker.paywallActive && chosen != null && !picker.unlockedAll)"))
    }

    @Test
    fun trilingualUnlockProductName_matchesIosMapUnlockCopy() {
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")

        for (key in listOf("region_pick_locked", "region_pick_unlock_note_fmt")) {
            assertTrue("en/$key uses Unlock All Maps", en.getValue(key).contains("Unlock All Maps"))
            assertTrue("zh/$key uses 全地圖解鎖", zh.getValue(key).contains("全地圖解鎖"))
            assertFalse("zh/$key avoids old 解鎖全部地圖", zh.getValue(key).contains("解鎖全部地圖"))
            assertTrue("ja/$key uses 全地図解放", ja.getValue(key).contains("全地図解放"))
            assertFalse("ja/$key avoids old 全マップ解放", ja.getValue(key).contains("全マップ解放"))
        }

        // Cross-check against iOS single-source copy so any future drift fails immediately.
        val iosCopy = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/MapUnlockCopy.swift").readText()
        assertTrue(iosCopy.contains("""language.text("Unlock All Maps", "全地圖解鎖")"""))
        val iosJa = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_T_Z.swift").readText()
        assertTrue(iosJa.contains("Unlock All Maps\t全地図解放"))
    }

    // MARK: - A3: Bundled/Installed Region Availability Filter & Existing Save Preservation

    @Test
    fun closedBetaWithoutOverseasPacks_offersOnlyTaiwan_whilePreservingContractAndLoadSave() {
        val emptyBasemapRoot = temp.newFolder("basemaps-empty")
        val emptyM3daRoot = temp.newFolder("m3da-empty")

        val available = LaunchRegions.availableIds(emptyBasemapRoot, emptyM3daRoot)
        assertEquals(setOf("taiwan"), available)
        assertEquals(LaunchRegions.BUNDLED_IDS, available)
        // Decision 1983: Taiwan opens on its bundled pack; northern Taiwan's other landmarks are not waited for.
        assertEquals(RegionalM3daPack.TAIPEI, LaunchRegions.primaryM3daPackOf("taiwan"))
        assertEquals(setOf("taiwan"), LaunchRegions.availableIds(null, null))

        val state = NewRegionPicker.state(LaunchRegions.FALLBACK, RegionEntitlement(), available)
        assertEquals(listOf("taiwan"), state.rows.map { it.regionId })
        assertEquals(RegionPickStatus.OWNED, state.rows.single().status)
        assertTrue(state.rows.single().canStart)

        assertEquals(
            RegionLaunchDecision.Launch("taiwan", null),
            NewRegionPicker.decide("taiwan", RegionEntitlement(), available),
        )
        for (overseas in listOf("hongKong", "fukuoka", "jp-kansai", "rovaniemi")) {
            assertEquals(
                "$overseas must not launch new game when absent",
                RegionLaunchDecision.Unknown,
                NewRegionPicker.decide(overseas, RegionEntitlement(), available),
            )
        }

        // Contract parity remains 100% untouched (all 5 IDS, all 4 IapRegion, same FNV-1a 64 digest).
        assertEquals(5, LaunchRegions.IDS.size)
        assertEquals(4, IapRegion.entries.size)
        assertEquals(0x1f79_ddca_b9e3_6764uL, IapEntitlementRegistry.STANDARD_CASES_DIGEST_FNV1A64)

        // Load Save path never consults NewRegionPicker or IapEntitlementEngine (existing overseas/blank saves stay openable).
        val session = source("GameSession.kt")
        val loadSlot = session.substring(session.indexOf("fun loadSaveSlot("), session.indexOf("fun deleteSaveSlot("))
        assertFalse(loadSlot.contains("NewRegionPicker"))
        assertFalse(loadSlot.contains("IapEntitlementEngine"))
        assertFalse(loadSlot.contains("availableIds"))
    }

    @Test
    fun installingBothBasemapAnd3DPackForAnOverseasRegion_makesItAvailableAutomatically() {
        val basemapRoot = temp.newFolder("basemaps")
        val m3daRoot = temp.newFolder("m3da")

        // Only 2D basemap present -> still excluded.
        writeValidPmtiles(File(File(basemapRoot, "hongkong"), RegionalBasemapPackLocator.BASEMAP_FILE))
        assertEquals(setOf("taiwan"), LaunchRegions.availableIds(basemapRoot, m3daRoot))

        // Add valid 3D M3DA pack -> Hong Kong becomes available alongside Taiwan.
        File(m3daRoot, RegionalM3daPack.HONG_KONG.fileName).writeBytes(M3daTestPacks.valid())
        val available = LaunchRegions.availableIds(basemapRoot, m3daRoot)
        assertEquals(setOf("taiwan", "hongKong"), available)
        assertEquals(
            listOf("taiwan", "hongKong"),
            NewRegionPicker.state(LaunchRegions.FALLBACK, RegionEntitlement(), available).rows.map { it.regionId },
        )

        // External PAD roots also unlock availability (e.g. Rovaniemi via external roots only).
        val extBasemap = temp.newFolder("pad-rovaniemi-2d")
        val extM3da = temp.newFolder("pad-rovaniemi-3d")
        writeValidPmtiles(File(extBasemap, RegionalBasemapPackLocator.BASEMAP_FILE))
        File(extM3da, RegionalM3daPack.ROVANIEMI.fileName).writeBytes(M3daTestPacks.valid())
        val withPad = LaunchRegions.availableIds(
            basemapPackRoot = null,
            m3daPackRoot = null,
            externalBasemapRoots = mapOf(RegionalBasemapMap.ROVANIEMI.main!!.padPackName to extBasemap),
            externalM3daRoots = mapOf(RegionalM3daPack.ROVANIEMI to extM3da),
        )
        assertEquals(setOf("taiwan", "rovaniemi"), withPad)
    }
}
