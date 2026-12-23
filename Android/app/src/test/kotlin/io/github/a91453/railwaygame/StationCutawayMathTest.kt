package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.StationCutaway.Bounds
import io.github.a91453.railwaygame.StationCutaway.Clip
import io.github.a91453.railwaygame.StationCutaway.ClipAxis
import io.github.a91453.railwaygame.StationCutaway.Part
import io.github.a91453.railwaygame.StationCutaway.PartToggle
import io.github.a91453.railwaygame.StationCutaway.Piece
import io.github.a91453.railwaygame.StationCutaway.Plan
import io.github.a91453.railwaygame.StationCutaway.Point
import io.github.a91453.railwaygame.StationCutaway.State
import io.github.a91453.railwaygame.StationCutaway.Storey
import io.github.a91453.railwaygame.StationCutaway.StoreyID
import io.github.a91453.railwaygame.StationCutaway.Waypoint
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Decision 1853: the station cutaway's rules, as `Map3DStationCutawayTests`
 * (decision 1825) has them: on the demonstration station and on made-up ones
 * with other storeys. The last part tests what only the Android view has.
 */
class StationCutawayMathTest {
    private val plan = Plan.MINQUAN_WEST
    private val above = Point(-120f, 180f, 160f)

    /** A slab, a column, two walls, a lift's glass and a ceiling on every storey; the hall's is its roof. */
    private val pieces: List<Piece> = plan.storeys.flatMap { storey ->
        val low = storey.bounds.minimum
        val high = storey.bounds.maximum
        val floor = storey.floor
        listOf(
            Piece(storey.id, Part.SLAB, Bounds(low, Point(high.x, floor, high.z))),
            Piece(storey.id, Part.COLUMN, Bounds(Point(-2f, floor, 20f), Point(2f, floor + 3, 24f))),
            Piece(storey.id, Part.WALL, Bounds(Point(low.x, floor, low.z), Point(low.x + 1, floor + 4, high.z)), 0.18f),
            Piece(storey.id, Part.WALL, Bounds(Point(high.x - 1, floor, low.z), Point(high.x, floor + 4, high.z)), 0.18f),
            Piece(storey.id, Part.VERTICAL, Bounds(Point(10f, floor, 10f), Point(13f, floor + 3, 13f)), 0.4f),
            Piece(
                storey.id, if (storey.id == StoreyID.HALL) Part.ROOF else Part.CEILING,
                Bounds(Point(low.x, floor + 4, low.z), Point(high.x, floor + 4.3f, high.z)), 0.12f,
            ),
        )
    }

    private fun drawn(state: State, eye: Point = above): List<Piece> = plan.drawOrder(pieces, state, eye).map { pieces[it.piece] }
    private fun codes(storeys: Iterable<StoreyID>) = storeys.map { it.code }

    // region Storeys

    @Test fun theStationHasItsFiveStoreysFromTheTop() {
        assertEquals(listOf("GL", "1F", "B1", "B2", "B3"), codes(plan.storeys.map { it.id }))
        for ((upper, lower) in plan.storeys.drop(1).zipWithNext()) assertTrue(upper.floor > lower.floor)
        assertNull(plan.storey(StoreyID("B9")))
    }

    @Test fun allStoreysShowUntilOneIsChosenAlone() {
        var state = State()
        assertEquals(plan.storeys.map { it.id }.toSet(), drawn(state).map { it.storey }.toSet())
        assertEquals(pieces.size, drawn(state).size)
        for (storey in plan.storeys.map { it.id }) {
            state = state.togglingSolo(storey)
            assertEquals(storey, state.solo)
            val shown = drawn(state)
            assertEquals(setOf(storey), shown.map { it.storey }.toSet())
            assertFalse("${storey.code} alone is open from above", shown.any { it.part.isCover })
            assertTrue(shown.any { it.part == Part.SLAB })
            state = state.togglingSolo(storey)
            assertNull(state.solo)
        }
        assertEquals(pieces.size, drawn(state).size)
    }

