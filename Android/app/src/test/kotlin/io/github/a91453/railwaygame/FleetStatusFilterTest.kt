package io.github.a91453.railwaygame

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import javax.xml.parsers.DocumentBuilderFactory

/** Decision 1962 (iOS decision 1952): the fleet's status filters, their counts, their words and how they are wired. */
class FleetStatusFilterTest {
    private val stations = listOf(
        StationPlace("Main", 0.0, 0.0, isDepot = false, sceneX = 0f, sceneZ = 0f, index = 0),
        StationPlace("Yard", 0.0, 0.0, isDepot = true, sceneX = 1_000f, sceneZ = 0f, index = 1),
    )

    /** A row of trains3d: number, state (1 moving, 2 empty), where it stands. */
    private class Row(val id: Long, val state: Int, val x: Float)

    private fun frame(vararg rows: Row): FloatArray {
        val out = FloatArray(rows.size * GameCoreNative.TRAIN_3D_STRIDE)
        rows.forEachIndexed { i, row ->
            val at = i * GameCoreNative.TRAIN_3D_STRIDE
            out[at] = row.id.toFloat()
            out[at + 1] = row.x
            out[at + 5] = row.state.toFloat()
        }
        return out
    }

    /** 1 on time, 2 five minutes late, 3 late at a platform, 4 and 5 in the yard, 6 at a platform with no service. */
    private val trains = frame(
        Row(1, 1, 400f), Row(2, 1, 500f), Row(3, 0, 10f), Row(4, 0, 950f), Row(5, 0, 1_100f), Row(6, 0, 20f),
    )
    private val services = mapOf(
        1L to 0, 2L to 5, 3L to 1, 4L to FleetStatusMath.NO_SERVICE, 5L to FleetStatusMath.NO_SERVICE, 6L to FleetStatusMath.NO_SERVICE,
    )
    private val statuses = FleetStatusMath.read(trains, 6, services, stations)
    private val everyRow = IntArray(6) { it }

    @Test
    fun eachFilter_keepsItsTrains_inTheirOrder() {
        fun rows(filter: FleetStatusFilter) = FleetStatusMath.filterRows(everyRow, statuses, filter)
        assertArrayEquals(everyRow, rows(FleetStatusFilter.ALL))
        assertArrayEquals(intArrayOf(0, 1, 2), rows(FleetStatusFilter.RUNNING))
        assertArrayEquals(intArrayOf(1, 2), rows(FleetStatusFilter.DELAYED))
        assertArrayEquals(intArrayOf(3, 4), rows(FleetStatusFilter.DEPOT))
        // Joined with the line filter: only the rows it left.
        assertArrayEquals(intArrayOf(2), FleetStatusMath.filterRows(intArrayOf(2, 5), statuses, FleetStatusFilter.DELAYED))
    }

    @Test
    fun counts_areWhatEachFilterShows_withTheTrainsOffTheTrack() {
        val counts = FleetStatusMath.counts(statuses, offTrack = 3)
        assertEquals(FleetStatusCounts(all = 9, running = 3, delayed = 2, depot = 5), counts)
        for (filter in FleetStatusFilter.entries) {
            val rows = FleetStatusMath.filterRows(everyRow, statuses, filter).size
            assertEquals("$filter", counts[filter], rows + FleetStatusMath.offTrackShown(3, filter, lineFilter = null))
        }
    }

    @Test
    fun trainsOffTheTrack_areOwnedButNotDrawn_andBelongToNoLinesList() {
        assertEquals(3, FleetStatusMath.offTrack(ownedTrains = 9, onTrack = 6))
        assertEquals("not known yet", 0, FleetStatusMath.offTrack(ownedTrains = null, onTrack = 6))
        assertEquals("sold a moment ago", 0, FleetStatusMath.offTrack(ownedTrains = 5, onTrack = 6))
        assertEquals(0, FleetStatusMath.offTrackShown(3, FleetStatusFilter.ALL, lineFilter = 0))
    }

    @Test
    fun anEmptyFleet_countsZeroEverywhere() {
        val none = FleetStatusMath.read(FloatArray(0), 0, emptyMap(), stations)
        assertEquals(FleetStatusCounts(0, 0, 0, 0), FleetStatusMath.counts(none, 0))
        for (filter in FleetStatusFilter.entries) {
            assertEquals(0, FleetStatusMath.filterRows(IntArray(0), none, filter).size)
        }
    }

    @Test
    fun lessThanAMinute_isOnTime_asOnIos() {
        assertEquals(0, FleetStatusMath.lateMinutes(0.0))
        assertEquals(0, FleetStatusMath.lateMinutes(59.0))
        assertEquals(1, FleetStatusMath.lateMinutes(60.0))
        assertEquals(5, FleetStatusMath.lateMinutes(359.0))
        assertEquals(FleetStatusMath.NO_SERVICE, FleetStatusMath.lateMinutes(-1.0))
        assertEquals(FleetStatusMath.NO_SERVICE, FleetStatusMath.lateMinutes(Double.NaN))
    }

    @Test
    fun aTrainNotAskedYet_isRunningOnlyWhileItMoves_andNeverGuessedIntoADepot() {
        val unasked = FleetStatusMath.read(trains, 6, emptyMap(), stations)
        assertEquals(FleetStatusCounts(all = 6, running = 2, delayed = 0, depot = 0), FleetStatusMath.counts(unasked, 0))
        // A train that just set out is not in the depot, whatever was last heard of it.
        val leaving = FleetStatusMath.statusOf(moving = true, service = FleetStatusMath.NO_SERVICE) { true }
        assertEquals(FleetTrainStatus(inService = true, lateMinutes = 0, inDepot = false), leaving)
        assertFalse(FleetStatusMath.nearestStationIsDepot(0f, 0f, emptyList()))
    }

