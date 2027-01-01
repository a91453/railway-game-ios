package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ui.panels.HeadwayEditState
import io.github.a91453.railwaygame.ui.panels.HeadwayEditor
import io.github.a91453.railwaygame.ui.panels.HeadwayHours
import io.github.a91453.railwaygame.ui.panels.HeadwayPeriod
import io.github.a91453.railwaygame.ui.panels.LineHeadwayChange
import io.github.a91453.railwaygame.ui.panels.LineHeadwayDesk
import io.github.a91453.railwaygame.ui.panels.LineHeadwayJson
import io.github.a91453.railwaygame.ui.panels.LineHeadwayPlan
import io.github.a91453.railwaygame.ui.panels.LineHeadwaySnapshot
import io.github.a91453.railwaygame.ui.panels.PendingHeadway
import io.github.a91453.railwaygame.ui.panels.headwayHoursText
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** Decision 1870 (AND-C): a line's headway in each period of the day. */
class LineTimetableCardTest {
    /** The text `rg_world_line_timetable_json` gives, keys in byte order. */
    private fun json(
        targets: List<Int?> = listOf(4, 6, 8),
        headways: List<Int?> = targets,
        paused: Boolean = false,
        lineId: Long = 7L,
    ): String {
        val levels = listOf("peak", "offPeak", "low")
        val hours = listOf(
            """{"endMinute":600,"startMinute":420},{"endMinute":1200,"startMinute":960}""",
            """{"endMinute":960,"startMinute":600},{"endMinute":1260,"startMinute":1200}""",
            """{"endMinute":1860,"startMinute":1260}""",
        )
        val periods = levels.indices.joinToString(",") { i ->
            """{"headwayMinutes":${headways[i]},"hours":[${hours[i]}],"level":"${levels[i]}",""" +
                """"runsToday":null,"targetHeadwayMinutes":${targets[i]},"trainsNeeded":4}"""
        }
        return """{"assignedTrains":4,"currentLevel":"peak","hasFixedTimetable":false,"isPaused":$paused,"lineId":$lineId,""" +
            """"lineIndex":0,"maxHeadwayMinutes":60,"minHeadwayMinutes":2,"periods":[$periods],"schema":1}"""
    }

    private fun plan(
        targets: List<Int?> = listOf(4, 6, 8),
        headways: List<Int?> = targets,
        paused: Boolean = false,
    ): LineHeadwayPlan = LineHeadwayJson.plan(json(targets, headways, paused).toByteArray())!!

    // ---- reading

    @Test
    fun snapshot_isReadWhole() {
        val plan = plan(targets = listOf(4, null, 8), headways = listOf(5, 9, 8))
        assertEquals(7L, plan.lineId)
        assertEquals(0, plan.lineIndex)
        assertEquals(HeadwayPeriod.PEAK, plan.currentPeriod)
        assertEquals(2..60, plan.minMinutes..plan.maxMinutes)
        assertEquals(4, plan.assignedTrains)
        assertTrue(plan.canEdit)
        assertEquals(listOf(4, null, 8), plan.periods.map { it.targetMinutes })
        assertEquals(listOf(5, 9, 8), plan.periods.map { it.headwayMinutes })
        assertEquals(listOf(HeadwayHours(1260, 1860)), plan[HeadwayPeriod.LOW].hours)
        assertFalse(plan(paused = true).canEdit)
    }

    @Test
    fun snapshot_thatIsNotOneOfThese_isNoSnapshot() {
        val good = json()
        assertNull(LineHeadwayJson.plan(null))
        assertNull(LineHeadwayJson.plan(ByteArray(0)))
        val bad = listOf(
            good.replace("\"schema\":1", "\"schema\":2"),
            good.replace("\"level\":\"low\"", "\"level\":\"night\""),
            good.replace("\"level\":\"low\"", "\"level\":\"peak\""),
            good.replace("\"lineId\":7,", ""),
            good.replace("\"maxHeadwayMinutes\":60", "\"maxHeadwayMinutes\":1"),
            good.replace("\"startMinute\":1260", "\"startMinute\":null"),
            good.dropLast(1),
        )
        for (text in bad) {
            assertNotEquals(good, text)
            assertNull(text, LineHeadwayJson.plan(text.toByteArray()))
        }
    }