    @Test fun storeysAndPartsAreSwitchedOffOneByOne() {
        var state = State().toggling(StoreyID.GROUND).toggling(StoreyID.B2)
        assertEquals(setOf(StoreyID.HALL, StoreyID.B1, StoreyID.B3), drawn(state).map { it.storey }.toSet())
        state = state.toggling(StoreyID.B2)
        assertEquals(setOf(StoreyID.HALL, StoreyID.B1, StoreyID.B2, StoreyID.B3), drawn(state).map { it.storey }.toSet())

        // One alone goes before the switches, and leaves them as they were.
        state = state.togglingSolo(StoreyID.GROUND)
        assertEquals(setOf(StoreyID.GROUND), drawn(state).map { it.storey }.toSet())
        state = state.togglingSolo(StoreyID.GROUND)
        assertFalse(state.shows(StoreyID.GROUND))
        state = state.showingAllStoreys()
        assertEquals(State(), state)
        assertEquals(State().hashCode(), state.hashCode())

        for (toggle in PartToggle.entries) {
            state = state.toggling(toggle)
            assertFalse(drawn(state).any { it.part.toggle == toggle })
            assertEquals(pieces.count { it.part.toggle != toggle }, drawn(state).size)
            state = state.toggling(toggle)
        }
        assertEquals(State(), state)
    }

    @Test fun theModelsNamesGoToTheirParts() {
        assertEquals(Part.SLAB, Part.ofModel("slab"))
        assertEquals(PartToggle.WALLS, Part.ofModel("dwall")?.toggle)
        assertEquals(true, Part.ofModel("ceil")?.isCover)
        assertEquals(true, Part.ofModel("roof")?.isCover)
        assertEquals(PartToggle.VERTICAL, Part.ofModel("vert")?.toggle)
        for (left in listOf("people", "train", "tree", "ground", "track", "tunnel", "")) assertNull(left, Part.ofModel(left))
        assertEquals(PartToggle.entries.toSet(), Part.entries.mapNotNull { it.toggle }.toSet())
        assertEquals(5, PartToggle.entries.size)
        assertNull("a floor cannot be switched off", Part.SLAB.toggle)
    }

    // endregion
    // region Drawn apart

    /** Every two levels' boxes, stairs and all, clear of each other. */
    private fun assertApart(plan: Plan, gap: Float) {
        val state = State(explode = 1f)
        for (upper in plan.storeys) for (lower in plan.storeys) if (upper.level > lower.level) {
            val between = plan.bounds(upper.id, state)!!.minimum.y - plan.bounds(lower.id, state)!!.maximum.y
            assertTrue("${upper.id.code} over ${lower.id.code}: $between", between >= gap - 0.001f)
        }
    }

    @Test fun theStoreysDoNotMeetWhenDrawnApart() {
        assertApart(plan, 10f)
        assertEquals(listOf(46f, 46f, 24f, 0f, -24f), plan.storeys.map { it.lift })
    }

    @Test fun theFurtherApartTheFurtherBetweenTheFloors() {
        fun floors(explode: Float) = plan.storeys.map { it.floor + plan.lift(it.id, State(explode = explode)) }
        assertEquals(plan.storeys.map { it.floor }, floors(0f))
        var last = floors(0f)
        for (step in 1..20) {
            val now = floors(step / 20f)
            for (index in 2 until now.size) assertTrue(now[index - 1] - now[index] > last[index - 1] - last[index])
            last = now
        }
        assertEquals(1f, State(explode = 7f).explode)
        assertEquals(0f, State(explode = -1f).explode)
        assertEquals(0f, State(explode = Float.NaN).explode)
        assertEquals(1f, State().exploded(Float.POSITIVE_INFINITY).explode)
    }