    @Test
    fun theDirectory_asksEveryTrainInTurn_andForgetsThoseGone() {
        val asked = ArrayList<Long>()
        val answers = services.toMutableMap()
        val directory = TrainServiceDirectory(perPass = 4)
        val lookup: (Long) -> Int? = { id -> asked += id; answers[id] }
        assertTrue(directory.update(trains, 6, lookup))
        assertEquals(listOf(1L, 2L, 3L, 4L), asked)
        assertTrue(directory.update(trains, 6, lookup))
        assertEquals(listOf(5L, 6L, 1L, 2L), asked.drop(4))
        assertEquals(services, directory.snapshot())
        assertFalse("nothing new", directory.update(trains, 6, lookup))

        // Train 2 makes up its time; then only train 1 is left on the track.
        answers[2L] = 0
        repeat(2) { directory.update(trains, 6, lookup) }
        assertEquals(0, directory.snapshot()[2L])
        assertTrue(directory.update(trains, 1, lookup))
        assertEquals(mapOf(1L to 0), directory.snapshot())
        assertTrue(directory.update(trains, 0, lookup))
        assertFalse(directory.clear())
    }

    private val folders = listOf("values", "values-zh-rTW", "values-ja")

    private fun strings(folder: String): Map<String, String> {
        val out = LinkedHashMap<String, String>()
        val files = File(StringsAndWiringTestSources.mainDir(), "res/$folder").listFiles { file -> file.name.startsWith("strings") }
        for (file in files.orEmpty()) {
            val nodes = DocumentBuilderFactory.newInstance().newDocumentBuilder().parse(file).getElementsByTagName("string")
            for (index in 0 until nodes.length) {
                out[nodes.item(index).attributes.getNamedItem("name").nodeValue] = nodes.item(index).textContent
            }
        }
        return out
    }

    @Test
    fun theFilters_areNamedInThreeLanguages() {
        val expected = mapOf(
            "fleet_status_all" to listOf("All", "全部", "すべて"),
            "fleet_status_running" to listOf("Running", "運行中", "運行中"),
            "fleet_status_delayed" to listOf("Delayed", "誤點", "遅延"),
            "fleet_status_depot" to listOf("In depot", "機廠待命中", "車両基地待機中"),
        )
        val tables = folders.map(::strings)
        for ((name, words) in expected) assertEquals(name, words, tables.map { it.getValue(name) })
        val said = listOf(
            "fleet_empty_all", "fleet_empty_running", "fleet_empty_delayed", "fleet_empty_depot",
            "fleet_show_all", "fleet_train_late_fmt", "fleet_off_track_fmt",
        )
        for (name in said) {
            val words = tables.map { it.getValue(name) }
            assertTrue("$name is empty", words.all { it.isNotBlank() })
            assertEquals("$name is left in another language", 3, words.toSet().size)
        }
    }

    @Test
    fun taiwansWords_areWudianAndJichang() {
        for ((name, text) in strings("values-zh-rTW")) {
            for (word in listOf("延誤", "車庫")) assertFalse("$name says $word", text.contains(word))
        }
        val board = StringsAndWiringTestSources.source("StationDepartureBoardAdvisor.kt")
        assertFalse(board.contains("延誤"))
    }

    @Test
    fun theFilters_areWired_andTalkBackSaysWhichIsChosen() {
        val screen = StringsAndWiringTestSources.source("GameScreen.kt")
        val leaf = screen.substring(screen.indexOf("private fun TrainListPanelLeaf("), screen.indexOf("private fun TrainListRow("))
        assertTrue(leaf.contains("selected = statusFilter.takeIf { trainTab == TRAIN_TAB_LIST },"))
        assertTrue(leaf.contains("FleetStatusMath.filterRows(lineRows, statuses, statusFilter)"))
        assertTrue(leaf.contains("FleetStatusEmpty("))
        assertTrue(leaf.contains("R.string.fleet_off_track_fmt"))
        assertTrue(screen.contains("trainServicesFlow = session.trainServices,"))

        val panels = StringsAndWiringTestSources.source("ui/panels/OperationalPanels.kt")
        val row = panels.substring(panels.indexOf("internal fun FleetStatusFilterRow("), panels.indexOf("internal fun FleetStatusEmpty("))
        assertTrue(row.contains("Modifier.selectableGroup()"))
        assertTrue(row.contains("FleetStatusFilter.entries.forEach"))
        // The pill: 48 dp to touch, one of a group with its state, on the theme's own colours (AlongThemeContrastTest).
        val pill = panels.substring(panels.indexOf("private fun FilterPill("), panels.indexOf("private fun MicroTag("))
        assertTrue(pill.contains("AlongTouchTargetBox("))
        assertTrue(pill.contains("role = if (selected != null) Role.RadioButton else Role.Button,"))
        assertTrue(pill.contains("Modifier.semantics { this.selected = selected }"))
        assertTrue(pill.contains("color = if (chosen) c.onAccentTeal else c.textSecondary,"))

        // Field 12 of what trainFollow writes is the lateness, and nobody asks while no screen reads it.
        val session = StringsAndWiringTestSources.source("GameSession.kt")
        assertTrue(session.contains("const val TRAIN_FOLLOW_LATENESS_FIELD = 12"))
        assertTrue(session.contains("if (_trainServices.subscriptionCount.value > 0) {"))
        val fields = DoubleArray(GameCoreNative.TRAIN_FOLLOW_STRIDE) { it.toDouble() }
        assertEquals(12L, TrainFollowState.fromFields(fields)!!.latenessSeconds)
    }
}
