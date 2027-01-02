package io.github.a91453.railwaygame

import android.content.Context
import android.content.ContextWrapper
import android.content.SharedPreferences
import io.github.a91453.railwaygame.ui.panels.ProblemReportMail
import io.github.a91453.railwaygame.ui.panels.SUPPORT_EMAIL
import io.github.a91453.railwaygame.ui.panels.shownPartToggles
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.lang.reflect.Proxy
import javax.xml.parsers.DocumentBuilderFactory

/**
 * Decision 1419: the three languages name the same strings with the same
 * arguments, and the screens are wired to what the decision added (these read
 * the sources, as [AccessibleLayoutPolicyTest]'s guards do: no device runs here).
 */
class StringsAndWiringTest {
    private fun mainDir(): File {
        val candidates = listOf(File("src/main"), File("app/src/main"), File("Android/app/src/main"))
        return candidates.firstOrNull { File(it, "AndroidManifest.xml").isFile }
            ?: error("The app's sources were not found from ${File(".").absolutePath}")
    }

    private fun source(path: String): String =
        File(mainDir(), "kotlin/io/github/a91453/railwaygame/$path").readText()

    private val languages = listOf("values", "values-zh-rTW", "values-ja")

    private fun strings(folder: String): Map<String, String> {
        val file = File(mainDir(), "res/$folder/strings.xml")
        val document = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file)
        val nodes = document.getElementsByTagName("string")
        val out = LinkedHashMap<String, String>()
        for (index in 0 until nodes.length) {
            val node = nodes.item(index)
            val name = node.attributes.getNamedItem("name").nodeValue
            assertFalse("$folder names $name twice", out.containsKey(name))
            out[name] = node.textContent
        }
        return out
    }

    /** Decision 1988: the texts that change with a count, each by its quantities. */
    private fun plurals(folder: String): Map<String, Map<String, String>> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(mainDir(), "res/$folder/strings.xml")).getElementsByTagName("plurals")
        val out = LinkedHashMap<String, Map<String, String>>()
        for (index in 0 until nodes.length) {
            val plural = nodes.item(index) as org.w3c.dom.Element
            val items = plural.getElementsByTagName("item")
            val name = plural.getAttribute("name")
            assertFalse("$folder names $name twice", out.containsKey(name))
            out[name] = (0 until items.length).map { items.item(it) as org.w3c.dom.Element }
                .associate { it.getAttribute("quantity") to it.textContent }
        }
        return out
    }

    private val argument = Regex("""%(\d+)\$[sdf]|%(\d+)\$\.\d+f""")

    private fun arguments(text: String): List<String> =
        argument.findAll(text.replace("%%", "")).map { it.value }.sorted().toList()

    @Test
    fun threeLanguages_nameTheSameStrings() {
        val english = strings("values")
        assertTrue(english.size > 200)
        for (folder in languages.drop(1)) {
            val other = strings(folder)
            assertEquals("$folder: strings missing", emptySet<String>(), english.keys - other.keys)
            assertEquals("$folder: strings English does not have", emptySet<String>(), other.keys - english.keys)
            assertEquals("$folder: how many strings", english.size, other.size)
        }
    }

    @Test
    fun threeLanguages_takeTheSameArguments_andLeaveNoStringEmpty() {
        val english = strings("values")
        for (folder in languages.drop(1)) {
            val other = strings(folder)
            for ((name, text) in english) {
                val translated = other.getValue(name)
                assertTrue("$folder/$name is empty", translated.isNotBlank())
                assertEquals("$folder/$name takes other arguments", arguments(text), arguments(translated))
            }
        }
    }

    /**
     * Decision 1988: English says one and many apart, Chinese and Japanese have one
     * form; each takes the same arguments, and each is asked for by its count.
     */
    @Test
    fun pluralTexts_areSaidInEveryLanguage_andAskedForByTheirCount() {
        val english = plurals("values")
        assertEquals(24, english.size)
        assertTrue(english.keys.none { it in strings("values") })
        for ((name, forms) in english) {
            assertEquals(name, listOf("one", "other"), forms.keys.toList())
            assertTrue("$name says one as it says many", forms.getValue("one") != forms.getValue("other"))
            assertEquals(name, arguments(forms.getValue("other")), arguments(forms.getValue("one")))
        }
        for (folder in languages.drop(1)) {
            val other = plurals(folder)
            assertEquals(folder, english.keys.toList(), other.keys.toList())
            for ((name, forms) in other) {
                assertEquals("$folder/$name", listOf("other"), forms.keys.toList())
                val text = forms.getValue("other")
                assertTrue("$folder/$name", text.isNotBlank() && text != english.getValue(name).getValue("other"))
                assertEquals("$folder/$name", arguments(english.getValue(name).getValue("other")), arguments(text))
            }
        }
        val sources = File(mainDir(), "kotlin").walkTopDown().filter { it.extension == "kt" }.joinToString("\n") { it.readText() }
        for (name in english.keys) {
            assertTrue("$name is not shown", Regex("""pluralStringResource\(\s*R\.plurals\.$name,""").containsMatchIn(sources))
            assertFalse("$name is asked for as a string", Regex("""R\.string\.$name\b""").containsMatchIn(sources))
        }
        // A sentence with several counts takes each as a text of its own.
        assertEquals("1 line", english.getValue("finance_network_lines_fmt").getValue("one").format(1))
        assertEquals("%1\$s · %2\$s · %3\$s · %4\$s", strings("values").getValue("finance_network_assets_fmt"))
        assertEquals("+2 transfers", english.getValue("line_stop_transfer_fmt").getValue("other").format(2))
    }

    @Test
    fun whatTheDecisionShows_isSaidInEveryLanguage() {
        val needed = listOf(
            "load_failed_title", "load_failed_message", "load_failed_engine_message",
            "action_retry", "action_close_game", "action_dismiss",
            "notice_earlier_save_opened", "notice_saves_unreadable",
            "notice_paused_lines_not_restored", "notice_autosave_failed",
            "feedback_save_loaded_paused_lines_fmt", "saves_autosave_previous_label",
            "train_follow_unavailable",
            "new_game_mode_management", "new_game_mode_management_sub",
            "new_game_mode_free", "new_game_mode_free_sub", "new_game_taiwan_free_sub",
        )
        for (folder in languages) {
            val table = strings(folder)
            for (name in needed) assertTrue("$folder lacks $name", table[name]?.isNotBlank() == true)
            // The page that says the game did not open no longer prints GameCore's own words.
            assertFalse("$folder still has load_failed", table.containsKey("load_failed"))
            assertFalse(table.getValue("load_failed_message").contains("%"))
        }
        // Each language says it in its own words, not the English left in place.
        val english = strings("values")
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in needed - "action_dismiss") {
                assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
            }
        }
    }

    @Test
    fun failedPage_offersRetryAndAWayOut_andPrintsNoRawReason() {
        val screen = source("GameScreen.kt")
        val start = screen.indexOf("private fun LoadFailedCard(")
        assertTrue(start >= 0)
        val body = screen.substring(start, screen.indexOf("\n@Composable", start))
        assertTrue(body.contains("R.string.action_retry"))
        assertTrue(body.contains("R.string.action_close_game"))
        assertTrue(body.contains("onClick = onRetry"))
        // The detail goes to the log, never into a Text.
        assertTrue(body.contains("Log.e("))
        assertFalse(Regex("""text\s*=\s*detail""").containsMatchIn(body))
        assertFalse(screen.contains("current.reason"))
        assertTrue(screen.contains("onRetry = { session.retry() }"))

        val session = source("GameSession.kt")
        assertTrue(session.contains("class Failed(val failure: LoadFailure, val detail: String)"))
        assertTrue(session.contains("catch (failure: LinkageError)"))
        assertTrue(source("MainActivity.kt").contains("onCloseGame = { finish() }"))
    }

    @Test
    fun newGame_asksTheModeInsteadOfAlwaysManaging() {
        val screen = source("GameScreen.kt")
        assertFalse(screen.contains("managementMode = true"))
        // Decision 1421 & 2593: the mode the player chose goes through the unified region picker and unsaved-changes question.
        assertTrue(screen.contains("startRegionNewGame(label, \"taiwan\", managementMode)"))
        assertTrue(screen.contains("PendingWorldSwitch.RegionNewGame(label, decision.regionId, managementMode, decision.claimedFreeMap, newGameOptions.options)"))
        assertTrue(screen.contains("managementMode = request.managementMode"))
        val panel = source("ui/panels/InteractivePanels.kt")
        assertTrue(panel.contains("R.string.new_game_mode_management"))
        assertTrue(panel.contains("R.string.new_game_mode_free"))
        assertTrue(panel.contains("onStartTaiwanNewGame(taiwanTitle, newGameManaged)"))
    }

    @Test
    fun trainList_hasNoCap_andFollowingGoesByNumber() {
        val screen = source("GameScreen.kt")
        assertFalse(screen.contains("train3dCount ?: 0, 16)"))
        assertFalse(screen.contains("trackedTrainIndex"))
        // Decision 1715: the list may be narrowed to a line, and is still keyed by the train's number.
        assertTrue(screen.contains("key = { index -> trainIdAt(liveFrame.trains3d, rows[index]) }"))
        assertTrue(screen.contains("session.followTrain(id)"))
        assertTrue(screen.contains("followedTrainFlow = session.followedTrain"))

        val map = source("FilamentMap3D.kt")
        assertFalse(map.contains("trackedTrainIndex"))
        assertTrue(map.contains("trainIndexOf(frame.trains3d, trainRows, followedId)"))
        // Decision 1421: the followed train is drawn through the budget, which never leaves it out.
        assertFalse(map.contains("drawnTrainIndex"))
        assertTrue(map.contains("trainBudget.select(frame.trains3d, trainRows, followedRow,"))
    }

    @Test
    fun whatDecision1421Shows_isSaidInEveryLanguage_withNoArguments() {
        val needed = listOf(
            "notice_crashed_save_skipped", "notice_crashed_saves_skipped_demo",
            "action_cancel",
            "unsaved_switch_title", "unsaved_switch_message",
            "unsaved_switch_save_action", "unsaved_switch_discard_action",
        )
        val english = strings("values")
        // Decision 1703 added the 20 strings of the sources tab and the 3D map's OpenStreetMap credit;
        // decision 1712 the clay overview switch's two; decision 1715 the fleet overview's and
        // the train diagram's 17; decision 1717 the saves' health line's and the storage tab's 34;
        // decision 1724 the operations advisors' cards' 24; decision 1727 the departure board's,
        // overtaking's and traction power's 13; decision 1734 the train look picker's and the
        // last six advisor cards' 86; decision 1741 the map picker's 14 and the live advisor notes' 3;
        // decision 1745 the launch maps' 2D and 3D storage rows' 10; decision 1748 the first
        // five minutes' coach cards' 9 and the 3D station pin's action name; decision 1762 the
        // sources tab's 7 by-map and licence-viewer strings, and took the corner's own label away;
        // decision 1769 the device memory tier, guard status and prior low-memory exit strings (8);
        // decision 1771 TalkBack action labels for follow card, headway stepper and source links (6);
        // decision 1814 3D Compatibility Mode (OpenGL) toggle and safe 3D/2D fallback notices (4);
        // decision 1838 the 3D camera's places on each map, their lines and the plain wording (22);
        // decision 1842 the network overview's 12 and the train look on the line's page (2);
        // decision 1853 the station cutaway's 32;
        // decision 1862 the air routes' 19 and the timetable card's 11;
        // decision 1867 the problem report by email's 4;
        // decision 1907 the current place's TalkBack line;
        // decision 1950 the network overview's three layers and their keys (19);
        // decision 1962 the fleet's status filters' 12;
        // decision 1970 the rail-level view's 2 and the network overview's and a line page's way to each other (7);
        // decision 1983 the northern Taiwan landmarks pack's name;
        // decision 1988 took away 5 nothing showed, and made 15 plurals (pluralTexts_…);
        // decision 2006 the 3D map's compass;
        // decision 2007 the storage tab's map downloads and why one failed (20, and a plural);
        // decision 2017 the festive decorations' switch (2);
        // decision 2034 the network's records and its postcard (10);
        // decision 2223 the goals and the opening festival (41);
        // decision 2250 a download that waits for the player, and removing a downloaded map (12);
        // decision 2314 the cars of a line's trains (9), and the sights and the local food (15);
        // decision 2323 the railway passport's page (4);
        // decision 2325 the photo mode (19);
        // decision 2330 the 3D map's street traffic (6);
        // decision 2441 building, upgrading and demolishing a station's shops (10);
        // decision 2464 the trains' appearance on a line's page (8);
        // decision 2510 global PAD cleanup summary notices (3);
        // decision 2515 what became of expanding a station (6);
        // decision 2556 the all-maps unlock's purchase page, results and settings (34);
        // decision 2559 a load's progress, and a cold start the player cancelled (8);
        // decision 2607 took away the 2D map's switch (4), and gave the whole network's button its word.
        assertEquals(857, english.size)
        for (folder in languages) {
            val table = strings(folder)
            assertEquals("$folder: how many strings", 857, table.size)
            for (name in needed) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                assertTrue("$folder/$name takes arguments", arguments(text!!).isEmpty() && !text.contains('%'))
            }
            // What the player reads names no file, no slot's own name and no program.
            for (name in needed) {
                val text = table.getValue(name).lowercase()
                for (word in listOf("sentinel", "autosave_prev", "gamecore", ".json", "crc")) {
                    assertFalse("$folder/$name says $word", text.contains(word))
                }
            }
        }
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in needed) {
                assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
            }
        }
        // Each is shown: the two notices in the notice card, the rest in the question.
        val screen = source("GameScreen.kt")
        for (name in needed) assertTrue("$name is not shown", screen.contains("R.string.$name"))
        assertTrue(screen.contains("SessionNotice.CRASHED_SAVE_SKIPPED -> R.string.notice_crashed_save_skipped"))
        assertTrue(
            screen.contains("SessionNotice.CRASHED_SAVES_SKIPPED_BUNDLED_OPENED -> R.string.notice_crashed_saves_skipped_demo"),
        )
    }

    @Test
    fun decision1717_savesHealthAndStorageTab_areSaidInEveryLanguage_andWired() {
        val needed = listOf(
            "settings_tab_storage",
            "save_health_attention_title", "save_health_recovery_title",
            "save_health_issue_damaged_fmt", "save_health_issue_paused_lines_fmt", "save_health_issue_interrupted_fmt",
            "save_health_issue_failed_launch", "save_health_backup_present", "save_health_backup_missing",
            "save_health_recovery_hint",
            "storage_device_heading", "storage_free_fmt", "storage_unavailable",
            "storage_tier_comfortable", "storage_tier_low", "storage_tier_critical",
            "storage_saves_fmt", "storage_packs_heading", "storage_pack_usage_fmt",
            "storage_region_taipei", "storage_region_taipei_north", "storage_region_taiwan_south", "storage_region_kansai",
            "storage_region_kyushu", "storage_region_hong_kong", "storage_region_rovaniemi",
            "storage_status_bundled", "storage_status_installed", "storage_status_not_installed",
            "storage_status_damaged", "storage_status_partial",
            "storage_cleanup_action_fmt", "storage_cleanup_hint", "storage_cleanup_done_fmt",
        )
        assertEquals(34, needed.toSet().size)
        val english = strings("values")
        for (folder in languages) {
            val table = strings(folder)
            for (name in needed) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                // What the player reads names no file, no folder and no program.
                for (word in listOf("m3da", ".part", "sentinel", "autosave_prev", "gamecore", ".json", "crc", "statfs", "assetpacks")) {
                    assertFalse("$folder/$name says $word", text!!.lowercase().contains(word))
                }
                // No unreleased region is offered.
                for (word in listOf("tokyo", "nagoya", "hokuriku", "東京", "名古屋", "北陸")) {
                    assertFalse("$folder/$name names $word", text!!.lowercase().contains(word))
                }
            }
        }
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in needed) {
                assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
            }
        }

        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in needed) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        assertTrue(panel.contains("const val SETTINGS_TAB_STORAGE: Int = 3"))
        assertTrue(panel.contains("if (saveHealth != null) SaveHealthBanner(report = saveHealth)"))
        assertTrue(panel.contains("StorageTabContent("))
        assertTrue(panel.contains("if (snapshot.reclaimableBytes > 0L) {"))
        // Every new parameter has a default, so every caller stays as it was.
        assertTrue(panel.contains("saveHealth: SaveHealthReport? = null,"))
        assertTrue(panel.contains("storageSnapshot: MapPackStorageSnapshot? = null,"))
        assertTrue(panel.contains("lastCleanupFreedBytes: Long? = null,"))
        assertTrue(panel.contains("onCleanupStorageRemnants: () -> Unit = {},"))

        // The screen reads both off the main thread and hands them in.
        val screen = source("GameScreen.kt")
        val leaf = screen.substring(screen.indexOf("private fun SettingsPanelLeaf("), screen.indexOf("private fun bundledAssetSize("))
        assertTrue(leaf.contains("withContext(Dispatchers.IO)"))
        assertTrue(leaf.contains("SaveHealthAdvisor.inspect(File(filesDir, SaveSlotRepository.SAVES_FOLDER), saveSlots)"))
        assertTrue(leaf.contains("MapPackStorageAdvisor.inspect("))
        assertTrue(leaf.contains("MapPackStorageAdvisor.cleanupRemnants(RegionalM3daPackLocator.packRoot(filesDir))"))
        assertTrue(leaf.contains("StatFsStorageSpaceProbe(filesDir)"))
        assertTrue(screen.contains("HudPanel.SETTINGS -> SettingsPanelLeaf("))
        for (wire in listOf(
            "saveHealth = storage.saveHealth,", "storageSnapshot = storage.snapshot,",
            "lastCleanupFreedBytes = storage.lastCleanupFreedBytes,", "onCleanupStorageRemnants = storage.onCleanup,",
        )) {
            assertTrue("$wire is not wired", screen.contains(wire))
        }
    }

    @Test
    fun decision1745_launchMapsStorageRows_areSaidInEveryLanguage_andWired() {
        val needed = listOf(
            "storage_maps_heading", "storage_region_taiwan", "storage_layer_2d_fmt", "storage_layer_3d_fmt",
            "storage_region_total_fmt", "storage_maps_total_fmt", "storage_store_managed", "storage_store_managed_hint",
            "storage_pressure_low", "storage_pressure_critical",
        )
        assertEquals(10, needed.toSet().size)
        val english = strings("values")
        for (folder in languages) {
            val table = strings(folder)
            for (name in needed) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                val lower = text!!.lowercase()
                for (word in listOf("pmtiles", "m3da", ".part", "assetpacks", "mappack", "scene3d", "statfs", "play asset", "maplibre")) {
                    assertFalse("$folder/$name says $word", lower.contains(word))
                }
            }
            assertEquals(2, arguments(table.getValue("storage_layer_2d_fmt")).size)
            assertEquals(2, arguments(table.getValue("storage_layer_3d_fmt")).size)
        }
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in needed) {
                assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
            }
        }
        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in needed) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        assertTrue(panel.contains("storageCombined: CombinedMapPackStorageReport? = null,"))
        assertTrue(panel.contains("CombinedStorageSection(combined = combined") || panel.contains("CombinedStorageSection(\n            combined = combined,"))
        assertTrue(panel.contains("if (combined.totalRemnantBytes > 0L || cleanablePadPacks.isNotEmpty()) {"))

        val screen = source("GameScreen.kt")
        val leaf = screen.substring(screen.indexOf("private fun SettingsPanelLeaf("), screen.indexOf("private fun bundledAssetSize("))
        assertTrue(leaf.contains("MapPackStorageAdvisor.inspectCombined("))
        assertTrue(leaf.contains("MapPackStorageAdvisor.cleanupBasemapRemnants(RegionalBasemapPackLocator.packRoot(filesDir))"))
        assertTrue(screen.contains("storageCombined = storage.combined,"))
    }

    @Test
    fun decision2007_mapDownloads_areSaidInEveryLanguage_andWired() {
        val shown = listOf(
            "storage_download_2d_action", "storage_download_3d_action", "storage_download_2d_fmt", "storage_download_3d_fmt",
            "storage_download_preparing", "storage_download_progress_fmt", "storage_download_progress_unknown_fmt",
            "storage_download_part_fmt", "storage_download_verifying", "storage_download_done", "storage_download_cancelled",
            // Decision 2250.
            "storage_download_wait_wifi", "storage_download_wait_permission",
            "storage_download_use_mobile_action", "storage_download_allow_action",
        )
        val errors = listOf(
            "storage_download_error_space_fmt", "storage_download_error_connection", "storage_download_error_link",
            "storage_download_error_check", "storage_download_error_busy", "storage_download_error_write",
            "storage_download_error_not_offered", "storage_download_error_built_in", "storage_download_error_running",
            "storage_download_error_confirm",
        )
        val needed = shown + errors
        val english = strings("values")
        assertEquals(needed.toSet(), english.keys.filter { it.startsWith("storage_download_") }.toSet())
        // What the player reads names no file, folder, address, check or program.
        val technical = listOf(
            "pmtiles", "m3da", ".part", ".json", "assetpacks", "mappack", "scene3d", "statfs", "maplibre", "filament", "manifest", "sha",
            "checksum", "http", "url", "redirect", "server", "cdn", "byte", "folder", "file", "清單", "檔", "資料夾", "伺服器", "網址", "轉址",
            "校驗", "雜湊", "ファイル", "フォルダ", "サーバ", "リダイレクト", "ハッシュ",
        )
        for (folder in languages) {
            val table = strings(folder)
            val texts = needed.associateWith { table.getValue(it) } + plurals(folder).getValue("storage_download_partial_fmt")
            for ((name, text) in texts) {
                assertTrue("$folder/$name", text.isNotBlank())
                for (word in technical) assertFalse("$folder/$name says $word", text.lowercase().contains(word))
                assertFalse("$folder/$name says a status", Regex("""\b[1-5]\d\d\b""").containsMatchIn(text))
            }
            for (name in listOf("storage_download_progress_fmt", "storage_download_part_fmt", "storage_download_error_space_fmt")) {
                assertEquals("$folder/$name", 2, arguments(table.getValue(name)).size)
            }
        }
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in needed) assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
        }

        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in shown) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        val hub = source("MapPackDownloadHub.kt")
        for (name in errors) assertTrue("$name is not shown", hub.contains("R.string.$name"))
        // No download, no rows: the tab stays as it was, for a caller that gives none too.
        assertTrue(panel.contains("packDownloads: MapPackDownloadControls? = null,"))
        assertTrue(panel.contains("if (downloads != null) RegionDownloadRows("))
        val rows = panel.substring(panel.indexOf("private fun RegionDownloadRows("), panel.indexOf("private fun downloadStatusText("))
        assertTrue(rows.contains("state.isUnderWay -> R.string.action_cancel"))
        assertTrue(rows.contains("state.isRetryable -> R.string.action_retry"))
        assertTrue(rows.contains("if (action != null) {"))
        assertFalse("a button that does nothing", rows.contains("enabled ="))
        val section = panel.substring(panel.indexOf("private fun CombinedStorageSection("), panel.indexOf("private fun CombinedRegionRow("))
        assertTrue(section.contains("if (!isDownloading) {"))

        // One hub, with no address yet; its tokens reach the 3D map, the storage tab and the new game's maps.
        val screen = source("GameScreen.kt")
        assertEquals(2, screen.split("MapPackDownloadHub(\n").size)
        assertTrue(screen.contains("sceneManifestUrl = null,") && screen.contains("basemapManifestUrl = null,"))
        val map = screen.substring(screen.indexOf("                    FilamentMap3D(\n"), screen.indexOf("SpeedLinesOverlay(speedLines"))
        assertTrue(map.contains("externalRegionalReloadToken = regionalPackReloadToken,"))
        assertTrue(screen.contains("val regionalPackReloadToken = packDownloadHub?.scene3DReloadToken?."))
        val regions = screen.substring(screen.indexOf("val availableRegionIds by produceState("), screen.indexOf("val regionEntitlement = "))
        assertTrue(regions.contains("packStorageRefreshToken,"))
        val leaf = screen.substring(screen.indexOf("private fun SettingsPanelLeaf("), screen.indexOf("private fun bundledAssetSize("))
        assertTrue(leaf.contains("packDownloadHub?.takeIf { it.isDownloadEnabled }"))
        assertTrue(leaf.contains("LaunchedEffect(storageRevision, downloadedRevision, downloadHub) {"))
        assertTrue(leaf.indexOf("downloadHub?.awaitWritten()") in 0 until leaf.indexOf("MapPackStorageAdvisor.cleanupRemnants("))
        assertTrue(screen.contains("packDownloads = storage.packDownloads,"))

        // Both what reads the region's trains and what reads its landmarks begin again with the token.
        val filament = source("FilamentMap3D.kt")
        assertTrue(filament.contains("externalRegionalReloadToken: Int = 0,"))
        val reload = "LaunchedEffect(controller, regionFlow, regionalPackRoot, regionalReloadEpoch, externalRegionalReloadToken) {"
        val effects = filament.split(reload).drop(1)
        assertEquals(2, effects.size)
        assertTrue(effects[0].contains("RegionalM3daRuntimeResolver.loadTrainMeshes("))
        assertTrue(effects[1].take(2_000).contains("loadRegionalLandmarks(region, regionalPackRoot, memoryDegraded, installedScenes, latestRegionalExternalRootFor)"))
    }

    @Test
    fun decision2250_waitingForThePlayer_andRemovingAMap_areSaidInEveryLanguage_andWired() {
        val needed = listOf(
            "storage_remove_action_fmt", "storage_remove_confirm_fmt", "storage_remove_confirm_action", "storage_remove_in_use",
            "storage_remove_running", "storage_remove_done_fmt", "storage_remove_failed",
        )
        val english = strings("values")
        assertEquals(needed.toSet(), english.keys.filter { it.startsWith("storage_remove_") }.toSet())
        for (folder in languages) {
            val table = strings(folder)
            for (name in needed) {
                val text = table.getValue(name)
                assertEquals("$folder/$name", if (name.endsWith("_fmt")) 1 else 0, arguments(text).size)
                for (word in listOf("pmtiles", "m3da", "assetpacks", "mappack", "scene3d", "removepack", "asset delivery")) {
                    assertFalse("$folder/$name says $word", text.lowercase().contains(word))
                }
                if (folder != languages.first()) assertTrue("$folder/$name is the English", text != english.getValue(name))
            }
        }
        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in needed) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        // Asked for twice, and never the map being played.
        val row = panel.substring(panel.indexOf("private fun RegionRemovalRow("), panel.indexOf("private fun downloadStatusText("))
        assertTrue(row.indexOf("if (isPlaying) {") in 0 until row.indexOf("onClick = onAsk"))
        assertTrue(row.indexOf("onClick = onAsk") in 0 until row.indexOf("onClick = onRemove"))

        // The store's dialog has the activity, its answer reaches the hub, and the game is saved before it opens.
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("PlayConfirmationDialogHost(playAssetDelivery) { accepted -> packDownloadHub?.confirmationAnswered(accepted) }"))
        assertTrue(screen.contains("beforeConfirmation = { session.autosaveIfChanged() },"))
        assertTrue(screen.contains("onConfirm = { region, layer -> hub.confirm(region, layer) },"))
        assertTrue(screen.contains("onRemove = { region -> hub.remove(region, activeRegionId = latestActiveRegionId) },"))
        val adapter = source("AndroidPlayAssetPackDeliverySource.kt")
        assertTrue(adapter.contains("manager.showConfirmationDialog(launcher)"))
        assertTrue(adapter.contains("manager.removePack(pack.packName)"))
        // The store's files are the store's to delete.
        for (name in listOf("AndroidPlayAssetPackDeliverySource.kt", "MapPackDownloadHub.kt")) {
            assertFalse(name, Regex("""\.delete(Recursively)?\(""").containsMatchIn(source(name)))
        }
    }

    @Test
    fun decision2510_globalPadCleanup_isSaidInEveryLanguage_andWired() {
        val needed = listOf(
            "storage_cleanup_partial_fmt",
            "storage_cleanup_failed",
            "storage_cleanup_skipped_in_use",
        )
        val english = strings("values")
        for (folder in languages) {
            val table = strings(folder)
            for (name in needed) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                val expectedArgs = if (name == "storage_cleanup_partial_fmt") 2 else 0
                assertEquals("$folder/$name", expectedArgs, arguments(text!!).size)
                val lower = text.lowercase()
                for (word in listOf("pmtiles", "m3da", ".part", "assetpacks", "mappack", "scene3d", "removepack", "asset delivery", "play asset")) {
                    assertFalse("$folder/$name says $word", lower.contains(word))
                }
                if (folder != languages.first()) {
                    assertTrue("$folder/$name is the English", text != english.getValue(name))
                }
            }
        }
        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in needed) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        assertTrue(panel.contains("lastCleanupSummary: GlobalCleanupSummary? = null,"))
        assertTrue(panel.contains("CleanupResultNotice("))

        val screen = source("GameScreen.kt")
        val leaf = screen.substring(screen.indexOf("private fun SettingsPanelLeaf("), screen.indexOf("private fun bundledAssetSize("))
        assertTrue(leaf.contains("activeRegionId: String? = null,"))
        assertTrue(leaf.contains("packDownloadHub?.cleanupPadPacks(activeRegionId = latestActiveRegionId)"))
        assertTrue(leaf.contains("packDownloadHub?.sceneFilesRemoved()"))
        assertTrue(screen.contains("activeRegionId = ops.activeRegionId,"))
        assertTrue(screen.contains("lastCleanupSummary = storage.lastCleanupSummary,"))
    }

    @Test
    fun decision1748_coachCardsAndLabels_areSaidInEveryLanguage_andWired() {
        val texts = mapOf(
            "values" to mapOf(
                "coach_buy_first_line" to "Tap Build, then pick a real line to buy.",
                "coach_set_headway" to "Tap your line to set how often trains run.",
                "coach_follow_in_3d" to "Tap Follow to ride along in 3D.",
                "coach_camera_3d_gestures" to "Drag to turn, pinch to zoom, two fingers to move. Drag two fingers up, side by side, to see the skyline.",
                "coach_check_finance" to "Tap Finance to see today\\'s fares and costs.",
                "coach_got_it" to "Got it",
            ),
            "values-zh-rTW" to mapOf(
                "coach_buy_first_line" to "點「建設」，挑一條真實路線收購。",
                "coach_set_headway" to "點你的路線，設定多久一班。",
                "coach_follow_in_3d" to "點「跟隨」，用 3D 跟著列車走。",
                "coach_camera_3d_gestures" to "拖曳旋轉，雙指縮放，兩指移動。兩指並排往上推，可以平視天際線。",
                "coach_check_finance" to "點「財務」看今天的票收與開銷。",
                "coach_got_it" to "知道了",
            ),
            "values-ja" to mapOf(
                "coach_buy_first_line" to "「建設」をタップして、買収する実在の路線を選びましょう。",
                "coach_set_headway" to "路線をタップして、運転間隔を決めましょう。",
                "coach_follow_in_3d" to "「追従」をタップすると、3Dで列車を追いかけられます。",
                "coach_camera_3d_gestures" to "ドラッグで回転、ピンチで拡大縮小、2本指で移動。2本指を横に並べて上へ動かすと、街のスカイラインを見渡せます。",
                "coach_check_finance" to "「財務」をタップして、今日の運賃収入と費用を確認しましょう。",
                "coach_got_it" to "わかりました",
            ),
        )
        val labels = listOf("coach_step_indicator_fmt", "coach_step_a11y_fmt", "coach_dismiss_a11y", "a11y_open_station")
        for (folder in languages) {
            val table = strings(folder)
            for ((name, text) in texts.getValue(folder)) assertEquals("$folder/$name", text, table[name])
            for (name in labels) assertTrue("$folder lacks $name", table[name]?.isNotBlank() == true)
            assertEquals(2, arguments(table.getValue("coach_step_indicator_fmt")).size)
            assertEquals(2, arguments(table.getValue("coach_step_a11y_fmt")).size)
        }
        // The same words as iOS: Follow, and the light rail tag.
        assertEquals("跟隨", strings("values-zh-rTW")["tool_follow"])
        assertEquals("追従", strings("values-ja")["tool_follow"])
        assertEquals("ライトレール", strings("values-ja")["build_tag_light_rail"])

        val along = source("ui/components/AlongComponents.kt")
        val tile = along.indexOf("fun AlongHudIconTile(").let { along.substring(it, minOf(along.length, it + 4000)) }
        assertTrue(tile.contains("this.contentDescription = contentDescription"))
        assertTrue(tile.contains("role = Role.Button"))

        val pins = source("ui/components/LeaderPins3DOverlay.kt")
        assertTrue(pins.contains(".minimumInteractiveComponentSize()"))
        assertTrue(pins.indexOf(".minimumInteractiveComponentSize()") < pins.indexOf(".size(pin.capsuleFrame.width.dp"))
        assertTrue(pins.contains(".clickable(role = Role.Button, onClickLabel = openStationLabel)"))
        assertTrue(pins.contains("stringResource(R.string.a11y_open_station)"))

        val screen = source("GameScreen.kt")
        val panels = source("ui/panels/InteractivePanels.kt")
        for ((text, start, end) in listOf(
            Triple(screen, "private fun SettingsSwitchRow(", "role = Role.Switch"),
            Triple(panels, "internal fun InteractiveSwitchRow(", "role = Role.Switch"),
        )) {
            val row = text.indexOf(start).let { text.substring(it, minOf(text.length, it + 2500)) }
            assertTrue("$start toggles", row.contains(".toggleable("))
            assertTrue("$start is a switch", row.contains(end))
            assertTrue("$start says its state", row.contains("stateDescription = stateText"))
            assertFalse("$start still clicks", row.contains(".clickable(interactionSource = interactionSource, indication = null, onClick = onToggle)"))
        }

        assertTrue(screen.contains("FirstFiveMinCoachHudSlot("))
        assertTrue(screen.contains("FirstFiveMinCoach.complete(done, context)"))
        assertTrue(screen.contains("FirstFiveMinCoach.current(done, context)"))
        assertTrue(screen.contains("liveRegion = LiveRegionMode.Polite"))
        assertTrue(screen.contains(".heightIn(min = 48.dp)"))
        assertTrue(screen.contains(".clickable(role = Role.Button, onClickLabel = dismissLabel, onClick = onDismiss)"))
        assertTrue(screen.contains("miniMapPrefs?.loadCoachStepsDone()"))
        assertTrue(screen.contains("miniMapPrefs?.saveCoachStepsDone(next)"))
        for (name in texts.getValue("values").keys + labels) {
            val shownIn = if (name == "a11y_open_station") pins else screen
            assertTrue("$name is not shown", shownIn.contains("R.string.$name"))
        }
        // No timer takes a card away.
        val slot = screen.substring(screen.indexOf("private fun FirstFiveMinCoachHudSlot("), screen.indexOf("private fun FirstFiveMinCoachCard("))
        assertFalse(slot.contains("delay("))
    }

    @Test
    fun decision1758_followWordingRowRolesAndMappedPacks() {
        // Follow is 跟隨 / 追従 everywhere, as iOS says it; 追蹤 stays only where it means tracking a person.
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        assertEquals("跟隨列車", zh["preset_train"])
        assertEquals("跟隨", zh["train_follow_action"])
        assertEquals("跟隨中", zh["train_follow_active"])
        assertEquals("列車追従", ja["preset_train"])
        assertEquals("追従", ja["train_follow_action"])
        assertEquals("追従中", ja["train_follow_active"])
        assertEquals(emptyList<String>(), ja.filterValues { it.contains("追尾") }.keys.toList())
        assertEquals(listOf("sources_privacy_body"), zh.filterValues { it.contains("追蹤") }.keys.toList())

        // Every clickable row, card and pill in the two panel files is announced as a button.
        for (path in listOf("ui/panels/OperationalPanels.kt", "ui/panels/InteractivePanels.kt")) {
            val text = source(path)
            val clicks = Regex("""\.clickable\(([^)]*)\)""").findAll(text).map { it.groupValues[1] }.toList()
            assertTrue("$path has no clickable", clicks.isNotEmpty())
            for (args in clicks) assertTrue("$path: .clickable($args) has no Role.Button", args.contains("role = Role.Button"))
            assertTrue(text.contains("import androidx.compose.ui.semantics.Role"))
        }
        assertTrue(source("ui/panels/InteractivePanels.kt").contains("role = Role.Switch"))

        // A regional pack on the disk is mapped, not read onto the heap.
        val asset = source("Scene3DAsset.kt")
        assertTrue(asset.contains("FileChannel.MapMode.READ_ONLY"))
        assertTrue(asset.contains("RandomAccessFile(file, \"r\").channel.use"))
        assertFalse(asset.contains("file.readBytes()"))
    }

    @Test
    fun theProbeWorkflowRunsTheseTests() {
        val workflow = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-probe.yml")
        assertTrue("${workflow.path} was not found", workflow.isFile)
        val text = workflow.readText()
        val start = text.indexOf("\n  unit-tests:")
        assertTrue("no unit-tests job", start >= 0)
        val next = Regex("""\n  [a-z][a-z-]*:\n""").find(text, start + 1)?.range?.first ?: text.length
        val job = text.substring(start, next)
        // On Linux with the runner's JDK 17, waiting for no Swift build, and not left to pass when it fails.
        assertTrue(job.contains("runs-on: ubuntu-24.04"))
        // Decision 2433: only waits for `changes` to skip `[未完成，交接]` WIP drafts, never a Swift build.
        assertTrue(job.contains("needs: changes"))
        assertFalse(job.contains("continue-on-error"))
        assertTrue(job.contains("JAVA_HOME_17_X64"))
        assertTrue(job.contains("./gradlew --no-daemon :app:testDebugUnitTest -x checkJniLibs"))
        // No test was skipped or filtered out, and the count is checked against the reports.
        assertFalse(job.contains("--tests"))
        assertTrue(job.contains("app/build/test-results/testDebugUnitTest"))
        // Nor is it left out for some changes: whatever starts the workflow (except WIP-skipped drafts) runs it.
        assertTrue(job.contains("needs.changes.outputs.wip_skip != 'true'"))
        assertFalse(job.contains("swift_probe"))
        assertFalse(job.contains("app_build"))
    }

    @Test
    fun decision2265_anySwiftFileTheTestsReadStartsTheProbeWorkflow() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-probe.yml").readText()
        val paths = Regex("""\n    paths:\n((?:      - '[^']+'\n)+)""").find(text)!!.groupValues[1]
            .lines().filter { it.isNotBlank() }.map { it.trim().removePrefix("- '").removeSuffix("'") }
        for (folder in listOf("GameCore", "GameCoreC", "GameCoreJNI", "GamePresentation", "Map3DTrackLayout")) {
            assertTrue("Sources/$folder/** does not start the workflow", "Sources/$folder/**" in paths)
        }
        // The only paths left out are the three no Android test reads; the order matters, the last match wins.
        val leftOut = listOf(
            "!Sources/GamePresentation/WhatsNew.swift",
            "!Sources/GamePresentation/WhatsNewNext/**",
            "!Sources/GamePresentation/Resources/**",
        )
        assertEquals(leftOut, paths.filter { it.startsWith("!") })
        assertTrue(leftOut.all { paths.indexOf(it) > paths.indexOf("Sources/GamePresentation/**") })
    }

    @Test
    fun decision2265_onlyWhatTheEmulatorOrTheApkNeedsRunsThem() {
        val text = StringsAndWiringTestSources.repositoryFile(".github/workflows/android-probe.yml").readText()
        fun pattern(name: String) = Regex(Regex("""\n          $name='([^']+)'\n""").find(text)!!.groupValues[1])
        val core = pattern("core")
        val tests = pattern("tests")
        val app = pattern("app")
        assertTrue(text.contains("grep -Eq -e \"\$core\" -e \"\$tests\" <<<\"\$files\" || swift_probe=false\n"))
        assertTrue(text.contains("grep -Eq -e \"\$core\" -e \"\$app\" <<<\"\$files\" || app_build=false\n"))
        fun probe(path: String) = core.containsMatchIn(path) || tests.containsMatchIn(path)
        fun apk(path: String) = core.containsMatchIn(path) || app.containsMatchIn(path)

        // A presentation or track layout source runs the JVM tests alone.
        val emulatorSources = setOf("Map3DPortableMath.swift", "Map3DEMU3000.swift", "AndroidMath.swift", "AndroidScene3DPack.swift")
        for (folder in listOf("Sources/GamePresentation", "Sources/Map3DTrackLayout")) {
            val files = StringsAndWiringTestSources.repositoryFile(folder).listFiles { file -> file.extension == "swift" }!!.map { it.name }
            assertTrue("$folder has no Swift source", files.isNotEmpty())
            for (name in files) {
                assertEquals("$folder/$name", name in emulatorSources, probe("$folder/$name"))
                assertEquals("$folder/$name", name in emulatorSources, apk("$folder/$name"))
            }
            if (folder.endsWith("GamePresentation")) assertTrue(files.containsAll(emulatorSources))
        }
        assertFalse(probe("Sources/GamePresentation/Translations/Japanese_T_Z.swift"))
        for (path in listOf(
            "Package.swift", "Sources/GameCore/World/GameWorld.swift", "Sources/GameCoreC/Scene3D.swift",
            "Sources/GameCoreJNI/GameCoreJNI.c", "GoldenScenarios/economy-depth.json", "SaveFixtures/v118-venues.json",
            "ReplayFixtures/README.md", "tools/train-models/hashes.lock.json", "tools/android-probe/run-on-device.sh",
            ".github/workflows/android-probe.yml",
        )) {
            assertTrue(path, probe(path) && apk(path))
        }
        assertTrue(probe("Tests/GameCoreTests/SavedGameTests.swift"))
        assertFalse(apk("Tests/GameCoreTests/SavedGameTests.swift"))
        for (path in listOf("Android/app/build.gradle.kts", "RailwayGameApp/Resources/BaseMap/taiwan.pmtiles", "tools/basemap/sea_box.py")) {
            assertTrue(path, apk(path) && !probe(path))
        }

        // The heavy jobs ask for the answer, and the APK goes with the libraries it packs.
        fun job(name: String) = text.substringAfter("\n  $name:\n").split(Regex("""\n  [a-z][a-z-]*:\n"""))[0]
        for (name in listOf("build", "run")) assertTrue(name, job(name).contains("\n    if: needs.changes.outputs.swift_probe == 'true'\n"))
        assertTrue(job("jnilibs").contains("\n    if: needs.changes.outputs.app_build == 'true'\n"))
        assertTrue(job("apk").contains("needs: jnilibs\n"))
        assertFalse(job("apk").contains("\n    if:"))
    }

    @Test
    fun leavingTheScreenSaves_andLanguageOrTextSizeDoNotRestartTheGame() {
        val activity = source("MainActivity.kt")
        val stop = activity.substring(activity.indexOf("override fun onStop()"), activity.indexOf("override fun onDestroy()"))
        assertTrue(stop.contains("lastAutosaveTimedOut = !session.autosaveIfChanged(waitMillis = AUTOSAVE_WAIT_MILLIS)"))
        assertTrue(stop.indexOf("session.autosaveIfChanged") < stop.indexOf("super.onStop()"))
        assertTrue(activity.contains("session.close(waitMillis = ActivityShutdownWaitBudget.closeWaitMillis(lastAutosaveTimedOut))"))

        val session = source("GameSession.kt")
        assertTrue(session.contains("openColdStart(saveRepository.takeIf { continueSavedGame }, saveBridge, save)"))
        // The thread that ends the game saves first; it is woken, not interrupted.
        assertFalse(session.contains("loop.interrupt()"))

        val manifest = File(mainDir(), "AndroidManifest.xml").readText()
        val handled = Regex("""android:configChanges="([^"]+)"""").find(manifest)!!.groupValues[1].split('|').toSet()
        for (change in listOf("locale", "layoutDirection", "fontScale", "orientation", "screenSize", "uiMode", "density")) {
            assertTrue("the activity restarts on $change", change in handled)
        }
    }

    @Test
    fun sourcesTabAndOsmCredit_areSaidInEveryLanguage_andWired() {
        // Decision 1703 (Google Play 1.0, P0-6): privacy, credits and the independence notice.
        val panelStrings = listOf(
            "settings_tab_sources",
            "sources_privacy_heading", "sources_privacy_body",
            "sources_privacy_policy_action", "sources_support_action",
            "sources_credits_heading",
            "credit_osm_title", "credit_osm_detail",
            "credit_openmaptiles_title", "credit_openmaptiles_detail",
            "credit_maplibre_title", "credit_maplibre_detail",
            "credit_filament_title", "credit_filament_detail",
            "credit_swift_title", "credit_swift_detail",
            "sources_disclaimer_heading", "sources_disclaimer_body",
        )
        // Decision 1762: the corner's words come from DataSourceCreditsCatalog.map3DCorner, per map.
        val creditStrings = listOf("osm_attribution_description")
        val english = strings("values")
        for (folder in languages) {
            val table = strings(folder)
            for (name in panelStrings + creditStrings) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                assertTrue("$folder/$name takes arguments", arguments(text!!).isEmpty() && !text.contains('%'))
            }
            // The licences are named as they are, in every language.
            assertTrue(table.getValue("credit_osm_detail").contains("ODbL 1.0"))
            assertTrue(table.getValue("credit_openmaptiles_detail").contains("CC BY 4.0"))
            assertTrue(table.getValue("credit_maplibre_detail").contains("BSD-2-Clause"))
            assertTrue(table.getValue("credit_filament_detail").contains("Apache 2.0"))
            assertTrue(table.getValue("credit_swift_detail").contains("Apache 2.0"))
            assertTrue(table.getValue("osm_attribution_description").contains("© OpenStreetMap"))
        }
        // What is said, not named, is said in each language's own words.
        val translated = listOf(
            "settings_tab_sources", "sources_privacy_heading", "sources_privacy_body",
            "sources_privacy_policy_action", "sources_support_action", "sources_credits_heading",
            "credit_osm_title", "credit_osm_detail", "sources_disclaimer_heading", "sources_disclaimer_body",
            "osm_attribution_description",
        )
        for (folder in languages.drop(1)) {
            val table = strings(folder)
            for (name in translated) {
                assertTrue("$folder/$name is the English", table.getValue(name) != english.getValue(name))
            }
        }

        // The third settings tab shows every one of them and opens the two pages in a browser, safely.
        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in panelStrings) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        assertTrue(panel.contains("const val SETTINGS_TAB_SOURCES: Int = 2"))
        // Decision 1717 added the storage tab after it.
        assertTrue(panel.contains("initialTab.coerceIn(0, SETTINGS_TAB_STORAGE)"))
        assertTrue(panel.contains("""const val PRIVACY_POLICY_URL: String = "https://www.alongthelinegame.com/privacy""""))
        assertTrue(panel.contains("""const val SUPPORT_URL: String = "https://www.alongthelinegame.com/support""""))
        assertTrue(panel.contains("openExternalUrl(context, PRIVACY_POLICY_URL)"))
        assertTrue(panel.contains("openExternalUrl(context, SUPPORT_URL)"))
        val opener = panel.substring(panel.indexOf("private fun openExternalUrl("), panel.indexOf("private fun SourcesPrivacyTabContent("))
        assertTrue(opener.contains("} catch (_: Exception) {"))
        assertTrue(opener.contains("Intent(Intent.ACTION_VIEW, url.toUri())"))
        assertTrue(panel.contains("SourcesPrivacyTabContent(activeRegionId = activeRegionId)"))

        // The 3D map's credit opens that tab, and it and the station pins are mounted with the 3D map only.
        val screen = source("GameScreen.kt")
        for (name in creditStrings) assertTrue("$name is not shown", screen.contains("R.string.$name"))
        assertTrue(screen.contains("settingsInitialTab = SETTINGS_TAB_SOURCES"))
        assertTrue(screen.contains("settingsInitialTab = settingsInitialTab,"))
        assertTrue(screen.contains("onOpenSources = openSourcesAndLicences"))
        assertTrue(screen.contains("onSelectStation = openStationFromMapOrLine,"))
        val twoD = screen.indexOf("if (mode == ViewMode.MAP_2D) {")
        val filament = screen.indexOf("FilamentMap3D(", twoD)
        val pins = screen.indexOf("LeaderPins3DHudSlot(", filament)
        val credit = screen.indexOf("OsmAttribution3DHudSlot(", filament)
        val miniMap = screen.indexOf("MiniMap3DHudSlot(", filament)
        val hud = screen.indexOf("GameHudOverlay(", filament)
        assertTrue(twoD in 0 until filament)
        assertTrue("pins over the 3D map, under the small map", filament < pins && pins < miniMap)
        assertTrue("the credit under the HUD", filament < credit && credit < hud)
        assertTrue(screen.contains("LeaderPins3DOverlay("))
        // The 3D view itself is left as it was.
        val map = source("FilamentMap3D.kt")
        assertFalse(map.contains("LeaderPins"))
        assertFalse(map.contains("OpenStreetMap"))
    }

    @Test
    fun clayOverview_isSavedOffByDefault_switchedInTheCameraAndSettingsPanels_andDrawnBy3D() {
        // Decision 1712 / 2391: the iOS wording in all three languages.
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        assertEquals("Model View", en.getValue("setting_clay_overview_title"))
        assertEquals("模型視角", zh.getValue("setting_clay_overview_title"))
        assertEquals("模型ビュー", ja.getValue("setting_clay_overview_title"))
        assertEquals(
            "Turns the city into a clean miniature backdrop so tracks, trains, stations and water stand out.",
            en.getValue("setting_clay_overview_sub"),
        )
        assertEquals("將城市建築轉為素雅微縮模型風格，讓軌道、列車、車站與水岸更加醒目。", zh.getValue("setting_clay_overview_sub"))
        assertEquals("街並みを落ち着いた模型風に抑え、線路・列車・駅・水辺を際立たせます。", ja.getValue("setting_clay_overview_sub"))

        assertFalse(CLAY_OVERVIEW_DEFAULT)
        val prefs = source("AppPreferences.kt")
        assertTrue(prefs.contains("const val KEY_CLAY_OVERVIEW = \"clay_overview_3d\""))
        assertTrue(prefs.contains("fun loadClayOverview(defaultValue: Boolean = CLAY_OVERVIEW_DEFAULT): Boolean"))
        assertTrue(prefs.contains("fun saveClayOverview(enabled: Boolean)"))

        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("miniMapPrefs?.loadClayOverview() ?: CLAY_OVERVIEW_DEFAULT"))
        assertTrue(screen.contains("miniMapPrefs?.saveClayOverview(enabled)"))
        val filament = screen.indexOf("FilamentMap3D(")
        val filamentEnd = screen.indexOf("LeaderPins3DHudSlot(", filament)
        assertTrue("the 3D map draws it", screen.substring(filament, filamentEnd).contains("clayOverview = clayOverview,"))
        assertTrue(screen.contains("onClayOverviewChange = setClayOverview,"))
        val camera = screen.indexOf("private fun CameraPanelContent(")
        assertTrue("the 3D camera panel switches it", screen.indexOf("R.string.setting_clay_overview_title", camera) > camera)
        assertTrue(screen.contains("clayOverview = ops.clayOverview,"))

        val panels = source("ui/panels/InteractivePanels.kt")
        val settings = panels.indexOf("fun SettingsSavesPanelContent(")
        val tierHeading = panels.indexOf("R.string.settings_render_tier_heading", settings)
        val claySwitch = panels.indexOf("R.string.setting_clay_overview_title", settings)
        assertTrue("under the 3D display choices in Settings", tierHeading in settings until claySwitch)
        assertTrue(panels.contains("onToggle = { onClayOverviewChange(!clayOverview) },"))
    }

    /** A device's preferences, kept in [kept]: only the booleans [AppPreferencesStore] reads and writes. */
    private fun device(kept: MutableMap<String, Boolean>, files: MutableSet<String>): Context {
        lateinit var editor: SharedPreferences.Editor
        editor = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences.Editor::class.java)) { _, method, args ->
            when (method.name) {
                "putBoolean" -> editor.also { kept[args[0] as String] = args[1] as Boolean }
                "apply" -> null
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences.Editor
        val preferences = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) { _, method, args ->
            when (method.name) {
                "getBoolean" -> kept[args[0] as String] ?: args[1]
                "edit" -> editor
                else -> error("not kept here: ${method.name}")
            }
        } as SharedPreferences
        return object : ContextWrapper(null) {
            override fun getApplicationContext(): Context = this
            override fun getSharedPreferences(name: String, mode: Int): SharedPreferences = preferences.also { files += name }
        }
    }

    @Test
    fun festiveDecorations_areOnUntilTurnedOff_andTheChoiceIsKeptOnTheDevice() {
        // Decision 2017: the store itself, opened again as after a launch.
        assertTrue(FESTIVE_DECORATIONS_DEFAULT)
        val kept = mutableMapOf<String, Boolean>()
        val files = mutableSetOf<String>()
        fun opened() = AppPreferencesStore(device(kept, files))
        assertTrue("on at first", opened().loadFestiveDecorations())
        assertFalse(opened().loadFestiveDecorations(defaultValue = false))
        assertTrue("reading writes nothing", kept.isEmpty())
        opened().saveFestiveDecorations(false)
        assertFalse(opened().loadFestiveDecorations())
        assertFalse("the choice, not the default", opened().loadFestiveDecorations(defaultValue = true))
        opened().saveFestiveDecorations(true)
        assertTrue(opened().loadFestiveDecorations(defaultValue = false))
        assertEquals("nothing else is touched", mapOf("festive_decorations" to true), kept)
        assertEquals(setOf("along_the_line_prefs"), files)
        assertFalse(opened().loadClayOverview())
    }

    @Test
    fun festiveDecorations_saidInThreeLanguages_andSwitchedInSettingsUnderTheClayOverview() {
        val titles = mapOf("values" to "Festive Decorations", "values-zh-rTW" to "節慶裝飾", "values-ja" to "季節の飾りつけ")
        for ((folder, title) in titles) {
            assertEquals(title, strings(folder).getValue("setting_festive_decorations_title"))
            assertTrue(strings(folder).getValue("setting_festive_decorations_sub").isNotBlank())
        }

        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("miniMapPrefs?.loadFestiveDecorations() ?: FESTIVE_DECORATIONS_DEFAULT"))
        assertTrue(screen.contains("miniMapPrefs?.saveFestiveDecorations(enabled)"))
        for (way in listOf(
            "festiveDecorations = festiveDecorations,", "onFestiveDecorationsChange = setFestiveDecorations,",
            "onFestiveDecorationsChange = onFestiveDecorationsChange,",
            "festiveDecorations = ops.festiveDecorations,", "onFestiveDecorationsChange = ops.onFestiveDecorationsChange,",
        )) assertTrue(way, screen.contains(way))

        val panels = source("ui/panels/InteractivePanels.kt")
        val settings = panels.indexOf("fun SettingsSavesPanelContent(")
        val clay = panels.indexOf("R.string.setting_clay_overview_title", settings)
        val festive = panels.indexOf("R.string.setting_festive_decorations_title", settings)
        val telemetry = panels.indexOf("R.string.setting_telemetry_title", settings)
        assertTrue("$clay, $festive, $telemetry", clay in 0 until festive && festive < telemetry)
        assertTrue(panels.contains("onToggle = { onFestiveDecorationsChange(!festiveDecorations) },"))
    }

    @Test
    fun fleetOverviewAndTrainDiagram_saidAsOnIos_andWired() {
        // Decision 1715: the iOS wording (FleetOverviewSheet, TrainDiagramView and the Japanese table).
        val expected = mapOf(
            "trains_tab_list" to Triple("Trains", "列車", "列車"),
            "trains_tab_fleet" to Triple("Fleet Overview", "車隊總覽", "車両一覧"),
            "fleet_size" to Triple("Fleet Size", "車隊規模", "保有車両数"),
            "fleet_in_service" to Triple("In Service", "運轉中", "運行中"),
            "fleet_active_lines" to Triple("Operating lines", "營運中路線", "運行中の路線"),
            "fleet_filter_all" to Triple("All lines", "全部路線", "全路線"),
            "fleet_line_unknown" to Triple("No line", "未配屬路線", "路線なし"),
            "fleet_line_no_trains" to Triple("No trains", "沒有列車", "列車なし"),
            "fleet_filter_empty" to Triple("No train matches.", "沒有符合的列車。", "該当する列車はありません。"),
            "line_tab_overview" to Triple("Overview", "總覽", "概要"),
            "line_tab_diagram" to Triple("Train diagram", "運行圖", "列車ダイヤ"),
            "diagram_now" to Triple("Now", "現在", "現在"),
            "diagram_outbound" to Triple("Outbound", "去程", "往路"),
            "diagram_inbound" to Triple("Inbound", "返程", "復路"),
            "diagram_a11y_fmt" to Triple("Train diagram of %1\$s", "%1\$s 的運行圖", "%1\$sの列車ダイヤ"),
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for ((name, words) in expected) {
            assertEquals(name, words.first, en.getValue(name))
            assertEquals(name, words.second, zh.getValue(name))
            assertEquals(name, words.third, ja.getValue(name))
        }
        for (name in listOf("fleet_utilization", "diagram_empty")) {
            assertTrue(zh.getValue(name) != en.getValue(name))
            assertTrue(ja.getValue(name) != en.getValue(name))
        }

        // The train panel: two tabs, the list narrowed by line, the overview's cards.
        val screen = source("GameScreen.kt")
        val leaf = screen.substring(
            screen.indexOf("private fun TrainListPanelLeaf("),
            screen.indexOf("private fun TrainListRow("),
        )
        assertTrue(leaf.contains("R.string.trains_tab_list"))
        assertTrue(leaf.contains("R.string.trains_tab_fleet"))
        assertTrue(leaf.contains("FleetOverviewContent("))
        assertTrue(leaf.contains("TrainListLineFilter("))
        assertTrue(leaf.contains("FleetOverviewMath.filterRows(liveFrame.trains3d, count, lineFilter, lineOf, knownLines)"))
        assertTrue(leaf.contains("onFollow = { onFollowTrain(info.id) },"))
        val panels = source("ui/panels/OperationalPanels.kt")
        assertTrue(panels.contains("internal fun FleetOverviewContent("))
        assertTrue(panels.contains("internal fun TrainListLineFilter("))
        for (name in listOf("fleet_size", "fleet_in_service", "fleet_utilization", "fleet_active_lines",
            "fleet_filter_all", "fleet_line_unknown", "fleet_line_no_trains")) {
            assertTrue("$name is not shown", panels.contains("R.string.$name"))
        }

        // The line detail: Overview or the diagram, which reads the frame in a leaf of its own.
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(detail.contains("R.string.line_tab_overview"))
        assertTrue(detail.contains("R.string.line_tab_diagram"))
        assertTrue(detail.contains("LineDiagramLeaf("))
        assertTrue(detail.contains("LineDispatchControlCard("))
        assertFalse("the detail itself does not read the 10 Hz frame", detail.contains("frameFlow.collectAsStateWithLifecycle()"))
        assertTrue(panels.contains("LineDiagramMath.build("))
        assertTrue(panels.contains("LineDiagramView(diagram = diagram, lineName = line.name, lineColor = accent)"))
        assertTrue(screen.contains("trainLinesFlow = ops.trainLinesFlow,\n            followedTrainFlow = ops.followedTrainFlow,\n        )\n        HudPanel.STATIONS"))
        val view = source("ui/components/LineDiagramView.kt")
        for (name in listOf("diagram_empty", "diagram_a11y_fmt", "diagram_now", "diagram_outbound", "diagram_inbound")) {
            assertTrue("$name is not shown", view.contains("R.string.$name"))
        }
        // Direction by the stroke too, not by colour alone.
        assertTrue(view.contains("PathEffect.dashPathEffect("))
        assertTrue(view.contains("contentDescription = description"))
    }

    @Test
    fun decision1724_advisorCards_areSaidInEveryLanguage_andWired() {
        val expected = mapOf(
            "advisor_clearing_heading" to Triple("E-ticket clearing", "電子票證清分", "IC乗車券の精算"),
            "advisor_clearing_empty" to Triple("No fares collected yet today.", "今天還沒有票收。", "本日の運賃収入はまだありません。"),
            "advisor_disruption_heading" to Triple("Replacement buses", "公車接駁", "バス代行輸送"),
            "advisor_disruption_turnback_both" to Triple("Turnback at both ends", "雙端折返", "両端で折り返し"),
            "advisor_diagram_pill_bunching" to Triple("Bunching", "串車", "団子運転"),
            "advisor_diagram_pill_turnaround" to Triple("Turnaround squeeze", "折返不足", "折り返し不足"),
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for ((name, words) in expected) {
            assertEquals(name, words.first, en.getValue(name))
            assertEquals(name, words.second, zh.getValue(name))
            assertEquals(name, words.third, ja.getValue(name))
        }
        val added = en.keys.filter { it.startsWith("advisor_") }
        // Decision 1988: two more, the trains checked and the anomalies, are plurals.
        assertEquals(22, added.size)
        for (name in added) {
            for (table in listOf(zh, ja)) {
                assertTrue("$name is the English", table.getValue(name) != en.getValue(name))
            }
        }

        // Every string is shown by the cards.
        val cards = source("ui/panels/OperationalAdvisorCards.kt")
        for (name in added) assertTrue("$name is not shown", cards.contains("R.string.$name"))

        // The panels feed the presenters what they already read; GameScreen's calls stay as they were.
        val panels = source("ui/panels/OperationalPanels.kt")
        val finance = panels.substring(panels.indexOf("fun FinancePanelLeaf("), panels.indexOf("private fun FinanceKeyValueRow("))
        assertTrue(finance.contains("region: AdvisorRailRegion? = null,"))
        assertTrue(finance.contains("FinanceClearingPresenter.present(e, region, OperationalAdvisorLanguage.of(locale.language))"))
        assertTrue(finance.contains("FinanceClearingCard(state = clearing)"))
        val list = panels.substring(panels.indexOf("private fun LinesOverviewList("), panels.indexOf("private fun LineDetailContent("))
        assertTrue(list.contains("LineDisruptionPresenter.disruptedLines(lines)"))
        assertTrue(list.contains("LineDisruptionOverviewNotice(lineNames = disrupted)"))
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(detail.contains("LineDisruptionPresenter.present(line, stops, operating, OperationalAdvisorLanguage.of(locale.language))"))
        assertTrue(detail.contains("LineDisruptionBridgeCard(state = disruption)"))
        assertTrue(detail.contains("dispatch?.takeIf { it.lineIndex == line.index }?.isOperating"))
        val leaf = panels.substring(panels.indexOf("private fun LineDiagramLeaf("), panels.indexOf("fun StationPanelLeaf("))
        assertTrue(leaf.contains("DiagramAnomalyPresenter.present("))
        assertTrue(leaf.indexOf("DiagramAnomalyBanner(state = anomalies)") < leaf.indexOf("LineDiagramView(diagram = diagram"))
        val lines = panels.substring(panels.indexOf("fun LinesPanelLeaf("), panels.indexOf("private fun LinesOverviewList("))
        assertTrue(lines.contains("region: AdvisorRailRegion? = null,"))
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("HudPanel.FINANCE -> FinancePanelLeaf(\n            economyFlow = ops.economyFlow,"))
        assertTrue(screen.contains("HudPanel.LINES -> LinesPanelLeaf("))

        // The presenters are pure Kotlin: no Android, no Compose.
        val presenters = source("OperationalAdvisorPresenters.kt")
        assertFalse(presenters.contains("import android"))
        assertFalse(presenters.contains("import androidx"))
    }

    @Test
    fun decision1727_departureBoardOvertakeAndTraction_areSaidInEveryLanguage_andWired() {
        val expected = mapOf(
            "board_led_live_tag" to Triple("Live", "即時", "リアルタイム"),
            "board_led_countdown_fmt" to Triple("in %1\$d min", "%1\$d 分後", "%1\$d分後"),
            "overtake_badge_refuge" to Triple("Wait in loop", "待避", "待避"),
            "overtake_layout_assumed" to Triple(
                "Track layout not known: two main tracks assumed.",
                "站內股道未知：以兩股正線估算。",
                "配線が不明なため、本線2線として試算しています。",
            ),
            "traction_crossings_heading" to Triple("Power boundaries", "供電交界", "電源切替区間"),
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for ((name, words) in expected) {
            assertEquals(name, words.first, en.getValue(name))
            assertEquals(name, words.second, zh.getValue(name))
            assertEquals(name, words.third, ja.getValue(name))
        }
        val added = en.keys.filter { it.startsWith("board_led_") || it.startsWith("overtake_") || it.startsWith("traction_") }
        assertEquals(12, added.size)
        for (name in added) {
            assertEquals(name, arguments(en.getValue(name)), arguments(zh.getValue(name)))
            assertEquals(name, arguments(en.getValue(name)), arguments(ja.getValue(name)))
        }

        // Every string is shown by the cards.
        val cards = source("ui/panels/OperationalAdvisorCards.kt")
        for (name in added) assertTrue("$name is not shown", cards.contains("R.string.$name"))
        assertTrue(cards.contains("fun StationLedDepartureBoardCard("))
        assertTrue(cards.contains("fun OvertakeLoopPriorityCard("))
        assertTrue(cards.contains("fun TractionPowerSummaryCard("))
        // The direction chips keep the 48 dp touch target.
        val chip = cards.substring(cards.indexOf("private fun BoardDirectionChip("), cards.indexOf("private fun boardStatusColor("))
        assertTrue(chip.contains(".heightIn(min = MIN_TOUCH_TARGET_DP)"))

        // Station panel: the board above the arrivals list; the clock is read once, not every frame.
        val panels = source("ui/panels/OperationalPanels.kt")
        val stationLeaf = panels.substring(panels.indexOf("fun StationPanelLeaf("), panels.indexOf("private fun StationDirectoryList("))
        assertTrue(stationLeaf.contains("frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,"))
        assertTrue(stationLeaf.contains("region: AdvisorRailRegion? = null,"))
        val station = panels.substring(panels.indexOf("private fun StationDetailContent("), panels.indexOf("internal fun FleetOverviewContent("))
        assertTrue(station.contains("val boardClock = remember(detail) { frameFlow.value?.seconds }"))
        assertTrue(station.contains("StationDepartureBoardPresenter.present("))
        assertTrue(station.indexOf("StationLedDepartureBoardCard(") < station.indexOf("R.string.station_pids_heading"))
        // Lines panel: the overtake card beneath the train diagram.
        val leaf = panels.substring(panels.indexOf("private fun LineDiagramLeaf("), panels.indexOf("fun StationPanelLeaf("))
        assertTrue(leaf.contains("OvertakeLoopPriorityPresenter.present("))
        assertTrue(leaf.indexOf("LineDiagramView(diagram = diagram") < leaf.indexOf("OvertakeLoopPriorityCard(report = it)"))
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(detail.contains("lines = lines,"))
        // Fleet overview: the traction card, its lengths read once per overview.
        val fleet = panels.substring(panels.indexOf("internal fun FleetOverviewContent("), panels.indexOf("private fun FleetLineCard("))
        assertTrue(fleet.contains("frameFlow: StateFlow<WorldFrame?> = EmptyDispatchFlows.frame,"))
        assertTrue(fleet.contains("TractionPowerPresenter.present(overview, lines, rows, region, OperationalAdvisorLanguage.of(locale.language))"))
        assertTrue(fleet.contains("TractionPowerSummaryCard("))
        assertTrue(fleet.contains("val frame = frameFlow.value"))

        // GameScreen's calls stay as they were.
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("FleetOverviewContent(\n                overview = overview,"))
        assertFalse(screen.contains("StationLedDepartureBoardCard"))

        // The advisors and presenters are pure Kotlin: no Android, no Compose.
        for (file in listOf(
            "StationDepartureBoardAdvisor.kt", "OvertakeLoopPriorityAdvisor.kt", "TractionPowerNeutralSectionAdvisor.kt",
            "OperationalAdvisorPresenters.kt",
        )) {
            val text = source(file)
            assertFalse(file, text.contains("import android"))
            assertFalse(file, text.contains("import androidx"))
        }
    }

    @Test
    fun decision1729_railAgainstAirTurnaroundAndHoliday_areSaidInEveryLanguage_andWired() {
        val expected = mapOf(
            "hsr_air_heading" to Triple("Rail against air fares", "高鐵與飛機票價競爭", "高速鉄道と航空の運賃競争"),
            "hsr_air_badge_over" to Triple("Over limit", "超過上限", "上限超過"),
            "hsr_air_air_share" to Triple("Planes", "飛機分擔", "航空のシェア"),
            "turnaround_platform_assumed" to Triple(
                "Platform length not known: assumed to fit the train.",
                "月台長度未知：假設容得下列車。",
                "ホーム長が不明なため、列車が収まるものとして試算しています。",
            ),
            "holiday_ops_heading" to Triple("Holiday operations", "假日運輸預測", "休日の輸送予測"),
            "holiday_ops_forecast_tag" to Triple("Forecast", "預測", "予測"),
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for ((name, words) in expected) {
            assertEquals(name, words.first, en.getValue(name))
            assertEquals(name, words.second, zh.getValue(name))
            assertEquals(name, words.third, ja.getValue(name))
        }
        val added = en.keys.filter { it.startsWith("hsr_air_") || it.startsWith("turnaround_") || it.startsWith("holiday_ops_") }
        assertEquals(16, added.size)
        for (name in added) {
            assertTrue(name, zh.containsKey(name) && ja.containsKey(name))
            assertEquals(name, arguments(en.getValue(name)), arguments(zh.getValue(name)))
            assertEquals(name, arguments(en.getValue(name)), arguments(ja.getValue(name)))
        }

        // Every string is shown by the cards.
        val cards = source("ui/panels/OperationalAdvisorCards.kt")
        for (name in added) assertTrue("$name is not shown", cards.contains("R.string.$name"))
        assertTrue(cards.contains("fun HsrAirPricingCard("))
        assertTrue(cards.contains("fun TimetableTurnaroundCard("))
        assertTrue(cards.contains("fun StationHolidayOpsCard("))

        val panels = source("ui/panels/OperationalPanels.kt")
        // Finance panel: the card after the e-ticket card; new parameters all defaulted.
        val finance = panels.substring(panels.indexOf("fun FinancePanelLeaf("), panels.indexOf("private fun FinanceKeyValueRow("))
        assertTrue(finance.contains("linesFlow: StateFlow<List<LineSummary>> = EmptyDispatchFlows.lines,"))
        assertTrue(finance.contains("lineDetailFlow: StateFlow<LineDetail?> = EmptyDispatchFlows.lineDetail,"))
        assertTrue(finance.contains("stations: List<StationPlace> = emptyList(),"))
        assertTrue(finance.contains("HsrAirPricingPresenter.present("))
        assertTrue(finance.indexOf("FinanceClearingCard(state = clearing)") < finance.indexOf("HsrAirPricingCard(state = it)"))
        // Lines panel: the turnaround card in the overview, its frame read through derivedStateOf only.
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(detail.indexOf("LineDisruptionBridgeCard(state = disruption)") < detail.indexOf("TimetableTurnaroundLeaf("))
        assertFalse(detail.contains("frameFlow.collectAsStateWithLifecycle()"))
        val turnaround = panels.substring(panels.indexOf("private fun TimetableTurnaroundLeaf("), panels.indexOf("fun StationPanelLeaf("))
        assertTrue(turnaround.contains("derivedStateOf {"))
        assertTrue(turnaround.contains("TimetableTurnaroundPresenter.present("))
        assertTrue(turnaround.contains("TimetableTurnaroundCard(state = it)"))
        // Station panel: the holiday card after the departure board, on the clock read once per refresh.
        val station = panels.substring(panels.indexOf("private fun StationDetailContent("), panels.indexOf("internal fun FleetOverviewContent("))
        assertTrue(station.contains("StationHolidayOpsPresenter.present(detail, lines, holidayDay, region,"))
        assertTrue(station.indexOf("StationLedDepartureBoardCard(") < station.indexOf("StationHolidayOpsCard(state = it)"))
        assertTrue(station.indexOf("StationHolidayOpsCard(state = it)") < station.indexOf("R.string.station_pids_heading"))

        // GameScreen's calls stay as they were.
        val screen = source("GameScreen.kt")
        assertFalse(screen.contains("HsrAirPricingCard"))
        assertTrue(screen.contains("HudPanel.FINANCE -> FinancePanelLeaf(\n            economyFlow = ops.economyFlow,"))

        // The advisors and presenters are pure Kotlin: no Android, no Compose.
        for (file in listOf(
            "HSRAirCompetitionPricingAdvisor.kt", "TimetableTurnaroundAdvisor.kt", "StationHolidayOperationsAdvisor.kt",
            "OperationalAdvisorPresenters.kt",
        )) {
            val text = source(file)
            assertFalse(file, text.contains("import android"))
            assertFalse(file, text.contains("import androidx"))
        }
    }

    @Test
    fun decision1842_networkOverview_isSaidInEveryLanguage_andShown() {
        val en = strings("values")
        val names = en.keys.filter { it.startsWith("network_overview_") }
        // Decision 1950: the three layers' 19; decision 1970: a line shown alone, 5; decision 2607: its button's word.
        assertEquals(37, names.size)
        val shown = source("ui/panels/NetworkOverviewPanel.kt") + source("ui/components/MiniMap3DOverlay.kt")
        for (name in names) {
            assertTrue("$name is not shown", shown.contains("R.string.$name"))
            for (folder in languages.drop(1)) {
                val text = strings(folder)[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                assertEquals("$folder/$name takes other arguments", arguments(en.getValue(name)), arguments(text!!))
                assertTrue("$folder/$name is the English", text != en.getValue(name))
            }
        }
    }

    /** Decision 2607: the map is always the 3D one; 2D is the whole network's, or the fallback's, which only leads back. */
    @Test
    fun decision2607_thePlayerIsNotOfferedA2DMap_butTheWholeNetworkInOneTap() {
        for (folder in languages) {
            assertEquals(folder, emptyList<String>(), strings(folder).keys.filter { it.startsWith("setting_legacy_2d") || it == "mode_2d" })
        }
        val settings = source("ui/panels/InteractivePanels.kt")
        assertFalse(settings.contains("egacy2D"))
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("onReturnTo3D = { mode = ViewMode.MAP_3D },"))
        // The graphics' fallback alone goes to 2D.
        assertEquals(listOf("mode = ViewMode.MAP_2D"), Regex("""\bmode = .*MAP_2D.*""").findAll(screen).map { it.value.trim() }.toList())
        val unavailable = screen.substring(screen.indexOf("val handle3DUnavailable"), screen.indexOf("graphicsNotice = GraphicsFallbackNotice.FALLBACK_TO_2D"))
        assertTrue(unavailable.contains("mode = ViewMode.MAP_2D"))

        assertEquals(listOf("Network", "全路網", "路線網"), languages.map { strings(it)["network_overview_button"] })
        assertEquals(listOf("Open the network overview", "打開路網全覽", "路線網マップを開く"), languages.map { strings(it)["network_overview_open"] })
        val overlay = source("ui/components/MiniMap3DOverlay.kt")
        val collapsed = overlay.substring(overlay.indexOf("if (!expanded) {"), overlay.indexOf("val frame = remember("))
        assertTrue(collapsed.contains("NetworkOverviewButton(") && collapsed.contains("onClick = onOpenOverview"))
    }

    @Test
    fun decision1970_railLevelAndTheOverviewsWayToALinesPage_areSaidInEveryLanguage_andWired() {
        val said = mapOf(
            "follow_rail_level" to listOf("Rail-Level", "貼軌", "レール目線"),
            "follow_rail_level_a11y" to listOf("Low rail-level view", "低位貼軌視角", "レールすれすれの低い視点"),
            "network_overview_line_details" to listOf("Details", "詳情", "詳細"),
            "line_show_on_overview" to listOf("Show on Network Overview", "在路網全覽看這條線", "路線網マップでこの路線を見る"),
        )
        for ((name, texts) in said) assertEquals(name, texts, languages.map { strings(it)[name] })
        // What TalkBack says names the line.
        for (name in listOf("network_overview_line_details_a11y_fmt", "network_overview_map_line_a11y_fmt", "line_show_on_overview_a11y_fmt")) {
            for (folder in languages) assertEquals("$folder/$name", listOf("%1\$s"), arguments(strings(folder).getValue(name)))
        }
        // The same name for the overview as its own title.
        for (folder in languages.drop(1)) {
            assertTrue(strings(folder).getValue("line_show_on_overview").contains(strings(folder).getValue("network_overview_title")))
        }

        val overview = source("ui/panels/NetworkOverviewPanel.kt")
        val chips = overview.substring(overview.indexOf("private fun FocusedLineChips("))
        assertTrue(chips.contains("stringResource(R.string.network_overview_line_details_a11y_fmt"))
        val lines = source("ui/panels/OperationalPanels.kt")
        val row = lines.substring(lines.indexOf("private fun ShowOnOverviewRow("))
        assertTrue(row.contains("stringResource(R.string.line_show_on_overview_a11y_fmt"))
        assertTrue(lines.contains("NetworkOverviewLineLink.shows("))
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("networkLineBridge().overviewOpenedAt("))
        assertTrue(screen.contains("networkLineBridge().detailsOpened("))
    }

    @Test
    fun decision2006_compass_isSaidInEveryLanguage_andWired() {
        assertEquals(
            listOf("Reset to north", "重置朝北", "北を上にする"),
            languages.map { strings(it)["map3d_compass_reset_north"] },
        )
        val overlay = source("ui/components/Map3DCompassOverlay.kt")
        assertTrue(overlay.contains("stringResource(R.string.map3d_compass_reset_north)"))
        assertTrue(overlay.contains(".semantics { contentDescription = description }"))
        assertTrue(overlay.contains("onClick = onResetNorth,"))

        // In the 3D map's own branch, after the 2D map's; gone with the HUD and under what covers the map.
        val screen = source("GameScreen.kt")
        val call = screen.indexOf("                    Map3DCompassHudSlot(\n")
        assertTrue(call > screen.indexOf("} else if (!recreating3DEngine) {"))
        assertTrue(call < screen.indexOf("                MiniMap3DHudSlot(\n"))
        val slot = screen.substring(call, screen.indexOf("                    )\n", call))
        for (part in listOf(
            "orbitFlow = cameraOrbitFlow,", "hudHidden = hudHidden,", "isFollowingTrain = isFollowingTrain,",
            "covered = networkOverviewFull || stationCutawayOpen || isDriving,", "onResetNorth = { cameraBridge.resetNorth() },",
        )) assertTrue(part, slot.contains(part))
        // The turning camera is read by the compass alone: the slot only hands its flow on.
        val body = screen.substring(screen.indexOf("private fun Map3DCompassHudSlot("), screen.indexOf("private val MAP_CAPTION_CORNER_DP"))
        assertFalse(body.contains("collectAsState"))
        assertTrue(body.contains("hasBlockingSheet = covered || !placement.visible,"))

        // The tap reaches the camera; a finger on the map or another place to look at takes over from the turn.
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("controller::focusKeepingOrbit, controller::turnNorth)"))
        val turn = map.substring(map.indexOf("    fun turnNorth() {"), map.indexOf("    private fun stopNorthTurn() {"))
        assertTrue(turn.contains("if (currentPreset == CameraPreset3D.LIVE_TRAIN || railLevelEye != null) return"))
        assertTrue(turn.contains("if (AndroidMotionPolicy.isReduced) {"))
        for (kept in listOf("targetX =", "targetY =", "targetZ =", "distance =", "tilt =", "pitchDeg =")) assertFalse(kept, turn.contains(kept))
        for (taker in listOf("fun applyPreset(", "MotionEvent.ACTION_DOWN ->", "fun destroy() {")) {
            assertTrue(taker, map.substring(map.indexOf(taker)).lines().take(5).any { it.trim() == "stopNorthTurn()" })
        }
    }

    @Test
    fun decision1734_liveryPickerAndLastSixCards_areSaidInEveryLanguage_andWired() {
        val prefixes = listOf(
            "settings_livery_", "livery_", "capacity_", "dwell_", "bus_ops_", "bus_vehicle_", "air_rotation_",
            "air_size_", "air_service_", "air_turn_", "air_issue_", "air_late_", "air_estimate_",
            "freight_cargo_assumed", "signal_corridor_assumed",
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        val added = en.keys.filter { name -> prefixes.any { name.startsWith(it) } }
        // Decision 1842 added the way from the settings to the lines, and the note on a line's page;
        // decision 1988 made the cars assumed for a stop a plural.
        assertEquals(87, added.size)
        for (name in added) {
            for ((folder, table) in listOf("values-zh-rTW" to zh, "values-ja" to ja)) {
                val text = table[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                assertEquals("$folder/$name takes other arguments", arguments(en.getValue(name)), arguments(text!!))
                // Each language says it in its own words.
                assertTrue("$folder/$name is the English", text != en.getValue(name))
            }
            // What the player reads names no program, file or internal unit.
            for (table in listOf(en, zh, ja)) {
                val text = table.getValue(name).lowercase()
                for (word in listOf("gamecore", "jni", "kotlin", "sharedpreferences", "permille", "tph", ".json")) {
                    assertFalse("$name says $word", text.contains(word))
                }
            }
        }
        val expected = mapOf(
            "settings_livery_heading" to Triple("Train look on the 3D map", "3D 地圖的列車外觀", "3D地図の車両の見た目"),
            "livery_reset_action" to Triple("Restore defaults", "恢復預設", "初期設定に戻す"),
            "capacity_heading" to Triple("Line capacity", "路線容量", "路線の輸送力"),
            "dwell_heading" to Triple("Platform dwell time", "月台停站時間", "ホームの停車時間"),
            "bus_ops_heading" to Triple("Bus operations", "公車營運試算", "バス運行の試算"),
            "air_rotation_heading" to Triple("Aircraft rotation", "飛機輪轉", "機材ローテーション"),
        )
        for ((name, words) in expected) {
            assertEquals(name, words.first, en.getValue(name))
            assertEquals(name, words.second, zh.getValue(name))
            assertEquals(name, words.third, ja.getValue(name))
        }

        // Every new string is shown by the picker, the cards or the line leaf.
        val shown = source("ui/panels/TrainLiverySettings.kt") + source("ui/panels/FinalAdvisorCards.kt") +
            source("ui/panels/OperationalPanels.kt")
        for (name in added) assertTrue("$name is not shown", shown.contains("R.string.$name"))

        // The picker: in the display tab, its parameters defaulted, chips named with their line and role.
        val panel = source("ui/panels/InteractivePanels.kt")
        val settings = panel.substring(panel.indexOf("fun SettingsSavesPanelContent("), panel.indexOf("} else if (selectedTab == 1) {"))
        assertTrue(settings.contains("liveryLines: List<LineSummary> = emptyList(),"))
        assertTrue(settings.contains("liveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),"))
        // Decision 1842: the choice itself is on each line's page; the settings lead there.
        assertTrue(settings.contains("onOpenLines = onOpenLines,"))
        assertFalse(settings.contains("onChooseTrainLivery"))
        val panels = source("ui/panels/OperationalPanels.kt")
        val linesPanel = panels.substring(panels.indexOf("fun LinesPanelLeaf("), panels.indexOf("private fun LinesOverviewList("))
        assertTrue(linesPanel.contains("onChooseTrainLivery: (lineKey: String, choice: TrainLiveryChoice) -> Unit = { _, _ -> },"))
        val linePage = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(linePage.contains("LineLiverySection(row = livery, onChoose = { choice -> onChooseTrainLivery(livery.lineKey, choice) })"))
        assertTrue(linePage.indexOf("LineDispatchControlCard(") < linePage.indexOf("LineLiverySection("))
        assertTrue(settings.contains("onResetTrainLiveries: () -> Unit = {},"))
        assertTrue(settings.indexOf("R.string.setting_opengl_compat_title") < settings.indexOf("TrainLiverySettingsSection("))
        val picker = source("ui/panels/TrainLiverySettings.kt")
        assertTrue(picker.contains("role = Role.RadioButton"))
        assertTrue(picker.contains("this.selected = selected"))
        assertTrue(picker.contains("contentDescription = description"))
        assertTrue(picker.contains("AlongTouchTargetBox("))
        assertTrue(picker.contains("enabled = TrainLiveryPicker.hasChoices(choices),"))

        // GameScreen keeps the choices on the device and gives them to the settings panel and the 3D map.
        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("SharedPreferencesTrainLiveryPreferenceStore(context)"))
        assertTrue(screen.contains("trainLiveryOverrides = TrainLiveryPicker.choose(trainLiveryStore, lineKey, choice)"))
        assertTrue(screen.contains("trainLiveryOverrides = TrainLiveryPicker.reset(trainLiveryStore)"))
        assertTrue(screen.contains("trainLiveryChoices = trainLiveryChoices,\n                    )"))
        assertTrue(screen.contains("liveryChoices = ops.trainLiveryChoices,"))
        assertTrue(screen.contains("onChooseTrainLivery = ops.onChooseTrainLivery,"))
        assertTrue(screen.contains("onResetTrainLiveries = ops.onResetTrainLiveries,"))
        val map = source("FilamentMap3D.kt")
        assertTrue(map.contains("trainLiveryChoices: Map<String, TrainLiveryChoice> = emptyMap(),"))
        assertTrue(map.contains("controller.updateTrainLiveryOverrides(TrainLiveryPicker.overridesOf(trainLiveryChoices))"))
        assertTrue(map.contains("                    liveryOverrides,\n                ).ordinal"))
        // Not in the save: GameCore's bridge and the save slots never see it.
        assertFalse(source("GameSession.kt").contains("TrainLivery"))
        assertFalse(source("SaveSlotRepository.kt").contains("TrainLivery"))

        // The six cards are mounted where their data is.
        val cards = source("ui/panels/FinalAdvisorCards.kt")
        for (card in listOf("LineCapacityCard(", "StationDwellCard(", "BusOperatingCard(", "AirRotationCard(")) {
            assertTrue(card, cards.contains("fun $card"))
        }
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        assertTrue(detail.indexOf("TimetableTurnaroundLeaf(") < detail.indexOf("LineSpecialAdvisorsLeaf("))
        val leaf = panels.substring(panels.indexOf("private fun LineSpecialAdvisorsLeaf("), panels.indexOf("fun StationPanelLeaf("))
        assertTrue(leaf.contains("LineCapacityCard(state = it)"))
        assertTrue(leaf.contains("FreightTonnageShuntingCard(state = freight)"))
        assertTrue(leaf.contains("DegradedSignalSingleTrackCard(state = signal)"))
        assertTrue(leaf.contains("derivedStateOf {"))
        assertFalse(leaf.contains("frameFlow.collectAsStateWithLifecycle().value"))
        val station = panels.substring(panels.indexOf("private fun StationDetailContent("), panels.indexOf("internal fun FleetOverviewContent("))
        assertTrue(station.indexOf("StationHolidayOpsCard(state = it)") < station.indexOf("StationDwellCard(state = it)"))
        assertTrue(station.indexOf("StationDwellCard(state = it)") < station.indexOf("R.string.station_pids_heading"))
        val finance = panels.substring(panels.indexOf("fun FinancePanelLeaf("), panels.indexOf("private fun FinanceKeyValueRow("))
        // Decision 1862: the aircraft's example day is with the air routes it is about, no longer in the finances.
        assertFalse(finance.contains("AirRotationCard("))
        val airPage = source("ui/panels/LinesPanelSections.kt")
        assertTrue(airPage.indexOf("state.routes.forEach { AirRouteCard(it, locale) }") < airPage.indexOf("AirRotationCard(region = region)"))
        val fleet = panels.substring(panels.indexOf("internal fun FleetOverviewContent("), panels.indexOf("private fun FleetLineCard("))
        assertTrue(fleet.indexOf("TractionPowerSummaryCard(") < fleet.indexOf("BusOperatingCard(region = region)"))
        // Decision 1731's two cards are no longer only exported.
        for (card in listOf("FreightTonnageShuntingCard(", "DegradedSignalSingleTrackCard(")) {
            assertTrue(card, panels.contains(card))
        }
        // The bus and aircraft choices are 48 dp targets with their role.
        assertTrue(cards.contains("SpecialStepButton(forward = false, description = stringResource(R.string.bus_ops_previous)"))
        assertTrue(cards.contains("SpecialChoiceChip(label = aircraftName(size), selected = size == state.size"))

        // The presenters are pure Kotlin.
        for (file in listOf("FinalAdvisorPresenters.kt", "TrainLiveryPicker.kt")) {
            val text = source(file)
            assertFalse(file, text.contains("import android"))
            assertFalse(file, text.contains("import androidx"))
        }
    }

    @Test
    fun decision1862_airRoutesAndTimetable_areSaidInEveryLanguage_andWired() {
        val en = strings("values")
        val added = en.keys.filter { it.startsWith("air_routes_") || it.startsWith("line_timetable_") }
        assertEquals(30, added.size)
        val sections = source("ui/panels/LinesPanelSections.kt")
        for (name in added) {
            assertTrue("$name is not shown", Regex("R\\.string\\.$name\\b").containsMatchIn(sections))
            for (folder in listOf("values-zh-rTW", "values-ja")) {
                val text = strings(folder)[name]
                assertTrue("$folder lacks $name", text?.isNotBlank() == true)
                assertEquals("$folder/$name takes other arguments", arguments(en.getValue(name)), arguments(text!!))
                assertTrue("$folder/$name is the English", text != en.getValue(name))
            }
        }

        val panels = source("ui/panels/OperationalPanels.kt")
        val list = panels.substring(panels.indexOf("private fun LinesOverviewList("), panels.indexOf("private fun LineDetailContent("))
        val section = "airRoutes?.let { AirRoutesSection(state = it, onOpen = onOpenAirRoutes) }"
        // Under every line, and still there in a world with no line.
        assertEquals(2, list.split(section).size - 1)
        assertTrue(list.indexOf(section) < list.indexOf("return\n"))
        assertTrue(list.lastIndexOf(section) > list.indexOf("lines.forEach { line ->"))
        val detail = panels.substring(panels.indexOf("private fun LineDetailContent("), panels.indexOf("private fun LineDiagramLeaf("))
        val order = listOf("LineDispatchControlCard(", "LineTimetableCard(", "LineLiverySection(", "TimetableTurnaroundLeaf(").map { detail.indexOf(it) }
        assertTrue(order.all { it >= 0 })
        assertEquals(order.sorted(), order)

        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("BackAction.CLOSE_AIR_ROUTES -> airRoutesOpen = false"))
        assertTrue(screen.contains("onAirRoutesOpenChange = ops.onAirRoutesOpenChange,"))
        // Another world starts on the list.
        val reset = screen.substring(screen.indexOf("val resetSelectionForWorldSwap"))
        assertTrue(reset.indexOf("airRoutesOpen = false") in 0 until reset.indexOf("setFollowedTrain(null)"))
        assertFalse(source("LinesPanelPresenters.kt").contains("import android"))
    }

    @Test
    fun decision1867_wordsFitEveryMap_andHeadwayIsSaidOneWay() {
        // One Chinese word for a line's headway, as iOS says it.
        val zh = strings("values-zh-rTW")
        assertEquals("班距", zh["line_metric_headway"])
        assertEquals(emptyList<String>(), zh.filterValues { it.contains("發車間隔") }.keys.toList())
        assertEquals("運転間隔", strings("values-ja")["line_metric_headway"])

        // What is shown whatever lines the company runs names no one city.
        val everywhere = listOf(
            "panel_camera_subtitle", "camera_desc_overview", "panel_build_subtitle",
            "saves_default_slot_name_fmt", "storage_region_taipei",
        )
        val city = Regex("台北|臺北|桃園|Taipei|Taoyuan", RegexOption.IGNORE_CASE)
        for (folder in languages) {
            val table = strings(folder)
            for (name in everywhere) {
                assertFalse("$folder/$name says ${table[name]}", city.containsMatchIn(table.getValue(name)))
            }
        }
        // A save's name comes from the screens' words, never from the session's own.
        assertFalse(Regex("\"[^\"\\n]*(台北|Taipei)[^\"\\n]*\"").containsMatchIn(source("GameSession.kt")))
    }

    @Test
    fun decision1867_cutaway_offersNoSwitchForPartsTheStationDoesNotHave() {
        val all = StationCutaway.PartToggle.entries
        val shops = StationCutaway.PartToggle.SHOPS
        // The demonstration station's own model has no shops, and every other part.
        val model = File(mainDir(), "../../build/generated/stationCutaway/${CutawayMeshes.ASSET}").readBytes()
        val present = CutawayMeshes.pieces(CutawayMeshes.decode(model), StationCutaway.Plan.MINQUAN_WEST)
            .mapNotNull { it.piece.part.toggle }.toSet()
        assertEquals(all - shops, shownPartToggles(present))
        // A station with shops has the switch; one being read does not show it and take it away again.
        assertEquals(all, shownPartToggles(all.toSet()))
        assertEquals(all - shops, shownPartToggles(null))
        assertEquals(emptyList<StationCutaway.PartToggle>(), shownPartToggles(emptySet()))

        val screen = source("ui/panels/StationCutawayScreen.kt")
        assertTrue(screen.contains("for (part in parts) {"))
        assertFalse(screen.contains("StationCutaway.PartToggle.entries) {"))
    }

    @Test
    fun decision1867_problemReportMail_isWrittenInEveryLanguage_andSentOnlyByThePlayer() {
        val names = listOf("report_mail_action", "report_mail_note_fmt", "report_mail_subject_fmt", "report_mail_body_fmt")
        val english = strings("values")
        assertEquals(names, english.keys.filter { it.startsWith("report_mail_") })
        val version = ProblemReportMail.versionText("1.0.0", 12)
        assertEquals("1.0.0 (12)", version)
        assertEquals("? (1)", ProblemReportMail.versionText(null, 1))
        assertEquals("Google Pixel 9", ProblemReportMail.deviceText("Google", "Pixel 9"))
        assertEquals("OnePlus 13", ProblemReportMail.deviceText("ONEPLUS", "OnePlus 13"))
        for (folder in languages) {
            val table = strings(folder)
            if (folder != "values") for (name in names) assertTrue("$folder/$name is the English", table[name] != english[name])
            fun text(name: String, vararg values: Any) = table.getValue(name).replace("\\n", "\n").format(*values)
            val subject = text("report_mail_subject_fmt", "A & B? 100%", version)
            val body = text("report_mail_body_fmt", version, "16", 36, "Google Pixel 9")
            for (said in listOf("1.0.0 (12)", "Android 16", "API 36", "Google Pixel 9")) assertTrue("$folder lacks $said", body.contains(said))
            assertTrue(text("report_mail_note_fmt", SUPPORT_EMAIL).contains(SUPPORT_EMAIL))

            // Nothing written in the note can end the address or start another field, and it reads back as written.
            val uri = ProblemReportMail(SUPPORT_EMAIL, subject, body).uri()
            assertTrue(uri, Regex("""mailto:support@alongthelinegame\.com\?subject=[A-Za-z0-9.*_%-]+&body=[A-Za-z0-9.*_%-]+""").matches(uri))
            fun field(name: String) = java.net.URLDecoder.decode(uri.substringAfter("$name=").substringBefore('&'), "UTF-8")
            assertEquals(subject, field("subject"))
            assertEquals(body.replace("\n", "\r\n"), field("body"))
            assertTrue(uri.contains("%0D%0A"))
        }

        val panel = source("ui/panels/InteractivePanels.kt")
        for (name in names) assertTrue("$name is not shown", panel.contains("R.string.$name"))
        assertTrue(panel.contains("onClick = { openProblemReport(context) }"))
        val opener = panel.substring(panel.indexOf("private fun openProblemReport("), panel.indexOf("private fun SourcesPrivacyTabContent("))
        // Only a mail app takes it; without one the support page opens, so the button always does something.
        assertTrue(opener.contains("Intent(Intent.ACTION_SENDTO, mail.uri().toUri())"))
        assertTrue(opener.contains("if (opened.isFailure) openExternalUrl(context, SUPPORT_URL)"))
    }

    @Test
    fun japaneseAndChineseStrings_avoidDecision1645ProhibitedRailwayTerms() {
        // Decision 1645 + Decision 1670: unify Japanese/Chinese railway operator names
        // and terminology across iOS and Android; allow stub-end terminal 頭端站.
        val prohibited = listOf(
            "台北メトロ" to Regex("台北メトロ"),
            "桃園メトロ" to Regex("桃園メトロ"),
            "桃園空港メトロ" to Regex("桃園空港メトロ"),
            "新北メトロ" to Regex("新北メトロ"),
            "台中メトロ" to Regex("台中メトロ"),
            "高雄メトロ" to Regex("高雄メトロ"),
            "台湾鉄道" to Regex("台湾鉄道"),
            "香港鉄路" to Regex("香港鉄路"),
            "軽鉄" to Regex("軽鉄"),
            "折返し" to Regex("折返し"),
            "閉そく" to Regex("閉そく"),
            "区間閉鎖" to Regex("区間閉鎖"),
            "端站" to Regex("(?<!頭)端站"),
        )

        // Guard the standalone 端站 rule itself: 頭端站 is valid, standalone 端站 is rejected.
        val terminalRule = prohibited.last().second
        assertFalse(terminalRule.containsMatchIn("圓頂頭端站大廳"))
        assertTrue(terminalRule.containsMatchIn("端站折返時間不足"))

        for (folder in listOf("values-ja", "values-zh-rTW")) {
            val table = strings(folder)
            for ((name, text) in table) {
                for ((term, pattern) in prohibited) {
                    assertFalse(
                        "$folder/$name contains prohibited term '$term': $text",
                        pattern.containsMatchIn(text),
                    )
                }
            }
        }

        // Verify the 9 corrected Japanese entries use unified MRT operator names.
        val ja = strings("values-ja")
        assertEquals("桃園空港MRT", ja.getValue("catalog_line_tymc_a"))
        assertEquals("台北MRT 板南線", ja.getValue("catalog_line_trtc_bl"))
        assertEquals("台北MRT 淡水信義線", ja.getValue("catalog_line_trtc_r"))
        assertEquals("台北MRT 松山新店線", ja.getValue("catalog_line_trtc_g"))
        assertEquals("台北MRT 文湖線", ja.getValue("catalog_line_trtc_br"))
        assertEquals("新北MRT 環状線", ja.getValue("catalog_line_trtc_y"))
        assertEquals("新北MRT 三鶯線", ja.getValue("catalog_line_sanying_lb"))
        assertEquals("桃園空港MRT・ライブデモ", ja.getValue("new_game_demo_title"))
        assertEquals("32編成が稼働する桃園空港MRTの実ダイヤ世界", ja.getValue("new_game_demo_sub"))
    }

    @Test
    fun decision1769_memoryThermalGuard_isPureKotlin_trilingual_andWiredAcrossActivityMapsAndSettings() {
        val added = listOf(
            "settings_device_memory_heading",
            "memory_tier_low_ram",
            "memory_tier_standard",
            "memory_tier_unknown",
            "memory_total_ram_fmt",
            "memory_guard_throttled_thermal",
            "memory_guard_throttled_low_mem",
            "memory_previous_lmk_fmt",
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for (name in added) {
            assertTrue("values lacks $name", en[name]?.isNotBlank() == true)
            assertTrue("values-zh-rTW lacks $name", zh[name]?.isNotBlank() == true)
            assertTrue("values-ja lacks $name", ja[name]?.isNotBlank() == true)
            assertEquals("$name zh args", arguments(en.getValue(name)), arguments(zh.getValue(name)))
            assertEquals("$name ja args", arguments(en.getValue(name)), arguments(ja.getValue(name)))
            assertTrue("zh/$name is still English", zh.getValue(name) != en.getValue(name))
            assertTrue("ja/$name is still English", ja.getValue(name) != en.getValue(name))
        }

        // Core guard logic is pure Kotlin with no Android or Compose imports.
        val guard = source("RuntimeMemoryThermalGuard.kt")
        assertFalse(guard.contains("import android"))
        assertFalse(guard.contains("import androidx"))
        assertTrue(guard.contains("const val LOW_RAM_4GB_THRESHOLD_BYTES: Long = 4_800_000_000L"))
        assertTrue(guard.contains("const val THERMAL_COOLDOWN_MS: Long = 45_000L"))
        assertTrue(guard.contains("const val PSS_SAMPLE_MIN_INTERVAL_MS: Long = 5_000L"))

        // Host controller uses built-in Android APIs only and throttles Debug.getMemoryInfo().
        val host = source("RuntimeMemoryThermalController.kt")
        assertTrue(host.contains("getHistoricalProcessExitReasons"))
        assertTrue(host.contains("addThermalStatusListener"))
        assertTrue(host.contains("removeThermalStatusListener"))
        assertTrue(host.contains("Debug.getMemoryInfo("))
        assertTrue(host.contains("Debug.getNativeHeapAllocatedSize()"))
        assertTrue(host.contains("pssThrottle.shouldSample("))

        // MainActivity wires lifecycle hooks, trim callbacks, and shared controller.
        val activity = source("MainActivity.kt")
        assertTrue(activity.contains("override fun onTrimMemory(level: Int)"))
        assertTrue(activity.contains("override fun onLowMemory()"))
        assertTrue(activity.contains("runtimeGuard.initializeFromDevice("))
        assertTrue(activity.contains("runtimeGuard.startThermalMonitoring(applicationContext)"))
        assertTrue(activity.contains("runtimeGuard.stopThermalMonitoring(applicationContext)"))
        assertTrue(activity.contains("runtimeGuard = runtimeGuard,"))

        // TrainMap safely forwards low-memory signals to MapView.onLowMemory() while alive.
        val map2d = source("TrainMap.kt")
        assertTrue(map2d.contains("runtimeGuard: RuntimeMemoryThermalController? = null"))
        assertTrue(map2d.contains("!viewDestroyed[0] && !view.isDestroyed"))
        assertTrue(map2d.contains("view.onLowMemory()"))

        // FilamentMap3D dynamically applies tier + shadow cascades, safely trims pools before buffers, and reports Stats3D.
        val map3d = source("FilamentMap3D.kt")
        assertTrue(map3d.contains("val pssMb: Int = -1"))
        assertTrue(map3d.contains("val nativeHeapMb: Int = -1"))
        assertTrue(map3d.contains("val availMb: Int = -1"))
        assertTrue(map3d.contains("val lowMemory: Boolean = false"))
        assertTrue(map3d.contains("val thermalStatus: Int ="))
        assertTrue(map3d.contains("val trimCount: Int = 0"))
        assertTrue(map3d.contains("val effectiveTier: RenderTier3D = RenderTier3D.AUTO"))
        assertTrue(map3d.contains("lm.setShadowOptions(li, buildSunShadowOptions(clampedCascades))"))
        val trim = map3d.substring(map3d.indexOf("fun trimRebuildableCaches()"), map3d.indexOf("fun markRegionalReloadNeeded()"))
        assertTrue(trim.contains("if (destroyed) return"))
        assertTrue(trim.indexOf("dropLivePool(kind)") < trim.indexOf("destroyRegionalTrainBuffers()"))

        // Settings panel renders all 8 diagnostic strings in a read-only card with defaulted parameter.
        val panel = source("ui/panels/InteractivePanels.kt")
        assertTrue(panel.contains("runtimeDiagnostics: GuardSnapshot? = null"))
        assertTrue(panel.contains("DeviceMemoryDiagnosticsCard(snapshot = runtimeDiagnostics)"))
        for (name in added) assertTrue("$name not shown in InteractivePanels", panel.contains("R.string.$name"))
    }

    @Test
    fun decision1771_talkBackRolesStateLabelsAndTraversal_areWiredAndTrilingual() {
        val added = listOf(
            "a11y_stop_follow",
            "a11y_headway_shorter",
            "a11y_headway_longer",
            "a11y_expand",
            "a11y_collapse",
            "a11y_open_in_browser",
        )
        val en = strings("values")
        val zh = strings("values-zh-rTW")
        val ja = strings("values-ja")
        for (name in added) {
            assertTrue("values lacks $name", en[name]?.isNotBlank() == true)
            assertTrue("values-zh-rTW lacks $name", zh[name]?.isNotBlank() == true)
            assertTrue("values-ja lacks $name", ja[name]?.isNotBlank() == true)
            assertTrue("en/$name takes arguments", arguments(en.getValue(name)).isEmpty() && !en.getValue(name).contains('%'))
            assertTrue("zh/$name is still English", zh.getValue(name) != en.getValue(name))
            assertTrue("ja/$name is still English", ja.getValue(name) != en.getValue(name))
        }

        // AlongComponents: AlongTouchTargetBox & AlongActionButton pass role; AlongSegmentedTabs uses Role.Tab.
        val components = source("ui/components/AlongComponents.kt")
        val touchBox = components.substring(
            components.indexOf("fun AlongTouchTargetBox("),
            components.indexOf("fun AlongHudIconTile("),
        )
        assertTrue(touchBox.contains("role: Role? = Role.Button"))
        assertTrue(touchBox.contains("onClickLabel: String? = null"))
        assertTrue(touchBox.contains("role = role,"))
        assertTrue(touchBox.contains("onClickLabel = onClickLabel,"))

        val actionButton = components.substring(
            components.indexOf("fun AlongActionButton("),
            components.indexOf("fun AlongSegmentedTabs("),
        )
        assertTrue(actionButton.contains("role = Role.Button,"))

        val segmentedTabs = components.substring(
            components.indexOf("fun AlongSegmentedTabs("),
            components.indexOf("fun AlongTrainConsistDiagram("),
        )
        assertTrue(segmentedTabs.contains("AlongSegmentedControl("))
        assertTrue(segmentedTabs.contains("role = Role.Tab,"))
        // Decision 2564: the tabs and the settings' choices are one control.
        val segmented = source("ui/components/AlongSegmentedControl.kt")
        assertTrue(segmented.contains(".selectableGroup()"))
        assertTrue(segmented.contains(".selectable("))
        assertTrue(segmented.contains("role: Role = Role.RadioButton,"))
        assertTrue(segmented.contains("role = role,"))
        assertFalse(segmented.contains(".clickable"))

        // GameScreen: DockButton, SpeedChipsRow, CameraViewModesPill, TrainFollowMiniCardLeaf, CameraPanelContent,
        // TrainListRow, and HUD / LeaderPins traversal grouping.
        val screen = source("GameScreen.kt")
        val dockButton = screen.substring(
            screen.indexOf("private fun DockButton("),
            screen.indexOf("private fun ClockSpeedStatusPillLeaf("),
        )
        assertTrue(dockButton.contains("role = Role.Button,"))
        assertTrue(dockButton.contains("selected = active"))

        val speedRow = screen.substring(
            screen.indexOf("private fun SpeedChipsRow("),
            screen.indexOf("private fun CameraViewModesPill("),
        )
        assertTrue(speedRow.contains(".selectableGroup()"))
        assertTrue(speedRow.contains("role = Role.RadioButton,"))
        assertTrue(speedRow.contains("selected = active"))

        val cameraModes = screen.substring(
            screen.indexOf("private fun CameraViewModesPill("),
            screen.indexOf("private fun Legacy2DFallbackPill("),
        )
        assertTrue(cameraModes.contains(".selectableGroup()"))
        assertTrue(cameraModes.contains("role = Role.RadioButton,"))
        assertTrue(cameraModes.contains("this.selected = active"))

        val followCard = screen.substring(
            screen.indexOf("private fun TrainFollowMiniCardLeaf("),
            screen.indexOf("private fun PanelBody("),
        )
        assertTrue(followCard.contains("R.string.a11y_stop_follow"))

        val cameraPanel = screen.substring(
            screen.indexOf("private fun CameraPanelContent("),
            screen.indexOf("private fun TrainListPanelLeaf("),
        )
        assertTrue(cameraPanel.contains(".selectableGroup()"))
        assertTrue(cameraPanel.contains(".selectable("))
        assertTrue(cameraPanel.contains("role = Role.RadioButton,"))

        val trainRow = screen.substring(
            screen.indexOf("private fun TrainListRow("),
            screen.indexOf("private val TRAIN_LIST_MAX_HEIGHT"),
        )
        assertTrue(trainRow.contains("role = Role.Button,"))
        assertTrue(trainRow.contains("onClickLabel = followLabel,"))
        assertTrue(trainRow.contains("R.string.tool_follow"))

        assertTrue(screen.contains("isTraversalGroup = true"))
        val leaderSlot = screen.substring(
            screen.indexOf("private fun LeaderPins3DHudSlot("),
            screen.indexOf("private fun OsmAttribution3DHudSlot("),
        )
        assertTrue(leaderSlot.contains("isTraversalGroup = true"))
        assertTrue(leaderSlot.contains("traversalIndex = 1f"))

        // InteractivePanels: StepperButton contentDescription, InteractiveFilterChip RadioButton,
        // DeviceMemoryDiagnosticsCard heading + merged descendants + bodyCompact.
        val interactive = source("ui/panels/InteractivePanels.kt")
        assertTrue(interactive.contains("R.string.a11y_headway_shorter"))
        assertTrue(interactive.contains("R.string.a11y_headway_longer"))
        val stepper = interactive.substring(
            interactive.indexOf("internal fun StepperButton("),
            interactive.indexOf("private fun CompactActionPill("),
        )
        assertTrue(stepper.contains("description: String,"))
        assertTrue(stepper.contains("contentDescription = description"))
        assertTrue(stepper.contains("clearAndSetSemantics {}"))

        val interactiveChip = interactive.substring(
            interactive.indexOf("internal fun InteractiveFilterChip("),
            interactive.indexOf("private fun CompactTagPill("),
        )
        assertTrue(interactiveChip.contains("role = Role.RadioButton,"))
        assertTrue(interactiveChip.contains("this.selected = selected"))

        val memoryCard = interactive.substring(
            interactive.indexOf("private fun DeviceMemoryDiagnosticsCard("),
            interactive.indexOf("const val SETTINGS_TAB_SOURCES"),
        )
        assertTrue(memoryCard.contains("heading()"))
        assertTrue(memoryCard.contains("semantics(mergeDescendants = true)"))
        assertTrue(memoryCard.contains("AlongTheme.typography.bodyCompact"))
        assertFalse(memoryCard.contains("AlongTheme.typography.microLabel"))

        // OperationalPanels: FilterPill RadioButton + selected, BackChip without decorative chevron.
        val operational = source("ui/panels/OperationalPanels.kt")
        val backChip = operational.substring(
            operational.indexOf("private fun BackChip("),
            operational.indexOf("private fun FilterPill("),
        )
        assertTrue(backChip.contains("role = Role.Button,"))
        assertTrue(backChip.contains("contentDescription = label"))
        assertTrue(backChip.contains("clearAndSetSemantics {}"))

        val filterPill = operational.substring(
            operational.indexOf("private fun FilterPill("),
            operational.indexOf("private fun MicroTag("),
        )
        // Decision 1962: a pill of no group (selected is null) is a plain button.
        assertTrue(filterPill.contains("role = if (selected != null) Role.RadioButton else Role.Button,"))
        assertTrue(filterPill.contains("this.selected = selected"))

        // DataSourceCreditSections: decorative chevron cleared, expand/collapse & browser action labels, bodyCompact links.
        val credits = source("ui/panels/DataSourceCreditSections.kt")
        assertTrue(credits.contains("clearAndSetSemantics {}"))
        assertTrue(credits.contains("R.string.a11y_expand"))
        assertTrue(credits.contains("R.string.a11y_collapse"))
        assertTrue(credits.contains("R.string.a11y_open_in_browser"))
        assertTrue(credits.contains("onClickLabel = openInBrowserLabel"))
        assertTrue(credits.contains("AlongTheme.typography.bodyCompact.copy(textDecoration = TextDecoration.Underline)"))
    }

    @Test
    fun decision2284_theThreeLanguages_nameThingsAsIosDoes() {
        fun said(name: String) = languages.map { strings(it).getValue(name) }
        // Saving: the button and the slot it writes have one name.
        assertEquals(listOf("Autosave", "自動存檔", "自動保存"), said("saves_autosave_action"))
        assertEquals(said("saves_autosave_action"), said("saves_autosave_label"))
        assertEquals("ゲームを保存", said("saves_save_current_action")[2])

        // A map has one name in the picker and in the storage list: iOS's.
        val ios = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/AirRoutes.swift").readText()
        val iosJa = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Translations/Japanese_D_K.swift").readText().lines()
        for ((pick, storage) in listOf("region_pick_name_kansai" to "storage_region_kansai", "region_pick_name_fukuoka" to "storage_region_kyushu")) {
            val (en, zh, ja) = said(pick)
            assertEquals(pick, said(pick), said(storage))
            assertTrue("iOS has other names for $en", ios.contains("language.text(\"$en\", \"$zh\")"))
            assertTrue("iOS has another Japanese for $en", "$en\t$ja" in iosJa)
        }

        for (folder in languages) {
            val texts = strings(folder) + plurals(folder).flatMap { (name, items) -> items.map { "$name/${it.key}" to it.value } }
            for ((name, text) in texts) {
                if (folder == "values-zh-rTW") {
                    for (word in listOf("行動數據", "跟拍", "台北101")) assertFalse("$name: $text", text.contains(word))
                }
                if (folder == "values-ja") {
                    // 地図 is the map; マップ stays in the overview's name, as on iOS, and in "base map".
                    assertFalse("$name: $text", text.replace("路線網マップ", "").replace("ベースマップ", "").contains("マップ"))
                    // Counters follow their number without a space.
                    assertFalse("$name: $text", Regex("""[$]d (?:日目|本|両|路線|駅|車庫|編成|分|個|件|回)""").containsMatchIn(text))
                    // Kanji Japanese writes in a newer form.
                    assertFalse("$name: $text", text.any { it in "權區國學會經圖變轉實廣驛鐵臺灣" })
                }
            }
        }
    }

    @Test
    fun decision2464_theTrainAppearanceRow_isSaidInThreeLanguages_andReachesTheMap() {
        val names = listOf("change", "note", "tip", "none", "listed", "locked", "needs_map", "done").map { "train_appearance_$it" }
        for (folder in languages) {
            val said = strings(folder).filterKeys { it.startsWith("train_appearance_") }
            assertEquals(folder, names.toSet(), said.keys)
            assertTrue(folder, said.values.none { it.isBlank() || it.contains('%') })
        }
        assertEquals(listOf("Change appearance", "更換外觀", "外観を変更"), languages.map { strings(it).getValue("train_appearance_change") })

        val sheet = source("ui/panels/TrainAppearanceSheet.kt")
        for (name in names) assertTrue(name, sheet.contains("R.string.$name"))
        // A line with nothing to choose has no row, and a locked train takes no tap.
        assertTrue(sheet.contains("if (!state.offers(line.id)) return"))
        assertTrue(sheet.contains("enabled = !isLocked, role = Role.RadioButton"))
        assertTrue(sheet.contains(".heightIn(min = MIN_TOUCH_TARGET_DP)"))

        val page = source("ui/panels/OperationalPanels.kt")
        assertTrue(page.contains("TrainAppearanceLeaf(line = line)"))
        assertTrue("one of the two chooses the looks at a time", page.contains("if (livery != null && !wearsAnotherTrain(line))"))

        val screen = source("GameScreen.kt")
        assertTrue(screen.contains("LocalTrainAppearanceEditing provides trainAppearanceEditing,"))
        assertTrue(screen.contains("session.setTrainAppearanceAccess(appearanceAccess)"))
        val filament = screen.indexOf("FilamentMap3D(")
        assertTrue(
            screen.substring(filament, screen.indexOf("LeaderPins3DHudSlot(", filament))
                .contains("trainAppearances = trainAppearance.setKeysByLineIndex,"),
        )
        assertTrue(source("MainActivity.kt").contains("SharedPreferencesTrainAppearancePreferenceStore("))

        // The tip is said once on a device.
        val kept = mutableMapOf<String, Boolean>()
        val files = mutableSetOf<String>()
        fun opened() = AppPreferencesStore(device(kept, files))
        assertFalse(opened().loadTrainAppearanceTipSeen())
        opened().saveTrainAppearanceTipSeen()
        assertTrue(opened().loadTrainAppearanceTipSeen())
    }
}
