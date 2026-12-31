package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ApproachLockingDirection.BACKWARD
import io.github.a91453.railwaygame.ApproachLockingDirection.FORWARD
import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * Decision 2139: [ApproachLockingEngine] against GameCore's
 * `Railway/ApproachLocking.swift`: the scenes of `ApproachLockingTests`,
 * `ApproachAheadTests`, `HomeSignalTests`, `LongLegClaimTests` and
 * `ShortRunsAtDayEdgesTests`, each asked at one moment of it; the constants
 * read from the Swift sources; and answers the compiled GameCore gave
 * ([ApproachLockingRecords]).
 *
 * ```
 *                                          ┌── Zb (4)
 *   P (1) ──e1 (leg)────────────────────── J (2) ──e2 (tail)── Z (3)
 *                                          └──e4── Y (5)
 * ```
 *
 * `e3` runs from Zb to J and `e4` on from J to Y, straight across J.
 */
class ApproachLockingEngineTest {
    private val engine = ApproachLockingEngine

    private fun swift(path: String) = StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$path").readText()

    // region Scenes

    private fun span(edge: Long, start: Long, end: Long) = ApproachLockingResource.Span(edge, start, end)

    private fun node(id: Long) = ApproachLockingResource.Node(id)

    private fun junction(leg: Long, tail: Long, fouling: Boolean = false): ApproachLockingNetwork {
        val nodes = listOf(
            ApproachLockingNode(1, listOf(ApproachLockingNodeEnd(1, emptyList()))),
            ApproachLockingNode(
                2,
                listOf(
                    ApproachLockingNodeEnd(1, listOf(2)),
                    ApproachLockingNodeEnd(2, listOf(1)),
                    ApproachLockingNodeEnd(3, listOf(4)),
                    ApproachLockingNodeEnd(4, listOf(3)),
                ),
            ),
            ApproachLockingNode(3, listOf(ApproachLockingNodeEnd(2, emptyList()))),
            ApproachLockingNode(4, listOf(ApproachLockingNodeEnd(3, emptyList()))),
            ApproachLockingNode(5, listOf(ApproachLockingNodeEnd(4, emptyList()))),
        )
        val edges = listOf(
            ApproachLockingEdge(1, 1, 2, leg, listOf(2_048, 10_240)),
            ApproachLockingEdge(2, 2, 3, tail, listOf(tail - 10_240, tail - 2_048)),
            ApproachLockingEdge(3, 4, 2, 64_131, listOf(2_048, 10_240)),
            ApproachLockingEdge(4, 2, 5, 64_131, listOf(53_891, 62_083)),
        )
        val network = ApproachLockingNetwork(nodes, edges)
        if (!fouling) return network
        // The last two spans of e1 before J lie too close to e4's first.
        val near = network.spans(1).takeLast(2).toSet()
        return network.copy(foulingSpans = near.associateWith { setOf(network.spans(4).first()) } + (network.spans(4).first() to near))
    }

    private fun minutes(vararg minutes: Long) = minutes.map { ApproachLockingRunTime(it * 60, it * 60) }

    /** Train 1's line from P to Z; Z is not a depot. */
    private fun world(
        network: ApproachLockingNetwork,
        blocks: Boolean,
        line: ApproachLockingLine = ApproachLockingLine(listOf(1, 2), listOf(1), listOf(ApproachLockingRun(0, 1, minutes(600, 620)))),
        depotAtZ: Boolean = false,
    ) = ApproachLockingWorld(network, listOf(line), mapOf(1L to false, 2L to depotAtZ), isTrafficControlEnabled = true, blockSections = blocks)

    /** Train 1 on e1, on its way to Z. */
    private fun train(offset: Long) = ApproachLockingTrain(
        id = 1,
        length = 1_024,
        position = ApproachLockingPosition(ApproachLockingTraversal(1, FORWARD), offset),
        edges = listOf(2),
        timetable = listOf(ApproachLockingStop(1, 36_000), ApproachLockingStop(2, 37_200)),
        travellingTo = ApproachLockingCall(1),
    )

    /** Its route on to where it stops at Z, 2,048 short of the track's end. */
    private fun ApproachLockingWorld.route(train: ApproachLockingTrain): ApproachLockingEnvelopes {
        val (head, offset) = train.position!!
        return engine.envelopes(
            network,
            train,
            listOf(
                ApproachLockingStretch(head, offset, network.edge(1)!!.length),
                ApproachLockingStretch(ApproachLockingTraversal(2, FORWARD), 0, network.edge(2)!!.length - 2_048),
            ),
        )
    }

    private class Traffic(
        val holder: Long?,
        val single: Boolean = false,
        val follow: (Long) -> ApproachLockingTrain? = { null },
    ) : ApproachLockingTraffic {
        val asked = mutableListOf<ApproachLockingCover>()
        var limit: Long? = null

        override fun holder(cover: ApproachLockingCover, except: Long): Long? = holder.also { asked += cover }

        override fun runsOnSingleTrack(candidate: ApproachLockingTrain, stretches: List<ApproachLockingStretch>) = single

        override fun following(
            candidate: ApproachLockingTrain,
            route: ApproachLockingCover,
            limit: Long,
            envelopes: ApproachLockingEnvelopes,
            advancingBehindStanding: Boolean,
        ): ApproachLockingTrain? {
            this.limit = limit
            return follow(limit)
        }
    }

    // endregion

    // region The Swift source

    @Test
    fun constantsAreThoseOfTheSwiftSources() {
        fun number(file: String, name: String): Long =
            Regex("""static let $name: Int64 = ([\d_]+)\n""").find(swift(file))!!.groupValues[1].replace("_", "").toLong()
        val source = "ApproachLocking.swift"
        assertEquals(number(source, "approachReach"), ApproachLockingEngine.APPROACH_REACH)
        assertEquals(number(source, "approachHold"), ApproachLockingEngine.APPROACH_HOLD)
        assertEquals(number(source, "homeReach"), ApproachLockingEngine.HOME_REACH)
        assertEquals(number(source, "shortestHomeLeg"), ApproachLockingEngine.SHORTEST_HOME_LEG)
        assertEquals(number(source, "throatReach"), ApproachLockingEngine.THROAT_REACH)
        assertEquals(number("BlockSections.swift", "blockLength"), ApproachLockingEngine.BLOCK_LENGTH)
        assertEquals(number("RailwayNetwork.swift", "junctionZone"), ApproachLockingNetwork.JUNCTION_ZONE)
        assertEquals(number("RailwayNetwork.swift", "spanLength"), ApproachLockingNetwork.SPAN_LENGTH)
        assertTrue(swift(source).contains("static let approachAhead: Int64 = approachReach\n"))
        assertTrue(swift(source).contains("static let approachRefill: Int64 = approachAhead / 2\n"))
        assertTrue(swift(source).contains("static let setOffReach: Int64 = 2 * approachAhead\n"))
        assertEquals(896_000L, ApproachLockingEngine.APPROACH_AHEAD)
        assertEquals(448_000L, ApproachLockingEngine.APPROACH_REFILL)
        assertEquals(1_792_000L, ApproachLockingEngine.SET_OFF_REACH)
        assertTrue(swift("DispatchTier.swift").contains("static let singleStretch: Int64 = 3_000 * WorldCoordinate.unitsPerMetre\n"))
        assertEquals(3_000L * 64L, ApproachLockingEngine.SINGLE_STRETCH)
    }

    /**
     * The Swift file as it was ported, without its comments and white space.
     * When this is red: bring the change over to `ApproachLockingEngine.kt`
     * first, then put the new value here.
     */
    @Test
    fun theSwiftFileIsTheOnePorted() {
        val code = swift("ApproachLocking.swift").replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
        val lock = MessageDigest.getInstance("SHA-256").digest(code.encodeToByteArray()).joinToString("") { "%02x".format(it) }
        assertEquals("fb0bb75a1ba0e214ad79c287b3811fc1d770291e9c37576fce00c4697b0ae215", lock)
    }