    @Test fun anyListOfStoreysIsSpacedApart() {
        fun storey(code: String, level: Int, low: Float, high: Float) =
            Storey(StoreyID(code), level, low + 0.5f, Bounds(Point(-50f, low, -10f), Point(50f, high, 10f)))
        // Six levels, two storeys side by side on one, stairs that reach into
        // the storey over them, given in no order.
        val storeys = listOf(
            storey("B4", -4, -30f, -20f), storey("2F", 1, 6f, 12f), storey("B1", -1, -7f, 2f), storey("1F", 0, 0f, 8f),
            storey("B2", -2, -13f, -4f), storey("B2M", -2, -14f, -9f), storey("B3", -3, -20f, -10f),
        )
        for (anchor in storeys.map { it.id } + StoreyID("none")) {
            val spaced = Plan.spaced(storeys, anchor, gap = 9f)
            val plan = Plan(spaced)
            assertEquals(listOf("2F", "1F", "B1", "B2", "B2M", "B3", "B4"), codes(plan.storeys.map { it.id }))
            assertApart(plan, 9f)
            assertEquals(plan.storey(StoreyID("B2"))?.lift, plan.storey(StoreyID("B2M"))?.lift)
            assertEquals(0f, spaced.firstOrNull { it.id == anchor }?.lift ?: 0f)
        }
        assertApart(Plan(Plan.spaced(plan.storeys, StoreyID.B2)), 12f)
        assertTrue(Plan.spaced(emptyList()).isEmpty())
        assertEquals(1, Plan(listOf(storey("1F", 0, 0f, 8f), storey("1F", 1, 9f, 10f))).storeys.size)
    }

    // endregion
    // region The cut

    @Test fun theCutTakesAwayWhatIsBeforeItAndMarksWhatItCrosses() {
        for (axis in listOf(ClipAxis.Section(0), ClipAxis.Section(1), ClipAxis.Height)) {
            var before = pieces.size
            for (step in 0..20) {
                val state = State(explode = 1f, clip = Clip(axis, step / 10f - 1))
                val plane = plan.clipPlane(state)!!
                assertEquals(1f, plane.normal.length, 1e-5f)
                val items = plan.drawOrder(pieces, state, above)
                assertTrue("the further the cut, the less is left", items.size <= before)
                before = items.size
                pieces.forEachIndexed { index, piece ->
                    val box = piece.bounds.raised(plan.lift(piece.storey, state))
                    val corners = listOf(box.minimum.x, box.maximum.x).flatMap { x ->
                        listOf(box.minimum.y, box.maximum.y).flatMap { y -> listOf(box.minimum.z, box.maximum.z).map { Point(x, y, it) } }
                    }.map(plane::distance)
                    val item = items.firstOrNull { it.piece == index }
                    if (corners.max() > 0.01f) assertNotNull(item)
                    if (corners.max() < -0.01f) assertNull(item)
                    if (item != null && corners.min() < -0.01f) assertTrue(item.isCut)
                    if (item != null && corners.min() > 0.01f) assertFalse(item.isCut)
                }
            }
            assertEquals(pieces.size, plan.drawOrder(pieces, State(clip = Clip(axis, -1f)), above).size)
            assertEquals(0, plan.drawOrder(pieces, State(clip = Clip(axis, 1f)), above).size)
        }
    }

    @Test fun anUprightCutStandsStillAsTheStoreysMoveApart() {
        for (section in plan.sections.indices) {
            val clip = Clip(ClipAxis.Section(section), 0.2f)
            val together = plan.clipPlane(State(clip = clip))!!
            assertEquals(together, plan.clipPlane(State(explode = 1f, clip = clip)))
            assertEquals(0f, together.normal.y)
            // What the shader works out is the distance to the plane.
            val place = Point(3f, -5f, 8f)
            val v = together.vector
            assertEquals(together.distance(place), v[0] * place.x + v[1] * place.y + v[2] * place.z + v[3], 1e-4f)
        }
        // The two cuts run along the two lines, 69 degrees apart.
        assertEquals(0.358f, abs(plan.sections[0].dot(plan.sections[1])), 0.001f)
        assertNull(plan.clipPlane(State()))
        assertNull(plan.clipPlane(State(clip = Clip(ClipAxis.Section(9)))))
        assertEquals(-1f, Clip(ClipAxis.Height, Float.NaN).position)
        assertEquals(1f, Clip(ClipAxis.Height, 4f).position)
    }