    @Test
    fun hours_overMidnight_areOneStretch() {
        assertEquals("07:00–10:00 · 16:00–20:00", headwayHoursText(listOf(HeadwayHours(420, 600), HeadwayHours(960, 1200))))
        assertEquals("21:00–07:00", headwayHoursText(listOf(HeadwayHours(1260, 1860))))
        assertEquals("21:00–24:00", headwayHoursText(listOf(HeadwayHours(1260, 1440))))
        assertEquals("00:00–24:00", headwayHoursText(listOf(HeadwayHours(0, 1440))))
    }

    // ---- the taps

    @Test
    fun steps_stopAtTheLimits() {
        val idle = HeadwayEditState()
        val edge = plan(targets = listOf(2, 60, 90))
        assertNull(HeadwayEditor.stepped(edge, idle, HeadwayPeriod.PEAK, -1))
        assertEquals(3, HeadwayEditor.stepped(edge, idle, HeadwayPeriod.PEAK, +1))
        assertEquals(59, HeadwayEditor.stepped(edge, idle, HeadwayPeriod.OFF_PEAK, -1))
        assertNull(HeadwayEditor.stepped(edge, idle, HeadwayPeriod.OFF_PEAK, +1))
        // 90 minutes, set on another device: it can only come back inside the limits.
        assertEquals(60, HeadwayEditor.stepped(edge, idle, HeadwayPeriod.LOW, -1))
        assertNull(HeadwayEditor.stepped(edge, idle, HeadwayPeriod.LOW, +1))
        assertNull(HeadwayEditor.stepped(edge, idle, HeadwayPeriod.PEAK, 0))
    }

    @Test
    fun anAutomaticPeriod_stepsFromTheHeadwayItKeeps() {
        val idle = HeadwayEditState()
        val automatic = plan(targets = listOf(null, null, null), headways = listOf(7, 120, null))
        assertEquals(8, HeadwayEditor.stepped(automatic, idle, HeadwayPeriod.PEAK, +1))
        assertEquals(60, HeadwayEditor.stepped(automatic, idle, HeadwayPeriod.OFF_PEAK, -1))
        // No trains then: the first headway is the same whichever button is tapped.
        for (delta in listOf(-1, +1)) {
            assertEquals(HeadwayEditor.FIRST_MINUTES, HeadwayEditor.stepped(automatic, idle, HeadwayPeriod.LOW, delta))
        }
        for (period in HeadwayPeriod.entries) assertFalse(HeadwayEditor.canReset(automatic, idle, period))
    }

    @Test
    fun aPausedLineAndARealTimetable_takeNoTaps() {
        val idle = HeadwayEditState()
        for (locked in listOf(plan(paused = true), plan().copy(isRealTimetable = true))) {
            for (period in HeadwayPeriod.entries) {
                assertNull(HeadwayEditor.stepped(locked, idle, period, -1))
                assertNull(HeadwayEditor.stepped(locked, idle, period, +1))
                assertFalse(HeadwayEditor.canReset(locked, idle, period))
            }
        }
    }

    @Test
    fun quickTaps_countOnFromEachOther_andGiveWayWhenAnswered() {
        val before = LineHeadwaySnapshot(plan(), answered = 40L)
        var state = HeadwayEditState()
        val sent = ArrayList<LineHeadwayChange>()
        repeat(3) {
            val minutes = HeadwayEditor.stepped(before.plan!!, state, HeadwayPeriod.PEAK, +1)!!
            val (next, change) = HeadwayEditor.request(before.plan, state, before, HeadwayPeriod.PEAK, minutes)
            state = next
            sent.add(change)
        }
        assertEquals(listOf(5, 6, 7), sent.map { it.minutes })
        assertEquals(listOf(41L, 42L, 43L), sent.map { it.request })
        assertEquals(7, HeadwayEditor.target(before.plan!!, state, HeadwayPeriod.PEAK))
        // The other periods still show the game's.
        assertEquals(6, HeadwayEditor.target(before.plan, state, HeadwayPeriod.OFF_PEAK))

        // The first two answered: the last tap still stands.
        val half = LineHeadwaySnapshot(plan(targets = listOf(6, 6, 8)), answered = 42L)
        assertEquals(7, HeadwayEditor.target(half.plan!!, HeadwayEditor.settle(state, half), HeadwayPeriod.PEAK))
        val all = LineHeadwaySnapshot(plan(targets = listOf(7, 6, 8)), answered = 43L)
        val settled = HeadwayEditor.settle(state, all)
        assertTrue(settled.pending.isEmpty())
        assertFalse(settled.refused)
        assertEquals(settled, HeadwayEditor.settle(settled, all))
    }

