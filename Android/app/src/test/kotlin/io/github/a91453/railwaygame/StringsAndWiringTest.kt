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
        assertTrue(screen.contains("session.startTaiwanNewGame(label, managementMode = managementMode)"))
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
        assertTrue(map.contains("drawnTrainIndex(i, liveConsists.size, followedRow)"))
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
}