    @Test fun aLevelCutTakesTheStationFromTheTop() {
        val left = (0..40).map { step ->
            codes(drawn(State(explode = 1f, clip = Clip(ClipAxis.Height, step / 20f - 1))).map { it.storey }).toSet()
        }
        assertTrue(setOf("B1", "B2", "B3") in left)
        assertTrue(setOf("B2", "B3") in left)
        assertTrue(setOf("B3") in left)
    }

    // endregion
    // region The order

    @Test fun opaqueComesFirstThenTheFurthestGlass() {
        for (explode in listOf(0f, 0.4f, 1f)) {
            val items = plan.drawOrder(pieces, State(explode = explode), above)
            assertEquals(pieces.size, items.size)
            val firstGlass = items.indexOfFirst { it.isTranslucent }
            assertTrue(items.take(firstGlass).all { pieces[it.piece].opacity == 1f })
            assertTrue(items.drop(firstGlass).all { it.isTranslucent && pieces[it.piece].opacity < 1f })
            // From above: the deepest storey first, and on each level the furthest first.
            for ((one, next) in items.drop(firstGlass).zipWithNext()) {
                val (a, b) = pieces[one.piece] to pieces[next.piece]
                val (levelA, levelB) = plan.storey(a.storey)!!.level to plan.storey(b.storey)!!.level
                assertTrue(levelA <= levelB)
                if (levelA == levelB) {
                    assertTrue((a.bounds.raised(one.lift).centre - above).length >= (b.bounds.raised(next.lift).centre - above).length)
                }
            }
        }
    }

    /**
     * Two panes on different storeys that meet on the screen: the one the line
     * of sight reaches last is drawn first, even where its middle is the
     * nearer of the two.
     */
    @Test fun glassMeetingOnTheScreenIsNeverDrawnFrontFirst() {
        val eye = Point(0f, 60f, 200f)
        val upper = Piece(StoreyID.B1, Part.WALL, Bounds(Point(-20f, -6f, -45f), Point(20f, -1f, -44f)), 0.2f)
        val lower = Piece(StoreyID.B2, Part.WALL, Bounds(Point(-20f, -12f, 80f), Point(20f, -8f, 81f)), 0.2f)
        assertTrue((lower.bounds.centre - eye).length < (upper.bounds.centre - eye).length)
        assertEquals(listOf(1, 0), plan.drawOrder(listOf(upper, lower), State(), eye).map { it.piece })
        // From under the station the storeys come the other way round.
        assertEquals(listOf(0, 1), plan.drawOrder(listOf(upper, lower), State(), Point(0f, -120f, 200f)).map { it.piece })
        // Between them, drawn apart, the nearest storey still comes last.
        assertEquals(listOf(0, 1), plan.drawOrder(listOf(lower, upper), State(explode = 1f), Point(0f, 10f, 200f)).map { it.piece })
    }

    @Test fun theOrderDoesNotHangOnTheOrderGiven() {
        val state = State(explode = 0.5f, clip = Clip(ClipAxis.Section(1), -0.2f))
        for (eye in listOf(above, Point(80f, 30f, -90f), Point(0f, -100f, 0f), Point(Float.NaN, 0f, 0f))) {
            val expected = drawn(state, eye)
            assertFalse(expected.isEmpty())
            for (shift in 1 until pieces.size) {
                val other = (pieces.drop(shift) + pieces.take(shift)).let { if (shift % 2 == 1) it.reversed() else it }
                assertEquals(expected, plan.drawOrder(other, state, eye).map { other[it.piece] })
            }
        }
        // An eye that is nowhere counts as far above.
        assertEquals(StoreyID.B3, drawn(State(), Point(Float.NaN, 0f, 0f)).first { it.isTranslucent }.storey)
    }

