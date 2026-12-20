package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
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
        // Decision 1421: the mode the player chose goes on through the unsaved-changes question.
        assertTrue(screen.contains("requestWorldSwitch(PendingWorldSwitch.TaiwanNewGame(label, managementMode))"))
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
        assertTrue(screen.contains("key = { index -> trainIdAt(liveFrame.trains3d, index) }"))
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
        assertEquals(251, english.size)
        for (folder in languages) {
            val table = strings(folder)
            assertEquals("$folder: how many strings", 251, table.size)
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
        assertFalse(job.contains("needs:"))
        assertFalse(job.contains("continue-on-error"))
        assertTrue(job.contains("JAVA_HOME_17_X64"))
        assertTrue(job.contains("./gradlew --no-daemon :app:testDebugUnitTest -x checkJniLibs"))
        // No test was skipped or filtered out, and the count is checked against the reports.
        assertFalse(job.contains("--tests"))
        assertTrue(job.contains("app/build/test-results/testDebugUnitTest"))
    }

    @Test
    fun leavingTheScreenSaves_andLanguageOrTextSizeDoNotRestartTheGame() {
        val activity = source("MainActivity.kt")
        val stop = activity.substring(activity.indexOf("override fun onStop()"), activity.indexOf("override fun onDestroy()"))
        assertTrue(stop.contains("session.autosaveIfChanged(waitMillis = AUTOSAVE_WAIT_MILLIS)"))
        assertTrue(stop.indexOf("session.autosaveIfChanged") < stop.indexOf("super.onStop()"))
        assertTrue(activity.contains("session.close(waitMillis = CLOSE_WAIT_MILLIS)"))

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
}