    @Test
    fun aRefusedTap_showsTheGamesHeadwayAgain_untilTheNextTap() {
        val snapshot = LineHeadwaySnapshot(plan())
        val (waiting, change) = HeadwayEditor.request(snapshot.plan!!, HeadwayEditState(), snapshot, HeadwayPeriod.LOW, 20)
        assertEquals(PendingHeadway(1L, 20), waiting.pending[HeadwayPeriod.LOW])
        val no = snapshot.copy(answered = change.request, refused = true)
        val settled = HeadwayEditor.settle(waiting, no)
        assertTrue(settled.refused)
        assertEquals(8, HeadwayEditor.target(no.plan!!, settled, HeadwayPeriod.LOW))
        val (again, _) = HeadwayEditor.request(no.plan, settled, no, HeadwayPeriod.LOW, 9)
        assertFalse(HeadwayEditor.settle(again, no).refused)
        // Someone else's refusal says nothing about a card with no taps waiting.
        assertFalse(HeadwayEditor.settle(HeadwayEditState(), no).refused)
    }

    @Test
    fun backToAutomatic_isShownAtOnce() {
        val snapshot = LineHeadwaySnapshot(plan())
        val idle = HeadwayEditState()
        assertTrue(HeadwayEditor.canReset(snapshot.plan!!, idle, HeadwayPeriod.PEAK))
        val (waiting, change) = HeadwayEditor.request(snapshot.plan, idle, snapshot, HeadwayPeriod.PEAK, GameCoreNative.HEADWAY_AUTOMATIC)
        assertEquals(0, change.minutes)
        assertNull(HeadwayEditor.target(snapshot.plan, waiting, HeadwayPeriod.PEAK))
        assertFalse(HeadwayEditor.canReset(snapshot.plan, waiting, HeadwayPeriod.PEAK))
    }

    // ---- the GameCore thread's side

    @Test
    fun desk_setsOnlyThePeriodTapped_andAnswersWithWhatTheGameThenSays() {
        val writes = ArrayList<List<Int>>()
        var targets = listOf<Int?>(4, 6, 8)
        val desk = LineHeadwayDesk(
            read = { _, index -> if (index == 0) json(targets).toByteArray() else null },
            write = { _, index, peak, offPeak, low ->
                writes.add(listOf(index, peak, offPeak, low))
                targets = listOf(4, offPeak, 8)
                GameCoreNative.STATUS_OK
            },
        )
        desk.refresh(1L, null)
        assertNull(desk.snapshot.value.plan)
        desk.refresh(1L, 0)
        assertEquals(6, desk.snapshot.value.plan!![HeadwayPeriod.OFF_PEAK].targetMinutes)
        assertTrue(desk.apply(1L, LineHeadwayChange(5L, 7L, 0, HeadwayPeriod.OFF_PEAK, 12)))
        assertEquals(listOf(listOf(0, -1, 12, -1)), writes)
        assertEquals(LineHeadwaySnapshot(plan(targets = listOf(4, 12, 8)), answered = 5L, refused = false), desk.snapshot.value)
        // A later look at the line keeps the answer.
        desk.refresh(1L, 0)
        assertEquals(5L, desk.snapshot.value.answered)
        desk.refresh(1L, 3)
        assertNull(desk.snapshot.value.plan)
    }