    @Test fun whatCannotBeSeenIsNotDrawn() {
        val bounds = Bounds(Point(0f, 0f, 0f), Point(1f, 1f, 1f))
        val odd = listOf(
            Piece(StoreyID.B1, Part.WALL, bounds, 0f), Piece(StoreyID.B1, Part.WALL, bounds, -2f),
            Piece(StoreyID("B9"), Part.SLAB, bounds), Piece(StoreyID.B1, Part.SLAB, bounds, Float.NaN),
        )
        val items = plan.drawOrder(odd, State(), above)
        assertEquals(listOf(3), items.map { it.piece })
        assertFalse(items[0].isTranslucent)
    }

    // endregion
    // region Walks

    @Test fun theWalksAreUnbrokenFromStoreyToStorey() {
        assertEquals(3, plan.routes.size)
        for (route in plan.routes) {
            assertEquals(Waypoint.Kind.PLATFORM, route.waypoints.last().kind)
            for ((from, to) in route.waypoints.zipWithNext()) {
                val step = to.point - from.point
                assertTrue(step.length > 0.1f)
                if (from.storey == to.storey) {
                    assertTrue("stays on its floor", abs(step.y) <= 1f)
                } else {
                    // Another storey is only reached by stairs or a lift, one way.
                    assertEquals(from.kind, to.kind)
                    assertTrue(from.kind == Waypoint.Kind.STAIRS || from.kind == Waypoint.Kind.LIFT)
                    if (from.kind == Waypoint.Kind.LIFT) assertEquals(0f, Point(step.x, 0f, step.z).length, 0.01f)
                }
            }
            for (waypoint in route.waypoints.filter { it.kind != Waypoint.Kind.EXIT }) {
                val storey = plan.storey(waypoint.storey)!!
                assertEquals(storey.floor, waypoint.point.y, 0.01f)
                assertTrue(waypoint.point.x in storey.bounds.minimum.x..storey.bounds.maximum.x)
            }
        }
    }

    @Test fun aWalkGoesFromTheGatesByTheStairsAndTheHallToThePlatforms() {
        val kinds = ArrayList<Waypoint.Kind>()
        for (waypoint in plan.routes[1].waypoints) if (kinds.lastOrNull() != waypoint.kind) kinds += waypoint.kind
        assertEquals(
            listOf("EXIT", "CONCOURSE", "GATE", "CONCOURSE", "STAIRS", "CONCOURSE", "STAIRS", "PLATFORM"),
            kinds.map { it.name },
        )
        assertEquals(listOf(null, 1, 10), plan.routes.map { it.exit })
        // Between them the walks reach both lines' platforms, and the step free one takes lifts alone.
        assertEquals(setOf(StoreyID.B1, StoreyID.B3), plan.routes.map { it.waypoints.last().storey }.toSet())
        assertEquals(StoreyID.B1, plan.routes[0].waypoints.first().storey)
        assertEquals(listOf(false, false, true), plan.routes.map { it.isStepFree })
    }

    @Test fun theWalksAreAsLongAsInTheModel() {
        val modelled = listOf(111f to 12.3f, 202f to 20.1f, 145f to 18f)
        for ((route, metres) in plan.routes.zip(modelled)) {
            assertEquals(metres.first, route.levelMetres, 1f)
            assertEquals(metres.second, route.climbMetres, 0.1f)
        }
        assertEquals(80f, plan.routes[0].levelWalkSeconds, 1f)
    }