    @Test
    fun theEngineIsWholeNumbersAndPlainKotlin() {
        val code = StringsAndWiringTestSources.source("ApproachLockingEngine.kt")
            .replace(Regex("(?s)/\\*.*?\\*/"), " ").replace(Regex("//.*"), " ")
        assertTrue(code.contains("object ApproachLockingEngine"))
        assertEquals(emptyList<String>(), Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""").findAll(code).map { it.value }.toList())
        assertEquals(listOf("kotlin.math.max", "kotlin.math.min"), Regex("""\nimport (\S+)""").findAll(code).map { it.groupValues[1] }.toList())
    }

    // endregion

    // region The approach (decisions 294 and 1125)

    /** `ApproachLockingTests`: 30 km to J, 1 km on to Z. */
    @Test
    fun farOffItHoldsOnlyItsReachAhead() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        val train = train(10_240)
        val route = world.route(train)
        assertEquals(1_971_712L, route.length)
        // The block boundary 17 blocks from P: 4 km or more short of Z.
        val end = 17L * 96_000L - 10_240L
        assertEquals(end, engine.approachEnd(world, train, route))
        assertTrue(end <= route.length - ApproachLockingEngine.APPROACH_HOLD)
        // The one 9 blocks from P: within 14 km of its head.
        assertEquals(9L * 96_000L - 10_240L, engine.approachLimit(world, train, route))
        // No train in the way of the one crossing at J.
        val held = engine.authorityEnvelope(world.network, route, engine.approachLimit(world, train, route)!!)
        assertFalse(node(2) in held)
        assertTrue(node(2) in engine.authorityEnvelope(world.network, route, route.length))
    }

    @Test
    fun aLongLegsTrainTakesMoreOnlyOnceItHoldsLessThanHalf() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        val train = train(10_240)
        val route = world.route(train)
        val limit = 853_760L
        assertEquals(limit, engine.approachLimit(world, train, held = 447_999, route))
        assertEquals(448_000L, engine.approachLimit(world, train, held = 448_000, route))
        assertEquals(limit - 1, engine.approachLimit(world, train, held = limit - 1, route))
        assertEquals(limit, engine.approachLimit(world, train, held = limit, route))
        assertEquals(limit, engine.approachLimit(world, train, held = 1_500_000, route))
    }

    @Test
    fun nearItsStopItTakesTheRest() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        // 896,000 to go is near, one more is not.
        val near = train(1_920_000 + 61_952 - 896_000)
        assertEquals(896_000L, world.route(near).length)
        assertNull(engine.approachLimit(world, near, world.route(near)))
        assertNull(engine.approachEnd(world, near, world.route(near)))
        val far = train(1_920_000 + 61_952 - 896_000 - 1)
        assertNotNull(engine.approachLimit(world, far, world.route(far)))
    }

    @Test
    fun nothingChangesForAnyOtherTrain() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        val train = train(10_240)
        val route = world.route(train)
        val off = world.copy(isTrafficControlEnabled = false)
        val headway = world.copy(lines = world.lines.map { it.copy(runs = emptyList()) })
        val waiting = train.copy(travellingTo = null)
        for ((asked, of) in listOf(off to train, headway to train, world to waiting, world.copy(lines = emptyList()) to train)) {
            assertNull(engine.approachLimit(asked, of, route))
            assertNull(engine.approachLimit(asked, of, held = 500_000, route))
            assertNull(engine.approachEnd(asked, of, route))
        }
    }

    // endregion

    // region The home signal (decisions 849, 890, 1129 and 1249)

    /** `HomeSignalTests`: 9 km to J, 500 m on to Z. */
    @Test
    fun itStopsShortOfTheThroatWhileFarFromIt() {
        for (blocks in listOf(false, true)) {
            val world = world(junction(576_000, 32_000), blocks)
            val far = train(10_240)
            val limit = 576_000L - 10_240L - 1_024L
            assertEquals(limit, engine.homeLimit(world, far, world.route(far)))
            assertEquals(limit, engine.approachLimit(world, far, world.route(far)))
            // A kilometre from the signal it takes the rest.
            val signal = 576_000L - 1_024L
            assertEquals(64_001L, engine.homeLimit(world, train(signal - 64_001), world.route(train(signal - 64_001))))
            assertNull(engine.homeLimit(world, train(signal - 64_000), world.route(train(signal - 64_000))))
        }
    }

    @Test
    fun aTrackLyingTooCloseMovesTheThroatBack() {
        val world = world(junction(576_000, 32_000, fouling = true), blocks = false)
        val train = train(10_240)
        // One unit short of the first of e1's spans that foul e4's.
        assertEquals(576_000L - 2_047L - 10_240L - 1L, engine.homeLimit(world, train, world.route(train)))
        assertEquals(576_000L - 2_047L, world.network.spans(1).takeLast(2).first().start)
    }

    /** `HomeSignalTests.testTheReachIsAThirdOfTheLegAndAKilometreAtMost`. */
    @Test
    fun theReachIsAThirdOfTheLegAndAKilometreAtMost() {
        assertEquals(64_000L, engine.homeReach(576_000))
        assertEquals(64_000L, engine.homeReach(192_000))
        assertEquals(22_933L, engine.homeReach(68_800))
    }

    @Test
    fun onAShortLegWithoutBlocksTheReachShrinksWithIt() {
        // 940 m to J: the signal is 59,136 from P, a third of it 19,712.
        val world = world(junction(60_160, 32_000), blocks = false)
        assertEquals(19_713L, engine.homeLimit(world, train(59_136 - 19_713), world.route(train(59_136 - 19_713))))
        assertNull(engine.homeLimit(world, train(59_136 - 19_712), world.route(train(59_136 - 19_712))))
        // 750 m or less: no home signal at all.
        for ((leg, has) in listOf(49_024L to false, 49_025L to true)) {
            val short = world(junction(leg, 32_000), blocks = false)
            assertEquals(has, engine.homeLimit(short, train(10_240), short.route(train(10_240))) != null)
        }
        // With block sections the kilometre stays, so this leg has none.
        assertNull(engine.homeLimit(world.copy(blockSections = true), train(10_240), world.route(train(10_240))))
    }

    @Test
    fun onlyAServiceEndingOrTurningBackThereHasAHomeSignal() {
        val world = world(junction(576_000, 32_000), blocks = false)
        val train = train(10_240)
        val route = world.route(train)
        val goesOn = train.copy(timetable = train.timetable + ApproachLockingStop(1, 39_000))
        assertNull(engine.homeLimit(world, goesOn, route))
        val turns = goesOn.copy(timetable = goesOn.timetable.mapIndexed { index, stop -> stop.copy(reverses = index == 1) })
        assertNotNull(engine.homeLimit(world, turns, route))
        // Its timetable repeats: it goes on to the first stop again.
        assertNull(engine.homeLimit(world, train.copy(timetablePeriod = 7_200), route))
    }

    @Test
    fun aLineWithExpressesOrShortRunsInTheDayHasNoHomeSignal() {
        val network = junction(576_000, 32_000)
        val train = train(10_240)
        fun limit(vararg runs: ApproachLockingRun): Long? {
            val world = world(network, blocks = false, ApproachLockingLine(listOf(1, 3, 2), listOf(1), runs.toList()))
            return engine.homeLimit(world, train, world.route(train))
        }
        val whole = ApproachLockingRun(0, 2, minutes(600, 605, 610))
        assertNotNull(limit(whole))
        assertNull(limit(whole, ApproachLockingRun(0, 2, minutes(620, 630), passes = listOf(1))))
        // Decision 890: out of the middle before the first whole run, but not after it.
        assertNotNull(limit(whole, ApproachLockingRun(1, 2, minutes(590, 595))))
        assertNull(limit(whole, ApproachLockingRun(1, 2, minutes(606, 611))))
    }

    /** Decision 1249: with block sections an empty run to a station, never one to a depot, has one too. */
    @Test
    fun anEmptyRunStopsAtTheHomeSignalOfAStationOnlyWithBlocks() {
        val train = train(10_240).copy(isDeadheading = true)
        fun limit(blocks: Boolean, depot: Boolean): Long? {
            val world = world(junction(576_000, 32_000), blocks, depotAtZ = depot)
            return engine.homeLimit(world, train, world.route(train))
        }
        assertEquals(564_736L, limit(blocks = true, depot = false))
        assertNull(limit(blocks = true, depot = true))
        assertNull(limit(blocks = false, depot = false))
    }

    /** With block sections a leg that started beyond 14 km uses decision 294's hold, and near its stop takes all. */
    @Test
    fun aLegThatStartedFarOffHasNoHomeSignalWithBlocks() {
        val train = train(1_500_000)
        for ((leg, blocks, has) in listOf(Triple(1_920_000L, true, false), Triple(1_920_000L, false, true))) {
            val world = world(junction(leg, 32_000), blocks)
            assertTrue(world.route(train).length < ApproachLockingEngine.APPROACH_REACH)
            assertEquals(has, engine.homeLimit(world, train, world.route(train)) != null)
        }
    }

    /**
     * As Swift counts it: on an edge travelled backward, what is left of the
     * edge counts as come along, so a leg of 9 km counts as one begun beyond
     * 14 km and has no home signal with block sections.
     */
    @Test
    fun onAnEdgeTravelledBackwardTheWayLeftCountsAsComeAlong() {
        val there = junction(576_000, 32_000)
        val network = there.copy(edges = there.edges.map { if (it.id == 1L) it.copy(from = 2, to = 1) else it })
        val forward = train(10_240)
        val backward = forward.copy(position = ApproachLockingPosition(ApproachLockingTraversal(1, BACKWARD), 10_240))
        for ((blocks, expected) in listOf(false to 564_736L, true to null)) {
            assertEquals(564_736L, world(there, blocks).let { engine.homeLimit(it, forward, it.route(forward)) })
            assertEquals(expected, world(network, blocks).let { engine.homeLimit(it, backward, it.route(backward)) })
        }
    }

    // endregion

    // region Short runs at the day's edges (`ShortRunsAtDayEdgesTests`)

    private fun run(from: Int, to: Int, at: Long): ApproachLockingRun {
        val legs = kotlin.math.abs(to - from)
        return ApproachLockingRun(from, to, minutes(*LongArray(legs + 1) { at + 2 * it }))
    }

    private fun atDayEdges(vararg extra: ApproachLockingRun): Boolean {
        val whole = listOf(run(0, 3, 360), run(0, 3, 390), run(3, 0, 370), run(3, 0, 400))
        return ApproachLockingLine(listOf(1, 2, 3, 4), emptyList(), whole + extra).shortRunsOnlyAtDayEdges
    }

    @Test
    fun shortRunsAtTheDaysEdges() {
        assertTrue("whole runs only", atDayEdges())
        assertTrue("in the morning out of a station between", atDayEdges(run(2, 3, 350), run(1, 0, 355)))
        assertTrue("at night into a station between", atDayEdges(run(0, 1, 400)))
        assertFalse("out of one in the day", atDayEdges(run(2, 3, 370)))
        assertFalse("into one in the day", atDayEdges(run(0, 1, 370)))
        assertFalse("round a ring", atDayEdges(run(2, 3, 350).copy(goesRound = true)))
        assertFalse("nowhere", atDayEdges(ApproachLockingRun(1, 1, minutes(300))))
        assertFalse("without times", atDayEdges(ApproachLockingRun(2, 3, emptyList())))
        val upOnly = ApproachLockingLine(listOf(1, 2, 3, 4), emptyList(), listOf(run(0, 3, 360), run(2, 0, 350)))
        assertFalse("no whole run its way", upOnly.shortRunsOnlyAtDayEdges)
        assertFalse("two stops", ApproachLockingLine(listOf(1, 2), emptyList(), listOf(run(0, 1, 360))).shortRunsOnlyAtDayEdges)
    }

    // endregion

    // region Long legs without block sections (decisions 1822 and 1911)

    /** A second track from P to J, so that neither is single. */
    private fun doubled(network: ApproachLockingNetwork) =
        network.copy(edges = network.edges + ApproachLockingEdge(9, 2, 1, network.edge(1)!!.length))

    @Test
    fun aFollowerFarOffClaimsOnlyItsReachOverDoubleTrack() {
        val line = ApproachLockingLine(listOf(1, 2), listOf(1), listOf(ApproachLockingRun(0, 1, minutes(604, 628))), isHighSpeed = true)
        val world = world(doubled(junction(1_920_000, 64_000)), blocks = false, line)
        val train = train(10_240)
        val route = world.route(train)
        val limit = 853_760L
        assertEquals(limit, engine.longLegLimit(world, train, route))
        assertEquals(limit, engine.approachLimit(world, train, route))
        assertEquals(limit, engine.claimLimit(world, train, ApproachLockingAuthority(300_000, route)))
        assertEquals("what it holds already", 1_000_000L, engine.claimLimit(world, train, ApproachLockingAuthority(1_000_000, route)))
        assertTrue(engine.holdsToItsApproach(world, train, ApproachLockingAuthority(300_000, route)))
        assertFalse("holding all its route", engine.holdsToItsApproach(world, train, null))

        fun of(changed: ApproachLockingLine) = engine.longLegLimit(world.copy(lines = listOf(changed)), train, route)
        assertNull("neither high-speed nor spread out", of(line.copy(isHighSpeed = false)))
        assertEquals("spread out", limit, of(line.copy(isHighSpeed = false, isSpreadOut = true, singleHops = listOf(false))))
        assertNull("single between two stops", of(line.copy(isHighSpeed = false, isSpreadOut = true, singleHops = listOf(false, true))))
        assertNull("with block sections", engine.longLegLimit(world.copy(blockSections = true), train, route))
    }

    @Test
    fun overSingleTrackItClaimsAllItsWay() {
        val line = ApproachLockingLine(listOf(1, 2), listOf(1), listOf(ApproachLockingRun(0, 1, minutes(604, 628))), isHighSpeed = true)
        val world = world(junction(1_920_000, 64_000), blocks = false, line)
        val train = train(10_240)
        val authority = ApproachLockingAuthority(300_000, world.route(train))
        assertTrue(engine.singleTrackAhead(world.network, authority.envelopes))
        assertNotNull(engine.longLegLimit(world, train, authority.envelopes))
        assertNull(engine.claimLimit(world, train, authority))
        assertNull(engine.claimCover(world, train, authority))
        assertFalse(engine.holdsToItsApproach(world, train, authority))
        // At its home signal it holds to its approach all the same.
        val atSignal = authority.copy(left = 1_920_000L - 1_024L - 10_240L)
        assertTrue(engine.holdsToItsApproach(world, train, atSignal))
        assertNotNull(engine.claimCover(world, train, atSignal))
    }

    @Test
    fun singleTrackIsTheOnlyWayBetweenItsEnds() {
        val network = junction(576_000, 32_000)
        assertEquals(setOf(1L, 2L, 3L, 4L), network.singleTrack)
        assertEquals(setOf(2L, 3L, 4L), doubled(network).singleTrack)
        val short = junction(100_000, 91_999 + 2_048)
        val world = world(short, blocks = false)
        assertFalse("one short of 3 km", engine.singleTrackAhead(short, world.route(train(0))))
        val longer = junction(100_000, 92_000 + 2_048)
        assertTrue("3 km", engine.singleTrackAhead(longer, world(longer, blocks = false).route(train(0))))
    }

    // endregion

    // region What it claims (decisions 849, 1071, 1145 and 1156)

    @Test
    fun atItsHomeSignalItClaimsItsBerthButNotTheThroat() {
        val world = world(junction(576_000, 32_000), blocks = false)
        val train = train(10_240)
        val route = world.route(train)
        val cover = engine.claimCover(world, train, ApproachLockingAuthority(564_736, route))!!
        assertFalse("the throat", node(2) in cover)
        assertTrue("its berth", world.network.spans(2).first { it.end == 29_952L } in cover)
        assertTrue("its way there", world.network.spans(1).first { it.start >= 100_000L } in cover)
        assertFalse("between the two", world.network.spans(2).first() in cover)
        assertEquals(cover.resources, cover.resources.filter { it in cover }.toSet())
        assertNull("holding less", engine.claimCover(world, train, ApproachLockingAuthority(564_735, route)))
    }

    @Test
    fun anEmptyTrainFarFromItsDepotLeavesTheThroatFree() {
        val train = train(10_240).copy(isDeadheading = true)
        val world = world(junction(576_000, 32_000), blocks = false, depotAtZ = true)
        val authority = ApproachLockingAuthority(100_000, world.route(train))
        assertFalse(node(2) in engine.claimCover(world, train, authority)!!)
        assertFalse(engine.runsPassStations(world, train))
        // A kilometre from it, it claims all its way.
        val near = train(574_976 - 64_000).copy(isDeadheading = true)
        assertNull(engine.claimCover(world, near, ApproachLockingAuthority(1_000, world.route(near))))
        // So it does wherever it is on a line with runs that pass stations.
        val passing = world.copy(lines = world.lines.map { it.copy(runs = it.runs.map { run -> run.copy(passes = listOf(1)) }) })
        assertTrue(engine.runsPassStations(passing, train))
        assertNull(engine.claimCover(passing, train, authority))
        assertNull("no depot", engine.claimCover(world.copy(stations = mapOf(2L to false)), train, authority))
    }

    // endregion

    // region Setting off (decisions 1125, 1674 and 1911)

    @Test
    fun withItsWayFreeItTakesOnlyItsReach() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        val train = train(10_240)
        val route = world.route(train)
        val traffic = Traffic(holder = null)
        val result = engine.reservingApproach(world, train, route, limit = 1_621_760, taking = 853_760, following = true, traffic)
        val reservation = (result as ApproachLockingReserving.Granted).train.reservation
        assertEquals(engine.authorityEnvelope(world.network, route, 853_760).sorted(), reservation)
        // Asked as far as the approach's end, which lies at 1,632,000 on e1.
        val asked = traffic.asked.single()
        assertTrue(world.network.spans(1).last { it.end <= 1_632_000L } in asked)
        assertFalse(world.network.spans(1).last { it.start < 1_700_000L } in asked)
        // Taking all it asks for, it holds just that.
        val whole = engine.reservingApproach(world, train, route, limit = 853_760, taking = 853_760, following = true, traffic)
        assertEquals(reservation, (whole as ApproachLockingReserving.Granted).train.reservation)
    }

    @Test
    fun behindOthersItFollowsButNeverOverSingleTrack() {
        val world = world(junction(1_920_000, 64_000), blocks = true)
        val train = train(10_240)
        val route = world.route(train)
        val behind = train.copy(reservation = listOf(node(1)))
        fun ask(traffic: Traffic, following: Boolean = true, standing: Boolean = false) =
            engine.reservingApproach(world, train, route, 1_621_760, 853_760, following, traffic, advancingBehindStanding = standing)
        val held = ApproachLockingReserving.Held(7)
        assertEquals(held, ask(Traffic(7, follow = { behind }), following = false))
        assertEquals(held, ask(Traffic(7, single = true, follow = { behind })))
        assertEquals(held, ask(Traffic(7)))
        val follows = Traffic(7, follow = { behind })
        assertEquals(ApproachLockingReserving.Granted(behind), ask(follows))
        assertEquals(1_621_760L, follows.limit)
        // Behind a standing train no farther than it takes.
        ask(follows, standing = true)
        assertEquals(853_760L, follows.limit)
    }

    @Test
    fun aSpreadOutLinesTrainNeedsItsWayFreeForTwentyEightKilometres() {
        val spread = ApproachLockingLine(
            listOf(1, 2),
            listOf(1),
            listOf(ApproachLockingRun(0, 1, minutes(600, 660))),
            isSpreadOut = true,
            singleHops = listOf(false),
        )
        val train = train(10_240)
        fun reach(network: ApproachLockingNetwork, line: ApproachLockingLine): Long {
            val world = world(network, blocks = true, line)
            val traffic = Traffic(7)
            engine.reservingApproach(world, train, world.route(train), 4_000_000, 853_760, following = true, traffic)
            return traffic.limit!!
        }
        val single = junction(4_800_000, 64_000)
        // 1,802,240 from P is 18 blocks and a bit.
        assertEquals(18L * 96_000L - 10_240L, reach(doubled(single), spread))
        assertEquals("single track ahead", 4_000_000L, reach(single, spread))
        assertEquals("trains close together", 4_000_000L, reach(doubled(single), spread.copy(isSpreadOut = false)))
    }

    // endregion

    // region Blocks and stretches

    @Test
    fun blocksAreCountedFromTheEdgesOwnStart() {
        val network = junction(1_000_000, 32_000)
        fun route(direction: ApproachLockingDirection, from: Long) = ApproachLockingEnvelopes(
            listOf(ApproachLockingStretch(ApproachLockingTraversal(1, direction), from, 1_000_000)),
            emptySet(),
        )
        assertEquals(95_000L, engine.blockBoundary(network, route(FORWARD, 1_000), 95_000))
        assertEquals(0L, engine.blockBoundary(network, route(FORWARD, 1_000), 94_999))
        // Going back, the first is 1,000,000 - 10 × 96,000 from J.
        assertEquals(39_000L, engine.blockBoundary(network, route(BACKWARD, 1_000), 134_999))
        assertEquals(135_000L, engine.blockBoundary(network, route(BACKWARD, 1_000), 135_000))
        // Never at J itself, where more than two edges end; at P, where one does.
        assertEquals(10L * 96_000L, engine.blockBoundary(network, route(FORWARD, 0), 2_000_000))
        assertEquals(1_000_000L, engine.blockBoundary(network, route(BACKWARD, 0), 2_000_000))
        assertEquals(0L, engine.blockBoundary(network, route(FORWARD, 0), 0))
        assertEquals(0L, engine.blockBoundary(network, ApproachLockingEnvelopes(emptyList(), emptySet()), 500_000))
        // Nor where a train standing there would foul another track.
        val span = network.spans(1).last { it.start <= 960_000L }
        val fouled = network.copy(foulingSpans = mapOf(span to setOf(span(4, 0, 1_017))))
        assertEquals(9L * 96_000L, engine.blockBoundary(fouled, route(FORWARD, 0), 2_000_000))
    }

    @Test
    fun spansAreEqualPartsCutAtThePlatforms() {
        val network = junction(576_000, 32_000)
        val spans = network.spans(2)
        assertEquals(listOf(span(2, 0, 1_000), span(2, 1_000, 2_000)), spans.take(2))
        assertTrue(spans.zipWithNext().all { (a, b) -> a.end == b.start } && spans.last().end == 32_000L)
        assertTrue(spans.any { it.start == 21_760L } && spans.any { it.end == 29_952L })
        assertEquals(emptyList<ApproachLockingResource.Span>(), network.spans(99))
    }

    @Test
    fun aBodyReachesBackAlongItsTrail() {
        val network = junction(576_000, 32_000)
        val over = train(0).copy(length = 5_000, position = ApproachLockingPosition(ApproachLockingTraversal(2, FORWARD), 2_000), trailEdges = listOf(1))
        assertEquals(
            listOf(
                ApproachLockingStretch(ApproachLockingTraversal(2, FORWARD), 0, 2_000),
                ApproachLockingStretch(ApproachLockingTraversal(1, FORWARD), 573_000, 576_000),
            ),
            engine.bodyStretches(network, over),
        )
        // A trail that does not lead back from there counts for nothing.
        assertEquals(1, engine.bodyStretches(network, over.copy(trailEdges = listOf(1, 2))).size)
        assertEquals(emptyList<ApproachLockingStretch>(), engine.bodyStretches(network, over.copy(position = null)))
        // It covers J, and to 1 km on more of e2.
        val stretches = listOf(ApproachLockingStretch(ApproachLockingTraversal(2, FORWARD), 2_000, 29_952))
        val route = engine.envelopes(network, over, stretches)
        assertTrue(node(2) in route.base)
        assertEquals(12_000L, engine.approachStretches(network, over, route, 10_000).last().to)
        assertEquals("no farther than the route", 29_952L, engine.approachStretches(network, over, route, 90_000).last().to)
        assertEquals("the first stretch always", 2_000L, engine.approachStretches(network, over, route, -5).last().to)
    }

    @Test
    fun resourcesAreOrderedNodesFirst() {
        val sorted = listOf(node(2), node(10), span(1, 0, 5), span(1, 5, 9), span(2, 0, 1))
        assertEquals(sorted, sorted.reversed().sorted())
    }

    @Test
    fun aRouteTooLongSaturatesAndASumTooLargeThrows() {
        val huge = ApproachLockingStretch(ApproachLockingTraversal(1, FORWARD), 0, Long.MAX_VALUE - 5)
        val route = ApproachLockingEnvelopes(listOf(huge, huge), emptySet())
        assertEquals(Long.MAX_VALUE, route.length)
        val world = world(junction(1_920_000, 64_000), blocks = true)
        assertNull(engine.approachLimit(world, train(10_240), route))
        assertNull(engine.approachEnd(world, train(10_240), route))
        assertNull(engine.longLegLimit(world.copy(blockSections = false), train(10_240), route))
        val overflowing = ApproachLockingEnvelopes(listOf(huge.copy(to = 10), huge), emptySet())
        assertThrows(ArithmeticException::class.java) { engine.singleTrackAhead(world.network, overflowing) }
    }

    @Test
    fun aRepeatingTimetableEndsWhereItsTimesNoLongerFit() {
        val train = train(0).copy(timetablePeriod = 86_400)
        val last = (Long.MAX_VALUE - 37_200L) / 86_400L
        assertEquals(ApproachLockingCall(1, 3), train.callAfter(ApproachLockingCall(0, 3)))
        assertEquals(ApproachLockingCall(0, last), train.callAfter(ApproachLockingCall(1, last - 1)))
        assertNull(train.callAfter(ApproachLockingCall(1, last)))
        assertNull(train.copy(timetablePeriod = null).callAfter(ApproachLockingCall(1)))
    }

    // endregion

    /** The answers of the compiled GameCore (Swift 6.4.3), at moments of its own tests' scenes. */
    @Test
    fun theAnswersAreGameCores() {
        val records = ApproachLockingRecords()
        RECORDS.trim().lineSequence().forEach(records::read)
        assertEquals(emptyList<String>(), records.differences)
        assertEquals(RECORD_COUNTS, "${records.worlds} worlds, ${records.trains} trains, ${records.departures} departures")
    }

    private companion object {
        const val RECORD_COUNTS = "7 worlds, 17 trains, 34 departures"

        val RECORDS = """
W 1 0
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 1 2 1920000 2048,10240
E 2 2 3 640000 629760,637952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 4:0:1017 1:1918976:1920000
F 1:1918976:1920000 4:0:1017,4:1017:2035
F 3:60059:61077 2:3072:4096,2:2048:3072
F 2:3072:4096 3:60059:61077
F 4:2035:3053 1:1916928:1917952,1:1917952:1918976
F 4:1017:2035 1:1917952:1918976,1:1918976:1920000
F 2:2048:3072 3:60059:61077,3:61077:62095
F 1:1917952:1918976 4:2035:3053,4:1017:2035
F 1:1915904:1916928 4:3053:4071
F 3:62095:63113 2:0:1024,2:1024:2048
F 2:0:1024 3:63113:64131,3:62095:63113
F 2:1024:2048 3:61077:62095,3:62095:63113
F 3:61077:62095 2:1024:2048,2:2048:3072
F 3:63113:64131 2:0:1024
F 4:3053:4071 1:1916928:1917952,1:1915904:1916928
F 1:1916928:1917952 4:2035:3053,4:3053:4071
S 1 0
S 2 0
S 3 0
S 4 0
L 3,1 1 0 1 0 0
R 1 0 0 - 41280:41310,41400:41430 1
R 0 1 0 1 21420:21450,21540:21570 1
R 0 1 0 - 43500:43530,43620:43650 1
R 1 0 0 - 42180:42210,42300:42330 1
R 0 1 0 - 46680:46710,46800:46830 1
L 3,3,4,1 2 0 1 0,0,0 1
R 3 0 0 - 21120:21150,21240:21270,21360:21390,21480:21510 1
R 0 3 0 - 59280:59310,59400:59430,59520:59550,59640:59670 1
G 1,2,3,4
T 1 1024 1+ 1196428 - 1,2 1 1:36000:0,2:37680:0 ~ 0:0 0 1+/1196428/1920000,2+/0/640000
A 1363572 ~ 819572 ~ 819572 ~ 819572 ~ ~ 1 0 1 ~ 101409 51572 1+/1195404/1196428,1+/1196428/1297837 f46cf39a2000f2cf/1817 2da49e06b4fe65a6/35 1+/1195404/1196428
Q 819572 819572 0 0 ~ 0 819572 ~ c84171883101a7f3/14040 Gc84171883101a7f3/14040
Q 1109994 819572 0 1 ~ 0 819572 ~ 46d5b8d646193a/18577 Gc84171883101a7f3/14040
T 2 0 1- 192000 2 - 0 1:60:1,1:660:0 ~ 1:0 1 1-/192000/1920000
A 1630287 ~ 864000 ~ 864000 ~ 864000 ~ ~ 1 0 0 ~ 2004225 1728000 1-/192000/192000,1-/192000/1920000 5fd63583f1e8fb0a/28216 6312ed33f4dd26d7/17 1-/192000/192000
Q 864000 864000 1 0 1 1 864000 ~ b92ed3608d7a1528/14942 H1
Q 747621 747621 1 0 1 1 747621 ~ 646e27d251669136/13118 H1
T 2 6144 3+ 10985 - 4,3,4 2 2:60:1,2:660:1,2:1260:0 ~ 1:0 0 3+/10985/64131,4+/0/30665
A 49361 ~ 49073 ~ 49073 49073 ~ ~ 49073 0 0 0 af59a470bbfd4420/870 11493 0 3+/4841/10985,3+/10985/22478 2117c46f344ec423/268 21a615a579d25790/100 3+/4841/10985
Q 49073 49073 0 0 ~ 0 49073 ~ 5a002305ac8a5811/772 G5a002305ac8a5811/772
Q 30906 30906 0 1 ~ 0 30906 ~ b93969e2335936b6/534 Gb93969e2335936b6/534
T 1 1024 3- 40553 - - 0 1:60:0 ~ 0:0 1 3-/40553/64131
A 23578 ~ ~ ~ ~ ~ ~ ~ ~ 0 0 1 ~ 106392 23578 3-/39529/40553,3-/40553/64131 3f44878a7bd01d19/356 ce8d20e776e6416/27 3-/39529/40553
Q 23578 3798 1 0 ~ 0 23578 ~ 3f44878a7bd01d19/356 G15f0703ff37bf464/83
Q 19087 2483 1 1 ~ 0 2483 ~ 214f834ab2eccc1e/296 Ge13c2acc47b3510c/69
T 2 2048 1- 470711 - - 0 2:60:0 ~ 0:0 0 1-/470711/1920000
A 590237 ~ 873289 ~ 590237 ~ 873289 ~ ~ 1 0 0 ~ 1522575 1449289 1-/468663/470711,1-/470711/1920000 cc19285c617dd9b7/23356 4940028d3e1a2e21/53 1-/468663/470711
Q 873289 873289 0 0 1 0 873289 ~ a8111c5b567898f1/14578 H1
Q 279634 279634 0 0 1 0 279634 ~ e120f6e675f4489d/4967 H1
T 2 9216 1- 384000 - - 0 2:60:1 7200 ~ 0 1-/384000/1435656
A 1051656 ~ ~ ~ ~ ~ ~ ~ ~ 1 0 0 ~ 38217 0 1-/374784/384000,1-/384000/422217 7a09f3aae21bfe66/863 79f0b35e0c31090b/197 1-/374784/384000
Q 1051656 11802 0 1 1 0 11802 ~ 64516dcd78c20dbb/17674 H1
Q 170606 60173 0 0 1 0 170606 ~ 7617e4b123e9ac70/3185 H1
T 2 0 3+ 0 - 4,4,4 2 1:60:0 7200 0:2 1 3+/0/64131,4+/0/64131
A 128262 ~ ~ ~ ~ ~ ~ ~ ~ 0 0 0 ~ 126474 0 3+/0/0,3+/0/64131,4+/0/62343 bcf136e9a58bdaef/1765 8b38007b558dd3f/2 3+/0/0
Q 128262 115134 1 1 1 0 115134 ~ f8dfd8e694653cc3/1782 H1
Q 17921 4867 0 0 ~ 0 17921 ~ cbcea1acae0d5456/258 Gafd538aff06ea9fd/71
W 1 1
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 1 2 1920000 2048,10240
E 2 2 3 640000 629760,637952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 4:0:1017 1:1918976:1920000
F 1:1918976:1920000 4:0:1017,4:1017:2035
F 3:60059:61077 2:3072:4096,2:2048:3072
F 2:3072:4096 3:60059:61077
F 4:2035:3053 1:1916928:1917952,1:1917952:1918976
F 4:1017:2035 1:1917952:1918976,1:1918976:1920000
F 2:2048:3072 3:60059:61077,3:61077:62095
F 1:1917952:1918976 4:2035:3053,4:1017:2035
F 1:1915904:1916928 4:3053:4071
F 3:62095:63113 2:0:1024,2:1024:2048
F 2:0:1024 3:63113:64131,3:62095:63113
F 2:1024:2048 3:61077:62095,3:62095:63113
F 3:61077:62095 2:1024:2048,2:2048:3072
F 3:63113:64131 2:0:1024
F 4:3053:4071 1:1916928:1917952,1:1915904:1916928
F 1:1916928:1917952 4:2035:3053,4:3053:4071
S 1 0
S 2 0
S 3 0
S 4 0
L 1,2 1 0 1 1 0
R 0 1 0 - 36000:36000,37680:37680 1
L 3,4 2 0 1 1 0
R 0 1 0 - 36060:36060,36300:36300 1
G 1,2,3,4
T 1 5120 2- 206059 - - 0 2:60:1 ~ 0:0 0 2-/206059/640000
A 32370 ~ 429844 ~ 429844 429844 ~ ~ ~ 1 0 0 bef8e6bb40fcda0a/6649 376818 337941 2-/200939/206059,2-/206059/582877 4bd31d5d9239434e/5898 293fd9761a940afc/95 2-/200939/206059
Q 429844 429844 0 0 ~ 0 429844 ~ 3f54985649569c3/6601 G3f54985649569c3/6601
Q 38973 38973 1 0 ~ 0 38973 ~ 1d446f882b14aa20/703 G1d446f882b14aa20/703
T 2 1024 2- 0 - 4,1,1 2 1:60:1 ~ 0:0 1 2-/0/640000,1-/0/1920000
A 2560000 ~ 832000 2272000 832000 ~ ~ ~ ~ 1 0 0 5275a2719a0d2a4/13196 1315654 1312000 2-/0/0,2-/0/640000,1-/0/675654 c7d253f1e130898e/21668 8b37d07b558d826/2 2-/0/0
Q 2272000 832000 0 0 1 0 2272000 ~ f639b919ac904d30/37089 H1
Q 2509941 832000 0 0 1 0 2509941 ~ 5209d62b5950e518/40718 H1
T 1 8192 1+ 384338 - 2 0 4:60:0 7200 0:2 0 1+/384338/1920000,2+/0/221466
A 473608 ~ 863662 1439662 473608 ~ ~ ~ ~ 1 0 0 38f8aab0ac15e139/7679 321341 287662 1+/376146/384338,1+/384338/705679 1850552a1b5e3a29/5167 d6d12c01bf603fe3/143 1+/376146/384338
Q 1439662 863662 1 1 ~ 0 863662 ~ d51d75946c8d5e3b/24250 Ge65eace2cdd9f66e/14116
Q 1319360 863662 0 0 ~ 0 1319360 ~ acc8e9b44e991544/22126 Ge65eace2cdd9f66e/14116
W 1 0
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 1 2 1920000 2048,10240
E 2 2 3 64000 53760,61952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 3:63113:64131 2:0:1015
F 1:1918976:1920000 4:0:1017,4:1017:2035
F 4:1017:2035 1:1918976:1920000,1:1917952:1918976
F 4:0:1017 1:1918976:1920000
F 1:1915904:1916928 4:3053:4071
F 1:1917952:1918976 4:1017:2035,4:2035:3053
F 4:3053:4071 1:1916928:1917952,1:1915904:1916928
F 4:2035:3053 1:1916928:1917952,1:1917952:1918976
F 2:3047:4063 3:60059:61077
F 3:60059:61077 2:3047:4063
F 2:0:1015 3:63113:64131
F 2:1015:2031 3:62095:63113
F 1:1916928:1917952 4:3053:4071,4:2035:3053
F 2:2031:3047 3:61077:62095
F 3:62095:63113 2:1015:2031
F 3:61077:62095 2:2031:3047
S 1 0
S 2 0
S 3 0
S 4 0
L 1,2 1 1 0 0 0
R 0 1 0 - 36000:36000,37200:37200 1
L 3,4 2 0 1 1 0
R 0 1 0 - 36300:36300,36540:36540 1
G 1,2,3,4
T 1 1024 1+ 573017 - 2 0 1:36000:0,2:37200:0 ~ 1:0 0 1+/573017/1920000,2+/0/61952
A 1346983 1346983 866983 ~ 866983 1346982 866983 ~ 1346982 1 1 0 2f17be71e864c217/22913 368163 290983 1+/571993/573017,1+/573017/941180 12e5a48ece415c59/5791 1e77bf6a9230acd3/31 1+/571993/573017
Q 866983 866983 0 0 ~ 0 866983 ~ dd98f6593e9478c9/14444 Gdd98f6593e9478c9/14444
Q 333328 333328 0 0 ~ 0 333328 ~ 11145c9ae5db570e/5247 G11145c9ae5db570e/5247
T 2 1024 3+ 36231 - 4 0 3:36300:0,4:36540:0 ~ 1:0 0 3+/36231/64131,4+/0/62083
A 1432 1432 27899 ~ ~ 27899 ~ ~ ~ 0 0 0 ~ 169868 0 3+/35207/36231,3+/36231/64131,4+/0/62083 d2719f4b9c818241/1268 27d47027ca5f0a06/27 3+/35207/36231
Q 27899 27899 1 1 1 0 27899 3:34610:35628,3:35628:36646,3:36646:37664 515527df582f3eaf/408 Ge8e2521ded42dc42/41
Q 59293 27899 1 0 1 0 59293 3:34610:35628,3:35628:36646,3:36646:37664 9970318d64dd12f3/820 Ge8e2521ded42dc42/41
W 0 1
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 1 2 1920000 2048,10240
E 2 2 3 640000 629760,637952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 4:0:1017 1:1918976:1920000
F 1:1918976:1920000 4:0:1017,4:1017:2035
F 3:60059:61077 2:3072:4096,2:2048:3072
F 2:3072:4096 3:60059:61077
F 4:2035:3053 1:1916928:1917952,1:1917952:1918976
F 4:1017:2035 1:1917952:1918976,1:1918976:1920000
F 2:2048:3072 3:60059:61077,3:61077:62095
F 1:1917952:1918976 4:2035:3053,4:1017:2035
F 1:1915904:1916928 4:3053:4071
F 3:62095:63113 2:0:1024,2:1024:2048
F 2:0:1024 3:63113:64131,3:62095:63113
F 2:1024:2048 3:61077:62095,3:62095:63113
F 3:61077:62095 2:1024:2048,2:2048:3072
F 3:63113:64131 2:0:1024
F 4:3053:4071 1:1916928:1917952,1:1915904:1916928
F 1:1916928:1917952 4:2035:3053,4:3053:4071
S 1 0
S 2 0
S 3 0
S 4 0
L 2,2,2 1 0 1 0,0 0
R 1 0 0 - 40260:40290,40380:40410 0
R 2 0 0 - 15480:15510,15600:15630,15720:15750 1
R 0 2 0 - 13140:13170,13260:13290,13380:13410 1
L 2,1,2 2 1 0 0,0 1
R 0 2 0 - 35160:35190,35280:35310,35400:35430 1
G 1,2,3,4
T 1 10240 2- 192000 - - 0 2:60:1,1:660:0 ~ 1:0 1 2-/192000/640000
A 448000 ~ ~ ~ ~ 443903 ~ ~ 443903 1 0 0 ~ 519520 352000 2-/181760/192000,2-/192000/640000 177fddbc2baa85e8/6953 2835fe25bbe8523f/175 2-/181760/192000
Q 448000 336399 0 1 ~ 0 336399 ~ 177fddbc2baa85e8/6953 G2a064ed67cbaf444/5439
Q 391314 340765 0 0 ~ 0 391314 ~ 2e4320508dbf4894/6202 Ga38d8f732d01112/5503
W 1 1
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 2 1 1920000 1909760,1917952
E 2 2 3 64000 53760,61952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 1:0:1024 4:1017:2035,4:0:1017
F 1:1024:2048 4:2035:3053,4:1017:2035
F 4:0:1017 1:0:1024
F 3:60059:61077 2:3047:4063
F 4:2035:3053 1:2048:3072,1:1024:2048
F 1:3072:4096 4:3053:4071
F 4:1017:2035 1:0:1024,1:1024:2048
F 4:3053:4071 1:2048:3072,1:3072:4096
F 2:3047:4063 3:60059:61077
F 2:2031:3047 3:61077:62095
F 3:62095:63113 2:1015:2031
F 3:63113:64131 2:0:1015
F 2:1015:2031 3:62095:63113
F 2:0:1015 3:63113:64131
F 3:61077:62095 2:2031:3047
F 1:2048:3072 4:2035:3053,4:3053:4071
S 1 0
S 2 0
S 3 0
S 4 0
L 1,1 1 0 1 0 0
R 1 0 0 - 36000:36030,36120:36150 1
R 0 1 0 1 18480:18510,18600:18630 1
L 4,3,3,2 2 1 0 0,0,0 1
R 0 3 0 - 18600:18630,18720:18750,18840:18870,18960:18990 1
G 1,2,3,4
T 1 10240 3- 30299 - - 0 1:36000:0,2:37200:0 ~ 0:0 1 3-/30299/64131
A 13062 ~ ~ ~ ~ ~ ~ ~ ~ 0 0 1 ~ 8124 0 3-/20059/30299,3-/30299/38423 14989f60d96c729b/265 c2c5a3dc7386ee1a/153 3-/20059/30299
Q 33832 19252 0 1 2 0 19252 ~ aa4c5079e2561565/622 H2
Q 16524 403 0 0 ~ 0 16524 ~ da5545e34f5e583e/377 G93d8d7b172010132/167
T 1 5120 3- 50261 4 - 0 3:60:0,4:660:1 ~ 0:0 0 3-/50261/64131
A 6455 ~ ~ ~ ~ ~ ~ ~ ~ 0 0 1 ~ 14283 13870 3-/45141/50261,3-/50261/64131 729e31f6bd57735a/272 80f453cd5ce97cab/83 3-/45141/50261
Q 13870 2338 1 1 2 0 2338 ~ 729e31f6bd57735a/272 H2
Q 9472 5643 0 0 2 0 9472 ~ a939ca66ec39cced/212 H2
W 1 1
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 1 2 576000 2048,10240
E 2 2 3 32000 21760,29952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 3:62095:63113 2:1000:2000
F 2:3000:4000 3:60059:61077,3:61077:62095
F 1:572930:573953 4:3053:4071,4:2035:3053
F 3:61077:62095 2:2000:3000,2:3000:4000
F 2:1000:2000 3:62095:63113
F 1:574976:576000 4:0:1017,4:1017:2035
F 4:2035:3053 1:572930:573953,1:573953:574976
F 1:571907:572930 4:3053:4071
F 1:573953:574976 4:1017:2035,4:2035:3053
F 3:63113:64131 2:0:1000
F 2:2000:3000 3:61077:62095
F 2:0:1000 3:63113:64131
F 4:3053:4071 1:572930:573953,1:571907:572930
F 4:1017:2035 1:574976:576000,1:573953:574976
F 4:0:1017 1:574976:576000
F 3:60059:61077 2:3000:4000
S 1 0
S 2 0
S 3 0
S 4 0
L 1,2 1 0 1 0 0
R 0 1 0 - 36000:36000,36420:36420 1
L 3,4 2 0 1 1 0
R 0 1 0 - 36060:36060,36240:36240 1
G 1,2,3,4
T 1 1024 1+ 58240 - 2 0 1:36000:0,2:36420:0 ~ 1:0 0 1+/58240/576000,2+/0/29952
A 513666 513666 513666 ~ 513666 513666 ~ ~ 513666 1 0 0 184c35b16b7de89f/8020 262763 229760 1+/57216/58240,1+/58240/321003 e96e30076dad3ba3/4058 25787b2748c922a4/27 1+/57216/58240
Q 513666 513666 1 0 ~ 0 513666 ~ 86f381e84cb558ca/7978 G86f381e84cb558ca/7978
Q 244035 244035 1 0 ~ 0 244035 ~ 5e7615b399ee7926/3770 G5e7615b399ee7926/3770
W 1 0
N 1 1>
N 2 1>2,2>1,3>4,4>3
N 3 2>
N 4 3>
N 5 4>
E 1 2 1 576000 565760,573952
E 2 2 3 32000 21760,29952
E 3 4 2 64131 2048,10240
E 4 2 5 64131 53891,62083
F 3:61077:62095 2:3000:4000,2:2000:3000
F 4:1017:2035 1:1023:2046,1:0:1023
F 3:63113:64131 2:0:1000
F 3:60059:61077 2:3000:4000
F 1:2046:3069 4:2035:3053,4:3053:4071
F 3:62095:63113 2:1000:2000
F 2:2000:3000 3:61077:62095
F 4:3053:4071 1:3069:4092,1:2046:3069
F 4:2035:3053 1:1023:2046,1:2046:3069
F 1:3069:4092 4:3053:4071
F 1:1023:2046 4:1017:2035,4:2035:3053
F 2:1000:2000 3:62095:63113
F 2:0:1000 3:63113:64131
F 4:0:1017 1:0:1023
F 2:3000:4000 3:61077:62095,3:60059:61077
F 1:0:1023 4:1017:2035,4:0:1017
S 1 0
S 2 0
S 3 0
S 4 0
L 1,2 1 0 1 0 0
R 0 1 0 - 36000:36000,36420:36420 1
L 3,4 2 0 1 1 0
R 0 1 0 - 36060:36060,36240:36240 1
G 1,2,3,4
T 1 1024 1- 58240 - 2 0 1:36000:0,2:36420:0 ~ 1:0 0 1-/58240/576000,2+/0/29952
A 513667 513667 513667 ~ 513667 513667 ~ ~ 513667 1 1 0 1436ba537ead9f38/7907 397403 325760 1-/57216/58240,1-/58240/455643 1e791e59e4f05268/6255 d6c9d8e011ffd546/31 1-/57216/58240
Q 513667 513667 1 1 ~ 0 513667 ~ ef494bf0536e0b41/7865 Gef494bf0536e0b41/7865
Q 62632 62632 1 0 ~ 0 62632 ~ c4b225eb1470b236/1023 Gc4b225eb1470b236/1023
"""
    }
}

/**
 * Reads worlds, trains and GameCore's answers about them, one a line, and
 * compares the engine's. Fields are apart by a space, `-` is an empty list and
 * `~` is `nil`; sets of track are a hash (FNV-1a) and the length of their list.
 *
 * - `W` traffic control, block sections: a new world. `N` a node and its ends'
 *   exits, `E` an edge and its platforms' ends, `F` a span and those it fouls,
 *   `S` a station and whether it is a depot, `L` a line (stops, trains,
 *   high-speed, spread out, single hops, short runs only at the day's edges),
 *   `R` its run (from, to, round a ring, passes, times, whole), `G` the single
 *   track.
 * - `T` a train: ID, length, position, trail, path, cursor, timetable, period,
 *   the call it travels to, whether it runs empty, its route.
 * - `A` the answers about it, holding the first field; `Q` its setting off.
 */
internal class ApproachLockingRecords {
    val differences = mutableListOf<String>()
    var worlds = 0
        private set
    var trains = 0
        private set
    var departures = 0
        private set

    private val engine = ApproachLockingEngine
    private val nodes = mutableListOf<ApproachLockingNode>()
    private val edges = mutableListOf<ApproachLockingEdge>()
    private val fouling = HashMap<ApproachLockingResource.Span, Set<ApproachLockingResource.Span>>()
    private val stations = HashMap<Long, Boolean>()
    private val lines = mutableListOf<ApproachLockingLine>()
    private val atDayEdges = mutableListOf<Boolean>()
    private val wholeRuns = mutableListOf<MutableList<Boolean>>()
    private var switches = false to false
    private lateinit var world: ApproachLockingWorld
    private lateinit var train: ApproachLockingTrain
    private lateinit var route: ApproachLockingEnvelopes

    private fun list(text: String) = if (text == "-") emptyList() else text.split(",")

    private fun number(text: String) = if (text == "~") null else text.toLong()

    private fun flag(value: Boolean) = if (value) "1" else "0"

    private fun span(text: String) = text.split(":").map { it.toLong() }.let { (edge, start, end) -> ApproachLockingResource.Span(edge, start, end) }

    private fun traversal(text: String) =
        ApproachLockingTraversal(text.dropLast(1).toLong(), if (text.last() == '+') FORWARD else BACKWARD)

    private fun stretches(text: String) = list(text).map { part ->
        val (way, from, to) = part.split("/")
        ApproachLockingStretch(traversal(way), from.toLong(), to.toLong())
    }

    private fun text(stretches: List<ApproachLockingStretch>) = stretches.joinToString(",") {
        "${it.traversal.edge}${if (it.traversal.direction == FORWARD) "+" else "-"}/${it.from}/${it.to}"
    }.ifEmpty { "-" }

    private fun digest(resources: Collection<ApproachLockingResource>): String {
        val text = resources.sorted().joinToString(",") {
            when (it) {
                is ApproachLockingResource.Node -> "n${it.node}"
                is ApproachLockingResource.Span -> "${it.edge}:${it.start}:${it.end}"
            }
        }.ifEmpty { "-" }
        var hash = 0xcbf29ce484222325UL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3UL
        return "${hash.toString(16)}/${text.length}"
    }

    private fun compare(what: String, expected: String, actual: Any?) {
        val found = actual?.toString() ?: "~"
        if (expected != found) differences += "world $worlds, train $trains (${train.id}): $what is $found, GameCore's $expected"
    }

    fun read(line: String) {
        val fields = line.split(" ")
        when (fields[0]) {
            "W" -> {
                listOf(nodes, edges, lines, atDayEdges, wholeRuns).forEach { it.clear() }
                fouling.clear()
                stations.clear()
                switches = (fields[1] == "1") to (fields[2] == "1")
            }
            "N" -> nodes += ApproachLockingNode(
                fields[1].toLong(),
                fields[2].split(",").filter { it.isNotEmpty() }.map { end ->
                    val (edge, exits) = end.split(">")
                    ApproachLockingNodeEnd(edge.toLong(), exits.split(".").filter { it.isNotEmpty() }.map { it.toLong() })
                },
            )
            "E" -> {
                val (id, from, to, length) = fields.subList(1, 5).map { it.toLong() }
                edges += ApproachLockingEdge(id, from, to, length, list(fields[5]).map { it.toLong() })
            }
            "F" -> fouling[span(fields[1])] = list(fields[2]).map(::span).toSet()
            "S" -> stations[fields[1].toLong()] = fields[2] == "1"
            "L" -> {
                lines += ApproachLockingLine(
                    stops = list(fields[1]).map { it.toLong() },
                    trains = list(fields[2]).map { it.toLong() },
                    isHighSpeed = fields[3] == "1",
                    isSpreadOut = fields[4] == "1",
                    singleHops = list(fields[5]).map { it == "1" },
                )
                atDayEdges += fields[6] == "1"
                wholeRuns += mutableListOf<Boolean>()
            }
            "R" -> {
                val times = fields[5].split(",").map { time -> time.split(":").map { it.toLong() }.let { (arrival, departure) -> ApproachLockingRunTime(arrival, departure) } }
                val run = ApproachLockingRun(fields[1].toInt(), fields[2].toInt(), times, list(fields[4]).map { it.toInt() }, fields[3] == "1")
                lines[lines.lastIndex] = lines.last().let { it.copy(runs = it.runs + run) }
                wholeRuns.last() += fields[6] == "1"
            }
            "G" -> readWorld(list(fields[1]).map { it.toLong() })
            "T" -> readTrain(fields)
            "A" -> readAnswers(fields)
            "Q" -> readDeparture(fields)
            else -> if (!line.startsWith("#")) differences += "unread: $line"
        }
    }

    private fun readWorld(singleTrack: List<Long>) {
        worlds += 1
        world = ApproachLockingWorld(
            ApproachLockingNetwork(nodes.toList(), edges.toList(), fouling.toMap()),
            lines.toList(),
            stations.toMap(),
            isTrafficControlEnabled = switches.first,
            blockSections = switches.second,
        )
        if (world.network.singleTrack.sorted() != singleTrack) differences += "world $worlds: single track"
        if (lines.map { it.shortRunsOnlyAtDayEdges } != atDayEdges) differences += "world $worlds: runs at the day's edges"
        if (lines.map { line -> line.runs.map { it.isWhole(line) } } != wholeRuns) differences += "world $worlds: whole runs"
    }

    private fun readTrain(fields: List<String>) {
        trains += 1
        train = ApproachLockingTrain(
            id = fields[1].toLong(),
            length = fields[2].toLong(),
            position = ApproachLockingPosition(traversal(fields[3]), fields[4].toLong()),
            trailEdges = list(fields[5]).map { it.toLong() },
            edges = list(fields[6]).map { it.toLong() },
            cursor = fields[7].toInt(),
            timetable = list(fields[8]).map { stop ->
                val (station, departure, reverses) = stop.split(":")
                ApproachLockingStop(station.toLong(), departure.toLong(), reverses == "1")
            },
            timetablePeriod = number(fields[9]),
            travellingTo = fields[10].takeIf { it != "~" }?.split(":")?.let { (stop, cycle) -> ApproachLockingCall(stop.toInt(), cycle.toLong()) },
            isDeadheading = fields[11] == "1",
        )
        route = engine.envelopes(world.network, train, stretches(fields[12]))
    }

    private fun readAnswers(fields: List<String>) {
        val held = fields[1].toLong()
        val network = world.network
        val authority = ApproachLockingAuthority(held, route)
        val distance = fields[14].toLong()
        compare("approachLimit", fields[3], engine.approachLimit(world, train, route))
        compare("approachEnd", fields[4], engine.approachEnd(world, train, route))
        compare("approachLimit holding $held", fields[5], engine.approachLimit(world, train, held, route))
        compare("homeLimit", fields[6], engine.homeLimit(world, train, route))
        compare("longLegLimit", fields[7], engine.longLegLimit(world, train, route))
        compare("claimLimit", fields[8], engine.claimLimit(world, train, authority))
        compare("homeLimitHeld", fields[9], engine.homeLimitHeld(world, train, held, route))
        compare("singleTrackAhead", fields[10], flag(engine.singleTrackAhead(network, route)))
        val following = number(fields[2])?.let { ApproachLockingAuthority(it, route) }
        compare("holdsToItsApproach", fields[11], flag(engine.holdsToItsApproach(world, train, following)))
        compare("runsPassStations", fields[12], flag(engine.runsPassStations(world, train)))
        compare("claimCover", fields[13], engine.claimCover(world, train, authority)?.let { digest(it.resources) })
        compare("blockBoundary at $distance", fields[15], engine.blockBoundary(network, route, distance))
        compare("approachStretches to $distance", fields[16], text(engine.approachStretches(network, train, route, distance)))
        compare("authorityEnvelope to $distance", fields[17], digest(engine.authorityEnvelope(network, route, distance)))
        compare("base", fields[18], digest(route.base))
        compare("bodyStretches", fields[19], text(engine.bodyStretches(network, train)))
    }

    /**
     * Limit, taking, following, behind standing; then the rest of the world's
     * answers (holder, single track, limit asked, the reservation it follows
     * with), the track asked about and the result.
     */
    private fun readDeparture(fields: List<String>) {
        departures += 1
        val followed = fields[8].takeIf { it != "~" }?.let { text ->
            train.copy(reservation = list(text).map { if (it[0] == 'n') ApproachLockingResource.Node(it.drop(1).toLong()) else span(it) })
        }
        val traffic = object : ApproachLockingTraffic {
            override fun holder(cover: ApproachLockingCover, except: Long): Long? {
                compare("the track asked about", fields[9], digest(cover.resources))
                return number(fields[5])
            }

            override fun runsOnSingleTrack(candidate: ApproachLockingTrain, stretches: List<ApproachLockingStretch>) = fields[6] == "1"

            override fun following(
                candidate: ApproachLockingTrain,
                route: ApproachLockingCover,
                limit: Long,
                envelopes: ApproachLockingEnvelopes,
                advancingBehindStanding: Boolean,
            ): ApproachLockingTrain? {
                compare("the limit asked", fields[7], limit)
                return followed
            }
        }
        val result = engine.reservingApproach(
            world, train, route, fields[1].toLong(), fields[2].toLong(), fields[3] == "1", traffic, fields[4] == "1",
        )
        val text = when (result) {
            is ApproachLockingReserving.Granted -> "G" + digest(result.train.reservation)
            is ApproachLockingReserving.Held -> "H${result.by}"
        }
        compare("reservingApproach", fields[10], text)
    }
}