    @Test
    fun desk_neverChangesAnotherLine_andSaysWhenTheGameRefuses() {
        var writes = 0
        var status = GameCoreNative.STATUS_OK
        val desk = LineHeadwayDesk(
            read = { _, _ -> json(lineId = 8L).toByteArray() },
            write = { _, _, _, _, _ -> writes++; status },
        )
        desk.refresh(1L, 0)
        // Line 7 was tapped, and another world with line 8 there was opened before the tap arrived.
        assertFalse(desk.apply(1L, LineHeadwayChange(1L, 7L, 0, HeadwayPeriod.PEAK, 5)))
        assertEquals(0, writes)
        assertTrue(desk.snapshot.value.refused)
        assertEquals(8L, desk.snapshot.value.plan?.lineId)
        for (refusal in listOf(GameCoreNative.STATUS_LOCKED, GameCoreNative.STATUS_INVALID_TARGET, GameCoreNative.STATUS_FAILED)) {
            status = refusal
            assertFalse(desk.apply(1L, LineHeadwayChange(2L, 8L, 0, HeadwayPeriod.PEAK, 5)))
            assertTrue(desk.snapshot.value.refused)
        }
        assertEquals(3, writes)
    }

    @Test
    fun desk_isMadeWithoutTheLibrary() {
        // No library here: a session is made on the main thread, before the game's own thread loads it.
        assertEquals(LineHeadwaySnapshot(), LineHeadwayDesk().snapshot.value)
    }

    // ---- the bridge, the strings and the wiring

    @Test
    fun theThreeFiles_haveTheSameFunctions() {
        val header = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/include/GameCoreC.h").readText()
        val jni = StringsAndWiringTestSources.repositoryFile("Sources/GameCoreJNI/GameCoreJNI.c").readText()
        val native = StringsAndWiringTestSources.source("GameCoreNative.kt")
        val declared = Regex("""(?m)^\w[\w *]*\b(rg_world_\w+)\(""").findAll(header).map { it.groupValues[1] }.toSet()
        val table = jni.substring(jni.indexOf("static const JNINativeMethod methods[] = {"))
        val registered = Regex("""(?m)^ {4}\{"(\w+)", """).findAll(table).map { it.groupValues[1] }.toSet()
        val externals = Regex("""@JvmStatic external fun (\w+)\(""").findAll(native).map { it.groupValues[1] }.toSet()
        assertEquals(75, declared.size)
        assertEquals(80, registered.size)
        assertEquals(registered, externals)
        assertTrue(declared.containsAll(listOf("rg_world_line_timetable_json", "rg_world_line_set_period_headways")))
        assertTrue(registered.containsAll(listOf("lineTimetableJson", "lineSetPeriodHeadways")))
        assertTrue(header.contains("#define RG_HEADWAY_KEEP (${GameCoreNative.HEADWAY_KEEP})"))
        assertTrue(header.contains("#define RG_HEADWAY_AUTOMATIC ${GameCoreNative.HEADWAY_AUTOMATIC}"))
    }

    private fun strings(folder: String, file: String = "strings_timetable.xml"): Map<String, String> {
        val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/$file")).getElementsByTagName("string")
        return (0 until nodes.length).associate { nodes.item(it).attributes.getNamedItem("name").nodeValue to nodes.item(it).textContent }
    }

    /** The one plural of the card, by quantity. */
    private fun trainsNeeded(folder: String): Map<String, String> {
        val plurals = DocumentBuilderFactory.newInstance().newDocumentBuilder()
            .parse(File(StringsAndWiringTestSources.mainDir(), "res/$folder/strings_timetable.xml")).getElementsByTagName("plurals")
        assertEquals(folder, 1, plurals.length)
        val plural = plurals.item(0) as org.w3c.dom.Element
        assertEquals("timetable_edit_trains_fmt", plural.getAttribute("name"))
        val items = plural.getElementsByTagName("item")
        return (0 until items.length).map { items.item(it) as org.w3c.dom.Element }.associate { it.getAttribute("quantity") to it.textContent }
    }