    /** The two platforms have the same numbers: these are read from the Swift rules themselves. */
    @Test fun theNumbersAreThoseOfTheSwiftRules() {
        val swift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DStationCutaway.swift").readText()
        fun number(name: String): Double =
            Regex("""static let $name(?:: \w+)? = ([\d.]+)""").find(swift)!!.groupValues[1].toDouble()
        assertEquals(number("routeRunSeconds"), StationCutaway.ROUTE_RUN_SECONDS, 0.0)
        assertEquals(number("routeRestSeconds"), StationCutaway.ROUTE_REST_SECONDS, 0.0)
        assertEquals(number("explodeForRoute").toFloat(), State().togglingRoute(0).explode, 0f)

        val model = swift.substringAfter("public static let minquanWest")
        val storeys = Regex("""Cutaway\.Storey\(id: .+?\blift: (-?\d+)\)""").findAll(model).map { it.groupValues[1].toFloat() }.toList()
        assertEquals(storeys, plan.storeys.map { it.lift })

        val exits = Regex("""\((\d+), \.(hall|ground), (-?[\d.]+), (-?[\d.]+)\)""").findAll(model).map { found ->
            val (number, storey, x, z) = found.destructured
            listOf(number.toInt(), if (storey == "hall") "1F" else "GL", x.toFloat(), z.toFloat())
        }.toList()
        assertEquals(10, exits.size)
        assertEquals(exits, plan.labels(State()).map { it.label }.filter { it.kind is StationCutaway.Label.Kind.Exit }
            .sortedBy { it.text.toInt() }
            .map { listOf(it.text.toInt(), it.storey.code, it.point.x, it.point.z) })
    }

    @Test fun aWalkMovesWithItsStoreysAndItsLightRunsAlongIt() {
        for (index in plan.routes.indices) {
            var state = State(solo = StoreyID.B2, hiddenStoreys = setOf(StoreyID.B1)).togglingRoute(index)
            assertNull("a walk goes through several storeys", state.solo)
            assertTrue(state.hiddenStoreys.isEmpty())
            assertEquals(0.55f, state.explode)
            val line = plan.routeLine(state)!!
            assertEquals(plan.routes[index].waypoints.size, line.points.size)
            for ((point, waypoint) in line.points.zip(plan.routes[index].waypoints)) {
                assertEquals(waypoint.point.y + 1 + plan.lift(waypoint.storey, state), point.y, 1e-4f)
                assertEquals(waypoint.point.x, point.x)
            }
            // The light never jumps.
            val steps = 400
            var last = line.pointAt(0f)!!
            assertEquals(line.points[0], last)
            for (step in 1..steps) {
                val now = line.pointAt(step.toFloat() / steps)!!
                assertTrue((now - last).length <= line.length / steps + 0.01f)
                last = now
            }
            assertEquals(0f, (last - line.points.last()).length, 0.01f)
            state = state.togglingRoute(index)
            assertNull(state.route)
            assertNull(plan.routeLine(state))
        }
        // One already apart stays as the player has it.
        assertEquals(0.3f, State(explode = 0.3f).togglingRoute(0).explode)
        assertNull(plan.routeLine(State(route = 9)))
        assertNull(StationCutaway.Polyline(emptyList()).pointAt(0.5f))
    }

    @Test fun theLightRunsNineSecondsAndRests() {
        assertEquals(0f, StationCutaway.routeShare(0.0))
        assertEquals(0.5f, StationCutaway.routeShare(4.5), 1e-5f)
        assertEquals(1f, StationCutaway.routeShare(9.5))
        assertEquals(1f, StationCutaway.routeShare(10.19))
        assertEquals(0.5f, StationCutaway.routeShare(10.2 + 4.5), 1e-5f)
        assertEquals(0f, StationCutaway.routeShare(-3.0))
        assertEquals(0f, StationCutaway.routeShare(Double.NaN))
        // With reduced motion it stands at the walk's end.
        for (seconds in listOf(0.0, 4.5, 9.5, 30.0)) assertEquals(1f, StationCutaway.routeShare(seconds, reduceMotion = true))
    }

    // endregion
    // region Labels

    @Test fun theLabelsAreTheStoreysCodesAndTheTenExits() {
        fun texts(state: State) = plan.labels(state).map { it.label.text }
        assertEquals(listOf("GL", "1F", "B1", "B2", "B3", "1", "10", "2", "3", "4", "5", "6", "7", "8", "9"), texts(State()))
        // The exit a walk begins at keeps its place before all others.
        assertEquals("10", texts(State(route = 2)).first())
        assertEquals("1", texts(State(route = 1)).first())
        assertEquals("GL", texts(State(route = 0)).first())
    }

    @Test fun theLabelsGoWithTheirStoreysAndTheCut() {
        assertEquals(listOf("1F", "1", "2", "3", "4"), plan.labels(State(solo = StoreyID.HALL)).map { it.label.text })
        assertEquals(listOf("B3"), plan.labels(State(solo = StoreyID.B3)).map { it.label.text })
        for (placed in plan.labels(State(explode = 1f))) {
            assertEquals(placed.label.point.y + plan.storey(placed.label.storey)!!.lift, placed.point.y, 1e-4f)
        }
        val state = State(clip = Clip(ClipAxis.Section(1), 0.3f))
        val left = plan.labels(state)
        assertTrue(left.isNotEmpty() && left.size < plan.labels.size)
        assertTrue(left.all { plan.clipPlane(state)!!.keeps(it.point) })
    }

    // endregion
    // region What the Android view adds

    @Test fun theStoreysSettleWhereTheyGoAndAreThereAtOnceWithReducedMotion() {
        for ((from, to) in listOf(0f to 1f, 1f to 0f, 0.2f to 0.55f)) {
            assertEquals(from, StationCutaway.explodeAt(0.0, from, to, reduceMotion = false))
            assertEquals(to, StationCutaway.explodeAt(StationCutaway.EXPLODE_SECONDS, from, to, reduceMotion = false))
            assertEquals(to, StationCutaway.explodeAt(0.0, from, to, reduceMotion = true))
            var gone = 0f
            var stride = Float.POSITIVE_INFINITY
            for (step in 1..14) {
                val now = abs(StationCutaway.explodeAt(StationCutaway.EXPLODE_SECONDS * step / 14, from, to, reduceMotion = false) - from)
                assertTrue("on its way, slower and slower, never past", now > gone && now <= abs(to - from) + 1e-6f && now - gone < stride)
                stride = now - gone
                gone = now
            }
        }
        assertEquals(1f, StationCutaway.explodeAt(Double.NaN, 0f, 1f, reduceMotion = false))
    }

    @Test fun filamentIsToldTheSameOrder() {
        val state = State(explode = 0.5f, clip = Clip(ClipAxis.Section(0), -0.1f))
        val items = plan.drawOrder(pieces, state, above)
        val commands = cutawayDrawCommands(items)
        assertEquals(items.map { it.piece }, commands.sortedWith(compareBy({ it.priority }, { it.blendOrder })).map { it.piece })
        assertEquals(items.map { it.lift }, commands.map { it.lift })
        assertEquals(CutawayMaterial.entries.toSet(), commands.map { it.material }.toSet())
        for ((item, command) in items.zip(commands)) {
            assertEquals(item.isTranslucent, command.material == CutawayMaterial.GLASS || command.material == CutawayMaterial.GLASS_CUT)
            assertEquals(item.isCut, command.material == CutawayMaterial.OPAQUE_CUT || command.material == CutawayMaterial.GLASS_CUT)
        }
        assertTrue(CutawayPriority.OPAQUE < CutawayPriority.GLASS && CutawayPriority.GLASS < CutawayPriority.ROUTE)
        assertTrue(CutawayPriority.ROUTE <= 7)
    }