    @Test
    fun everyLanguage_saysTheSameThings() {
        val card = StringsAndWiringTestSources.source("ui/panels/LineTimetableCard.kt")
        val arguments = Regex("""%\d\${'$'}[ds]""")
        val english = strings("values")
        // Decision 1986: the fifteenth text, the trains needed, is a plural.
        assertEquals(14, english.size)
        // Its own file: no name is also in the shared one.
        assertTrue(english.keys.none { it in strings("values", "strings.xml") })
        for ((name, _) in english) assertTrue("$name is not shown", Regex("R\\.string\\.$name\\b").containsMatchIn(card))
        for (folder in listOf("values-zh-rTW", "values-ja")) {
            val table = strings(folder)
            assertEquals(folder, english.keys.toList(), table.keys.toList())
            for ((name, text) in table) {
                assertTrue("$folder/$name", text.isNotBlank() && text != english[name])
                assertEquals("$folder/$name", arguments.findAll(english.getValue(name)).map { it.value }.sorted().toList(),
                    arguments.findAll(text).map { it.value }.sorted().toList())
            }
        }
        assertTrue(card.contains("pluralStringResource(R.plurals.timetable_edit_trains_fmt, row.trainsNeeded, row.trainsNeeded, plan.assignedTrains)"))
        val needed = listOf("values", "values-zh-rTW", "values-ja").associateWith { trainsNeeded(it) }
        assertEquals(listOf("one", "other"), needed.getValue("values").keys.toList())
        for (folder in listOf("values-zh-rTW", "values-ja")) assertEquals(folder, listOf("other"), needed.getValue(folder).keys.toList())
        assertTrue(needed.getValue("values").getValue("one").startsWith("Needs %1\$d train, "))
        assertTrue(needed.getValue("values").getValue("other").startsWith("Needs %1\$d trains, "))
        for ((folder, forms) in needed) for ((quantity, text) in forms) {
            assertEquals("$folder/$quantity", listOf("%1\$d", "%2\$d"), arguments.findAll(text).map { it.value }.sorted().toList())
        }
        val chinese = strings("values-zh-rTW").values.joinToString("\n")
        assertTrue(chinese.contains("班距"))
        assertFalse(chinese.contains("發車間隔"))
    }

    @Test
    fun theCard_isUnderTheTimetable_andLeftOutUntilTheGameProvidesIt() {
        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        assertTrue(panels.indexOf("LineTimetableCard(state = timetable") < panels.indexOf("LineHeadwayEditorLeaf(line = line)"))
        val card = StringsAndWiringTestSources.source("ui/panels/LineTimetableCard.kt")
        assertTrue(card.contains("val LocalLineHeadwayEditing = staticCompositionLocalOf<LineHeadwayEditing?> { null }"))
        assertTrue(card.contains("val editing = LocalLineHeadwayEditing.current ?: return"))
        // Every control is a 48 dp target (decision 1406).
        assertEquals(2, card.split("AlongTouchTargetBox(\n").size - 1)
        assertFalse(card.contains(".clickable"))
    }

    @Test
    fun theGame_providesTheCard_andAnswersOnItsOwnThread() {
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        val command = session.substringAfter("fun setLinePeriodHeadway(change: LineHeadwayChange) {").substringBefore("\n    }\n")
        val steps = listOf("enqueueForWorld(change.worldEpoch) { ctx ->", "unsaved.markPlayerChange()", "headwayDesk.apply(ctx.world, change)", "refreshOperationalTelemetry(")
            .map { command.indexOf(it) }
        assertTrue("$steps", steps.all { it >= 0 } && steps == steps.sorted())
        // Read with the rest of the selected line's data, and cleared with it.
        val refresh = session.substringAfter("private fun refreshOperationalTelemetry(").substringBefore("\n    }\n")
        assertTrue(refresh.contains("headwayDesk.refresh(world, lineIdx?.takeIf { it in linesSnapshot.indices })"))

        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        assertTrue(screen.contains("LineHeadwayEditing(session.lineHeadways, session::setLinePeriodHeadway)"))
        assertTrue(screen.contains("LocalLineHeadwayEditing provides lineHeadwayEditing,"))
    }
}