    @Test fun theCameraStaysWhereTheStationCanBeSeen() {
        val home = CutawayCamera()
        assertEquals(CutawayCamera.HOME_DISTANCE, (home.eye - home.target).length.toDouble(), 0.01)
        assertEquals(CutawayCamera.MAX_PITCH, home.turned(0.0, 500.0).pitchDeg, 0.0)
        assertEquals(CutawayCamera.MIN_PITCH, home.turned(0.0, -500.0).pitchDeg, 0.0)
        assertEquals(CutawayCamera.MIN_DISTANCE, home.zoomed(1e-9).distance, 0.0)
        assertEquals(CutawayCamera.MAX_DISTANCE, home.zoomed(1e9).distance, 0.0)
        for (bad in listOf(home.zoomed(0.0), home.zoomed(Double.NaN), home.turned(Double.NaN, 0.0), home.panned(Float.NaN, 0f))) {
            assertEquals(home, bad)
        }
    }

    @Test fun theStationGoesWithTheFinger() {
        fun seen(camera: CutawayCamera) = projectWorldPointToScreen(-30.0, 12.0, 50.0, camera.orbital(1000, 1000))!!
        for (yaw in listOf(0.0, 38.0, 170.0, -100.0)) {
            val camera = CutawayCamera(yawDeg = yaw, pitchDeg = 60.0)
            val before = seen(camera)
            val right = seen(camera.panned(0.1f, 0f))
            assertEquals(100f, right.x - before.x, 3f)
            assertEquals(0f, right.y - before.y, 3f)
            val down = seen(camera.panned(0f, 0.1f))
            assertEquals(0f, down.x - before.x, 3f)
            assertTrue(down.y - before.y > 60f)
        }
    }

    @Test fun theFirstViewHoldsTheWholeStationWithRoomForItsLabels() {
        // A phone's view over its controls, a phone on its side, a tablet.
        for ((width, height) in listOf(1080 to 1100, 1400 to 900, 1700 to 1500, 720 to 700)) {
            val camera = CutawayCamera().orbital(width, height)
            for (state in listOf(State(), State(explode = 0.55f), State(explode = 1f))) {
                for (placed in plan.labels(state)) {
                    val at = projectWorldPointToScreen(placed.point.x.toDouble(), placed.point.y.toDouble(), placed.point.z.toDouble(), camera)!!
                    assertTrue("${placed.label.text} at ${at.x}, ${at.y} of $width x $height", at.x in 0f..width.toFloat() && at.y in 0f..height.toFloat())
                }
            }
        }
    }

    @Test fun labelsThatWouldTouchGiveWayByTheirPlaceInTheList() {
        val camera = CutawayCamera().orbital(1080, 1100)
        for (state in listOf(State(), State(route = 2, explode = 0.55f), State(explode = 1f))) {
            val wanted = plan.labels(state)
            val placed = placeCutawayLabels(wanted, camera, 88f, 60f)
            assertEquals(wanted.first().label, placed.first().label)
            for ((index, one) in placed.withIndex()) for (other in placed.drop(index + 1)) {
                assertTrue(abs(one.x - other.x) >= 88f || abs(one.y - other.y) >= 60f)
            }
            // What is left out gave way to one before it.
            val kept = placed.map { it.label }
            for (out in wanted.map { it.label } - kept.toSet()) assertTrue(wanted.indexOfFirst { it.label == out } > 0)
            assertTrue(placed.all { it.x in 44f..(1080f - 44f) && it.y in 30f..(1100f - 30f) })
        }
    }

    @Test fun onlyTheDemonstrationStationHasACutaway() {
        assertTrue(hasStationCutaway("民權西路"))
        assertTrue(hasStationCutaway("民權西路站"))
        for (other in listOf("", "站", "台北車站", "中山國小")) assertFalse(other, hasStationCutaway(other))
    }

    // endregion
}
