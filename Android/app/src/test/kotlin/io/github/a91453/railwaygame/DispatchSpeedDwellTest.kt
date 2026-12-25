package io.github.a91453.railwaygame

import java.security.MessageDigest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/**
 * Decision 2150: 1:1 Android Kotlin tests, Swift 6.4.4 golden parity digests,
 * SaveFixtures checks and source-file locks for:
 *
 * 1. `Sources/GameCore/Railway/CurveSpeedLimit.swift` ([CurveSpeedLimitEngine])
 * 2. `Sources/GameCore/Railway/DispatchPattern.swift` ([DispatchPatternEngine])
 * 3. `Sources/GameCore/Railway/DispatchTier.swift` ([DispatchTierEngine])
 * 4. `Sources/GameCore/Railway/DoorCrowding.swift` ([DoorCrowdingEngine])
 * 5. `Sources/GameCore/Railway/ServiceDwell.swift` ([ServiceDwellEngine])
 * 6. `Sources/GameCore/Railway/FlexDispatch.swift` ([FlexDispatchEngine])
 */
class DispatchSpeedDwellTest {
    private class Lcg(private var state: ULong) {
        fun nextRaw(): ULong {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return state
        }

        fun nextRange(bound: Long): Long = ((nextRaw() shr 33) % bound.toULong()).toLong()

        fun nextSigned(range: Long): Long = nextRange(range) - range / 2L
    }

    private fun sha256Hex(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun fmtLimits(xs: List<TrackSpeedLimit>): String =
        xs.joinToString(",") { "${it.start}-${it.end}@${it.speed}" }

    private fun swiftSource(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/Railway/$name").readText()

    private fun quarterCase(metres: Long, length: Long): Quad {
        val r = metres * CurveSpeedLimitEngine.UNITS_PER_METRE
        val k = r * 5523L / 10_000L
        return Quad(
            CurveSpeedPlanPoint(0L, 0L),
            CurveSpeedPlanPoint(r, r),
            CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(k, 0L), CurveSpeedPlanPoint(r, r - k)),
            length,
        )
    }

    private data class Quad(
        val p0: CurveSpeedPlanPoint,
        val p3: CurveSpeedPlanPoint,
        val curve: CurveSpeedCurve,
        val length: Long,
    )

    // region 1. CurveSpeedLimitEngine

    @Test
    fun curveSpeedLimitRuleMatchesHandWorkedRadii() {
        val cases = listOf(
            0L to 15L, 10L to 15L, 50L to 30L, 100L to 40L, 300L to 75L, 400L to 85L,
            600L to 105L, 800L to 120L, 1_000L to 135L, 2_000L to 195L, 4_600L to 295L,
            6_250L to 345L, 8_000L to 390L, 9_000L to null,
        )
        for ((radius, expected) in cases) {
            assertEquals("radius $radius m", expected, CurveSpeedLimitEngine.speedForRadiusMetres(radius))
        }
        assertEquals(527_836L, CurveSpeedLimitEngine.GENTLEST)
    }

    @Test
    fun curveSpeedLimitNamedCubicsStraightAndMerge() {
        val q300 = quarterCase(300L, 30_159L)
        assertEquals(
            listOf(TrackSpeedLimit(0L, 30_159L, 75L)),
            CurveSpeedLimitEngine.limits(q300.p0, q300.p3, q300.curve, q300.length),
        )
        assertEquals(
            emptyList<TrackSpeedLimit>(),
            CurveSpeedLimitEngine.limits(
                CurveSpeedPlanPoint(0L, 0L),
                CurveSpeedPlanPoint(64_000L, 0L),
                CurveSpeedCurve.Straight,
                64_000L,
            ),
        )
        val q10000 = quarterCase(10_000L, 1_005_310L)
        assertEquals(
            emptyList<TrackSpeedLimit>(),
            CurveSpeedLimitEngine.limits(q10000.p0, q10000.p3, q10000.curve, q10000.length),
        )

        // Kink smoothed over 100 m is gentler than pointwise minimum.
        val kStart = CurveSpeedPlanPoint(0L, 0L)
        val kEnd = CurveSpeedPlanPoint(64_000L, 0L)
        val kC1 = CurveSpeedPlanPoint(31_000L, 6_000L)
        val kC2 = CurveSpeedPlanPoint(33_000L, 6_000L)
        val kinkLimits = CurveSpeedLimitEngine.limits(
            CurveSpeedGeometry(listOf(kStart, kEnd), 65_100L),
            CurveSpeedCurve.Cubic(kC1, kC2),
        )
        val pointwise = (0L..64L).mapNotNull {
            CurveSpeedLimitEngine.speedAt(it, kC1.vectorFrom(kStart), kC2.vectorFrom(kC1), kEnd.vectorFrom(kC2))
        }.min()
        assertTrue(kinkLimits.minOf { it.speed } > pointwise)
        assertTrue(kinkLimits.size <= 8)

        val overlapping = listOf(
            TrackSpeedLimit(500L, 900L, 80L),
            TrackSpeedLimit(100L, 400L, 60L),
            TrackSpeedLimit(300L, 600L, 40L),
            TrackSpeedLimit(900L, 1_200L, 80L),
            TrackSpeedLimit(-50L, 50L, 30L),
        )
        assertEquals(
            listOf(
                TrackSpeedLimit(0L, 50L, 30L),
                TrackSpeedLimit(100L, 300L, 60L),
                TrackSpeedLimit(300L, 600L, 40L),
                TrackSpeedLimit(600L, 1_000L, 80L),
            ),
            CurveSpeedLimitEngine.merged(overlapping, within = 1_000L),
        )
        assertEquals(emptyList<TrackSpeedLimit>(), CurveSpeedLimitEngine.merged(emptyList(), within = 1_000L))
    }

    @Test
    fun curveSpeedLimitJsonRoundTripAndSaveFixtureV58() {
        val sample = TrackSpeedLimit(start = 64_000L, end = 94_144L, speed = 75L)
        assertEquals("""{"end":94144,"speed":75,"start":64000}""", MultiRegionJson.encode(sample))
        assertEquals(sample, TrackSpeedLimit.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(sample))))

        val save = MultiRegionJsonObject(
            MultiRegionJson.parse(
                StringsAndWiringTestSources.repositoryFile("SaveFixtures/v58-curve-speed-limits.json").readText(),
            ),
        )
        val world = MultiRegionJsonObject(save.value("world"))
        assertTrue(world.bool("curveSpeedLimits"))
        val train = MultiRegionJsonObject(world.list("trains") { it }.single())
        val times = ServiceDwellTimes.fromJson(train.value("times"))
        assertEquals(listOf(sample), times.run?.limits)
    }

    @Test
    fun curveSpeedLimitMatchesSwift644GoldenDigest() {
        val lines = mutableListOf<String>()
        lines += "GENTLEST=${CurveSpeedLimitEngine.GENTLEST}"
        val radiusMetresCases = listOf(
            -100L, -1L, 0L, 1L, 10L, 50L, 100L, 300L, 400L, 600L, 800L, 1_000L, 2_000L,
            4_600L, 6_250L, 8_000L, 8_247L, 8_248L, 9_000L, 160_000L, 160_001L, Long.MAX_VALUE,
        )
        for (m in radiusMetresCases) {
            lines += "rm:$m=${CurveSpeedLimitEngine.speedForRadiusMetres(m)?.toString() ?: "nil"}"
        }
        val radiusUnitsCases = listOf(0L, 1L, 64L, 19_200L, 527_834L, 527_835L, 527_836L, 1_000_000L)
        for (u in radiusUnitsCases) {
            lines += "ru:$u=${CurveSpeedLimitEngine.speedForRadiusUnits(u)?.toString() ?: "nil"}"
        }
        for (r in listOf(null, 0L, 1L, 64L, 19_200L, 527_835L, 1_000_000L)) {
            lines += "bend:${r?.toString() ?: "nil"}=${CurveSpeedLimitEngine.bend(r)}"
        }
        val namedCubics = listOf(
            "q80" to quarterCase(80L, 8_042L),
            "q300" to quarterCase(300L, 30_159L),
            "q1000" to quarterCase(1_000L, 100_531L),
            "q4600" to quarterCase(4_600L, 462_442L),
            "q10000" to quarterCase(10_000L, 1_005_310L),
            "scurve" to Quad(
                CurveSpeedPlanPoint(0L, 0L),
                CurveSpeedPlanPoint(128_000L, 25_600L),
                CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(64_000L, 0L), CurveSpeedPlanPoint(64_000L, 25_600L)),
                131_840L,
            ),
            "kink" to Quad(
                CurveSpeedPlanPoint(0L, 0L),
                CurveSpeedPlanPoint(64_000L, 0L),
                CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(31_000L, 6_000L), CurveSpeedPlanPoint(33_000L, 6_000L)),
                65_100L,
            ),
            "neg" to Quad(
                CurveSpeedPlanPoint(-50_000L, -30_000L),
                CurveSpeedPlanPoint(-10_000L, -70_000L),
                CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(-25_000L, -30_000L), CurveSpeedPlanPoint(-10_000L, -45_000L)),
                62_800L,
            ),
        )
        for ((name, q) in namedCubics) {
            lines += "named:$name=${fmtLimits(CurveSpeedLimitEngine.limits(q.p0, q.p3, q.curve, q.length))}"
        }

        val rng = Lcg(0x2017_0217uL)
        val scales = listOf(4_000L, 40_000L, 400_000L, 4_000_000L)
        for (idx in 0 until 200) {
            val scale = scales[(abs(rng.nextSigned(8L)) % 4L).toInt()]
            val p0 = CurveSpeedPlanPoint(rng.nextSigned(scale), rng.nextSigned(scale))
            val c1 = CurveSpeedPlanPoint(p0.x + scale / 3L + abs(rng.nextSigned(scale / 4L)) + 1L, p0.y + rng.nextSigned(scale / 3L))
            val c2 = CurveSpeedPlanPoint(p0.x + 2L * scale / 3L + rng.nextSigned(scale / 4L), p0.y + rng.nextSigned(scale))
            val p3 = CurveSpeedPlanPoint(p0.x + scale, p0.y + rng.nextSigned(scale))
            val a = c1.vectorFrom(p0)
            val b = c2.vectorFrom(c1)
            val c = p3.vectorFrom(c2)
            val approxLen = maxOf(1L, a.length + b.length + c.length)
            val r0 = CurveSpeedLimitEngine.radiusAt(0L, a, b, c)?.toString() ?: "nil"
            val r32 = CurveSpeedLimitEngine.radiusAt(32L, a, b, c)?.toString() ?: "nil"
            val r64 = CurveSpeedLimitEngine.radiusAt(64L, a, b, c)?.toString() ?: "nil"
            val s16 = CurveSpeedLimitEngine.speedAt(16L, a, b, c)?.toString() ?: "nil"
            val lim = CurveSpeedLimitEngine.limits(p0, p3, CurveSpeedCurve.Cubic(c1, c2), approxLen)
            lines += "c$idx:$r0|$r32|$r64|$s16|${fmtLimits(lim)}"
        }
        for (idx in 0 until 100) {
            val within = rng.nextRange(50_000L) + 1L
            val count = rng.nextRange(8L).toInt()
            val raw = List(count) {
                val s = rng.nextRange(within + 400L) - 200L
                val e = s + rng.nextRange(10_000L) - 500L
                val sp = rng.nextRange(20L) * 5L
                TrackSpeedLimit(s, e, sp)
            }
            lines += "m$idx:${fmtLimits(CurveSpeedLimitEngine.merged(raw, within))}"
        }

        val q300 = quarterCase(300L, 30_159L)
        val e1Limits = CurveSpeedLimitEngine.limits(q300.p0, q300.p3, q300.curve, q300.length)
        val e2Limits = CurveSpeedLimitEngine.limits(
            CurveSpeedPlanPoint(0L, 0L),
            CurveSpeedPlanPoint(128_000L, 25_600L),
            CurveSpeedCurve.Cubic(CurveSpeedPlanPoint(64_000L, 0L), CurveSpeedPlanPoint(64_000L, 25_600L)),
            131_840L,
        )
        val net = CurveSpeedNetwork(
            listOf(
                CurveSpeedEdge(1L, 64_000L, emptyList()),
                CurveSpeedEdge(2L, 30_159L, e1Limits),
                CurveSpeedEdge(3L, 131_840L, e2Limits),
            ),
        )
        val runOut = net.speedLimits(
            from = InterlockingTraversal(1L, InterlockingDirection.FORWARD),
            offset = 12_800L,
            through = listOf(
                InterlockingTraversal(2L, InterlockingDirection.FORWARD),
                InterlockingTraversal(3L, InterlockingDirection.FORWARD),
            ),
            distance = 51_200L + 30_159L + 131_840L,
            trailing = 6_400L,
            below = 120L,
        )
        val runBack = net.speedLimits(
            from = InterlockingTraversal(3L, InterlockingDirection.BACKWARD),
            offset = 10_000L,
            through = listOf(
                InterlockingTraversal(2L, InterlockingDirection.BACKWARD),
                InterlockingTraversal(1L, InterlockingDirection.BACKWARD),
            ),
            distance = 121_840L + 30_159L + 50_000L,
            trailing = 8_000L,
        )
        lines += "runOut:${fmtLimits(runOut)}"
        lines += "runBack:${fmtLimits(runBack)}"

        assertEquals(
            "f77bb004fac53864a03669dcf97ca0664cd55038f830173d8c186091267557ac",
            sha256Hex(lines.joinToString("\n")),
        )
    }

    // endregion

    // region 2. DispatchPatternEngine

    @Test
    fun dispatchPatternJsonValidationStaggerGapsAndSaveFixtureV65() {
        assertEquals(2L..30L, DispatchPattern.STAGGER_RANGE)
        assertTrue(DispatchPattern.Even.isValid)
        assertTrue(DispatchPattern.FromBothEnds.isValid)
        assertTrue(DispatchPattern.Staggered(2L).isValid)
        assertTrue(DispatchPattern.Staggered(30L).isValid)
        assertFalse(DispatchPattern.Staggered(1L).isValid)
        assertFalse(DispatchPattern.Staggered(31L).isValid)
        assertNull(DispatchPattern.Even.staggerMinutes)
        assertEquals(5L, DispatchPattern.Staggered(5L).staggerMinutes)

        assertEquals("""{"kind":"even"}""", MultiRegionJson.encode(DispatchPattern.Even))
        assertEquals("""{"kind":"fromBothEnds"}""", MultiRegionJson.encode(DispatchPattern.FromBothEnds))
        assertEquals("""{"kind":"staggered","minutes":5}""", MultiRegionJson.encode(DispatchPattern.Staggered(5L)))
        for (p in listOf(DispatchPattern.Even, DispatchPattern.FromBothEnds, DispatchPattern.Staggered(5L), DispatchPattern.Staggered(31L))) {
            assertEquals(p, DispatchPattern.fromJson(MultiRegionJson.parse(MultiRegionJson.encode(p))))
        }
        for (bad in listOf(
            """{"kind":"evenly"}""",
            """{"kind":"even","minutes":5}""",
            """{"kind":"even","minutes":null}""",
            """{"kind":"fromBothEnds","minutes":5}""",
            """{"kind":"staggered"}""",
            """{"kind":"staggered","minutes":null}""",
        )) {
            assertThrows(bad, MultiRegionDecodingException::class.java) {
                DispatchPattern.fromJson(MultiRegionJson.parse(bad))
            }
        }

        assertEquals(DispatchPatStaggerGaps(2L, 10L), DispatchPatternEngine.staggerGaps(2L, 6L))
        assertEquals(DispatchPatStaggerGaps(2L, 10L), DispatchPatternEngine.staggerGaps(10L, 6L))
        assertEquals(DispatchPatStaggerGaps(2L, 10L), DispatchPatternEngine.staggerGaps(30L, 6L))
        assertEquals(DispatchPatStaggerGaps(6L, 6L), DispatchPatternEngine.staggerGaps(6L, 6L))

        // Overflow safety in timePlusMinutes
        assertNull(DispatchPatternEngine.timePlusMinutes(GameTime(Long.MAX_VALUE - 30L), 1L))
        assertNull(DispatchPatternEngine.timePlusMinutes(GameTime(0L), Long.MAX_VALUE))

        val save = MultiRegionJsonObject(
            MultiRegionJson.parse(
                StringsAndWiringTestSources.repositoryFile("SaveFixtures/v65-dispatch-pattern.json").readText(),
            ),
        )
        val world = MultiRegionJsonObject(save.value("world"))
        val line = MultiRegionJsonObject(world.list("lines") { it }.single())
        assertEquals(DispatchPattern.FromBothEnds, DispatchPattern.fromJson(line.value("dispatchPattern")))
        assertEquals(720L, line.long("endLastDispatch"))
    }

    @Test
    fun dispatchPatternMatchesSwift644GoldenDigests() {
        fun swiftPatternName(pattern: DispatchPattern): String = when (pattern) {
            DispatchPattern.Even -> "even"
            DispatchPattern.FromBothEnds -> "fromBothEnds"
            is DispatchPattern.Staggered -> "staggered(minutes: ${pattern.minutes})"
        }

        val patLines = mutableListOf<String>()
        for (m in listOf(0L, 1L, 2L, 3L, 5L, 6L, 7L, 10L, 15L, 25L, 30L, 31L)) {
            for (h in listOf(2L, 3L, 4L, 5L, 6L, 10L, 15L, 30L, 60L)) {
                val g = DispatchPatternEngine.staggerGaps(m, h)
                patLines += "sg:$m,$h=${g.short},${g.long}"
            }
        }
        val patterns = listOf(
            DispatchPattern.Even,
            DispatchPattern.FromBothEnds,
            DispatchPattern.Staggered(2L),
            DispatchPattern.Staggered(5L),
            DispatchPattern.Staggered(15L),
            DispatchPattern.Staggered(30L),
        )
        val streams = listOf(
            DispatchPatStream(0, null),
            DispatchPatStream(1, null),
            DispatchPatStream(0, DispatchPatRingDirection.INNER),
            DispatchPatStream(0, DispatchPatRingDirection.OUTER),
        )
        for (flex in listOf(false, true)) {
            val w = DispatchPatWorld(flexDispatch = flex)
            for (pat in patterns) {
                for (opens in listOf(false, true)) {
                    for (trainCount in 1..5) {
                        for (plannedTrains in listOf(1, 2, 3, 5)) {
                            for (headway in listOf(2L, 6L, 10L, 15L)) {
                                for (stream in streams) {
                                    val line = DispatchPatLine(
                                        id = 1L,
                                        stops = listOf(1L, 2L, 3L),
                                        trains = (1L..trainCount.toLong()).toList(),
                                        patterns = listOf(DispatchPatPattern(calls = listOf(0, 1), trains = listOf(9L), lastDispatch = GameTime(4L * 60L))),
                                        dispatchPattern = pat,
                                        lastDispatch = GameTime(10L * 60L),
                                        outerLastDispatch = GameTime(12L * 60L),
                                        endLastDispatch = GameTime(14L * 60L),
                                        opensPair = opens,
                                    )
                                    val planned = DispatchPatPlannedService(plannedTrains, headway)
                                    val active = DispatchPatternEngine.dispatchPattern(w, line, stream, planned)
                                    val nFirst = DispatchPatternEngine.nextDispatch(w, line, stream, DispatchEnd.FIRST, planned)?.seconds?.toString() ?: "nil"
                                    val nLast = DispatchPatternEngine.nextDispatch(w, line, stream, DispatchEnd.LAST, planned)?.seconds?.toString() ?: "nil"
                                    val dirStr = when (stream.direction) {
                                        DispatchPatRingDirection.INNER -> "inner"
                                        DispatchPatRingDirection.OUTER -> "outer"
                                        null -> "nil"
                                    }
                                    patLines += "dp:$flex,${swiftPatternName(pat)},$opens,$trainCount,$plannedTrains,$headway,${stream.service},$dirStr=${swiftPatternName(active)}|$nFirst|$nLast"
                                }
                            }
                        }
                    }
                }
            }
        }
        assertEquals(
            "c4a7a67e76b3e406656e7121925811d711301271ec14362195afa8544e21353d",
            sha256Hex(patLines.joinToString("\n")),
        )

        // trainToFarEnd 64 randomized worlds
        val farLines = mutableListOf<String>()
        val feRng = Lcg(0x0309_0309uL)
        for (idx in 0 until 64) {
            val flex = feRng.nextRange(5L) != 0L
            val tc = feRng.nextRange(2L) == 0L
            val pat = if (feRng.nextRange(6L) == 0L) DispatchPattern.Even else DispatchPattern.FromBothEnds
            val plannedCount = feRng.nextRange(5L).toInt() + 1
            val due = feRng.nextRange(5L) != 0L
            val trains = mutableListOf<DispatchPatTrain>()
            val readyMap = HashMap<Long, DispatchPatReadyTrip?>()
            val emptyOk = HashSet<Long>()
            val heldSet = HashSet<Long>()
            for (tid in 1L..4L) {
                val running = feRng.nextRange(3L) == 0L
                val train = if (running) {
                    val endSt = feRng.nextRange(3L) + 1L
                    DispatchPatTrain(id = tid, isRunning = true, timetableLastStation = endSt)
                } else {
                    val st = feRng.nextRange(3L) + 1L
                    DispatchPatTrain(id = tid, isRunning = false, stoppedAtStations = setOf(st))
                }
                trains += train
                val rMode = feRng.nextRange(4L)
                readyMap[tid] = when (rMode) {
                    0L -> null
                    else -> DispatchPatReadyTrip(hasDeadhead = rMode == 1L, fromLastCall = rMode == 2L)
                }
                if (feRng.nextRange(4L) != 0L) emptyOk += tid
                if (feRng.nextRange(3L) == 0L) heldSet += tid
            }
            val line = DispatchPatLine(
                id = 1L,
                stops = listOf(1L, 2L, 3L),
                trains = listOf(1L, 2L, 3L, 4L),
                dispatchPattern = pat,
            )
            val world = DispatchPatWorld(flexDispatch = flex, isTrafficControlEnabled = tc, trains = trains)
            val context = object : DispatchPatContext<String> {
                override fun plannedService(line: DispatchPatLine, service: Int, at: GameTime) =
                    DispatchPatPlannedService(plannedCount, 6L)

                override fun isDispatchDue(line: DispatchPatLine, stream: DispatchPatStream, at: GameTime, deadhead: Boolean) = due

                override fun readyTrip(train: DispatchPatTrain, line: DispatchPatLine, service: Int) = readyMap[train.id]

                override fun emptyRun(line: DispatchPatLine, train: DispatchPatTrain, to: List<Long>) =
                    if (train.id in emptyOk) "empty-${train.id}-${to.first()}" else null

                override fun isFirstDepartureHeld(train: DispatchPatTrain, trip: String, calling: List<Long>) =
                    train.id in heldSet
            }
            val sel = DispatchPatternEngine.trainToFarEnd(world, line, DispatchPatStream(0, null), GameTime(10L * 60L), context)
            farLines += "fe$idx:${sel?.let { "${it.index}:${it.trip}" } ?: "nil"}"
        }
        assertEquals(
            "71c99693cf8d7b118fd5d7b2b012bf601e7230ffc65fb5b85fc59142b0ce3476",
            sha256Hex(farLines.joinToString("\n")),
        )
    }

    // endregion

    // region 3. DispatchTierEngine

    @Test
    fun dispatchTierBoundariesMemoTurnbackAndSpreadOut() {
        val network = DispatchTierNetwork(
            listOf(
                DispatchTierEdge(1L, from = 1L, to = 2L, length = 256_000L),
                DispatchTierEdge(2L, from = 2L, to = 3L, length = 1_792_000L),
                DispatchTierEdge(3L, from = 3L, to = 4L, length = 64_000L),
                DispatchTierEdge(4L, from = 2L, to = 5L, length = 32_784L),
                DispatchTierEdge(5L, from = 5L, to = 6L, length = 1_726_464L),
                DispatchTierEdge(6L, from = 6L, to = 3L, length = 32_784L),
            ),
        )
        assertEquals(setOf(1L, 3L), network.singleTrack)

        fun simpleWorld(
            edge: Long,
            startOffset: Long,
            legLengths: List<Long>,
            isRing: Boolean = false,
            isHighSpeed: Boolean = false,
            runs: List<DispatchTierRun> = emptyList(),
            peakTarget: Long? = null,
        ): Pair<DispatchTierWorld, DispatchTierLine> {
            val stopCount = if (isRing) legLengths.size else legLengths.size + 1
            val line = DispatchTierLine(
                id = 1L,
                stops = (1L..stopCount.toLong()).toList(),
                trains = listOf(10L),
                runs = runs,
                isRing = isRing,
                isHighSpeed = isHighSpeed,
                peakTargetHeadwayMinutes = peakTarget,
            )
            var off = startOffset
            val legs = legLengths.map { d ->
                off += d
                DispatchTierLeg(DispatchTierPath(emptyList(), off, d))
            }
            val journey = DispatchTierJourney(
                isRing = isRing,
                start = DispatchTierPosition(InterlockingTraversal(edge, InterlockingDirection.FORWARD), startOffset),
                legs = legs,
            )
            return DispatchTierWorld(network, listOf(line), mapOf(1L to journey)) to line
        }

        // Stop spacing boundary: 127,999 -> SHORT, 128,000 -> MID
        val (wShort, lShort) = simpleWorld(2L, 100_000L, listOf(127_999L))
        assertEquals(DispatchTier.SHORT, DispatchTierEngine.dispatchTier(wShort, lShort))
        val (wMid, lMid) = simpleWorld(2L, 100_000L, listOf(128_000L))
        assertEquals(DispatchTier.MID, DispatchTierEngine.dispatchTier(wMid, lMid))

        // Single track 3 km boundary
        val (wSingleLong, lSingleLong) = simpleWorld(1L, 10_000L, listOf(192_000L))
        assertEquals(DispatchTier.LONG, DispatchTierEngine.dispatchTier(wSingleLong, lSingleLong))
        val (wSingleUnder, lSingleUnder) = simpleWorld(1L, 10_000L, listOf(191_999L))
        assertEquals(DispatchTierWay(1L, 191_999L, 191_999L, 191_999L), DispatchTierEngine.dispatchWay(wSingleUnder, lSingleUnder))
        assertEquals(DispatchTier.MID, DispatchTierEngine.dispatchTier(wSingleUnder, lSingleUnder))

        // High-speed overrides short; ring overrides mid
        val (wHsr, lHsr) = simpleWorld(2L, 100_000L, listOf(64_000L), isHighSpeed = true)
        assertEquals(DispatchTier.LONG, DispatchTierEngine.dispatchTier(wHsr, lHsr))
        val (wRing, lRing) = simpleWorld(2L, 100_000L, listOf(200_000L, 200_000L, 200_000L), isRing = true)
        assertEquals(DispatchTier.SHORT, DispatchTierEngine.dispatchTier(wRing, lRing))

        // No journey -> MID
        val noWayWorld = DispatchTierWorld(network, listOf(lShort), emptyMap())
        assertNull(DispatchTierEngine.dispatchWay(noWayWorld, lShort))
        assertEquals(DispatchTier.MID, DispatchTierEngine.dispatchTier(noWayWorld, lShort))

        // Intermediate turnback reverses head offset on edge 1
        val tbLine = DispatchTierLine(id = 2L, stops = listOf(1L, 2L, 3L))
        val tbJourney = DispatchTierJourney(
            isRing = false,
            start = DispatchTierPosition(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 50_000L),
            legs = listOf(
                DispatchTierLeg(DispatchTierPath(emptyList(), 150_000L, 100_000L)),
                // Turnback at offset 150_000 on edge 1 (length 256_000) -> backward offset 106_000, remaining 150_000
                DispatchTierLeg(DispatchTierPath(emptyList(), 206_000L, 100_000L)),
            ),
            intermediateTurnbacks = setOf(1),
        )
        val tbWorld = DispatchTierWorld(network, listOf(tbLine), mapOf(2L to tbJourney))
        assertEquals(DispatchTierWay(2L, 200_000L, 200_000L, 200_000L), DispatchTierEngine.dispatchWay(tbWorld, tbLine))
        assertEquals(DispatchTier.LONG, DispatchTierEngine.dispatchTier(tbWorld, tbLine))

        // Memo caching
        val memo = DispatchTierMemo()
        assertEquals(DispatchTier.SHORT, DispatchTierEngine.dispatchTier(wShort, lShort, memo))
        memo.lineShapes[lShort.id]!!.tier = DispatchTier.LONG
        assertEquals(DispatchTier.LONG, DispatchTierEngine.dispatchTier(wShort, lShort, memo))

        // singleHops boundary (64,000 -> false, 64,001 -> true) & isSpreadOut / isOnASpreadOutLine
        val hopNet = DispatchTierNetwork(
            listOf(
                DispatchTierEdge(1L, 1L, 2L, 64_000L),
                DispatchTierEdge(2L, 2L, 3L, 64_001L),
            ),
        )
        val runAt7 = listOf(
            DispatchTierRun(0, 2, listOf(DispatchTierRunTime(7 * 3600L, 7 * 3600L))),
            DispatchTierRun(0, 2, listOf(DispatchTierRunTime(7 * 3600L + 600L, 7 * 3600L + 600L))),
        )
        val hopLine = DispatchTierLine(id = 3L, stops = listOf(1L, 2L, 3L), trains = listOf(7L), runs = runAt7)
        val hopJourney = DispatchTierJourney(
            isRing = false,
            start = DispatchTierPosition(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 0L),
            legs = listOf(
                DispatchTierLeg(DispatchTierPath(listOf(InterlockingTraversal(1L, InterlockingDirection.FORWARD)), 64_000L, 64_000L)),
                DispatchTierLeg(DispatchTierPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), 64_001L, 64_001L)),
            ),
        )
        val hopWorld = DispatchTierWorld(hopNet, listOf(hopLine), mapOf(3L to hopJourney))
        assertEquals(listOf(false, true), DispatchTierEngine.singleHops(hopWorld, hopLine))
        assertTrue(DispatchTierEngine.isSpreadOut(hopWorld, hopLine))
        assertTrue(DispatchTierEngine.isOnASpreadOutLine(hopWorld, 7L))
        assertFalse(DispatchTierEngine.isOnASpreadOutLine(hopWorld, 999L))
    }

    @Test
    fun dispatchTierMatchesSwift644GoldenDigest() {
        val baseNet = DispatchTierNetwork(
            listOf(
                DispatchTierEdge(1L, 1L, 2L, 256_000L),
                DispatchTierEdge(2L, 2L, 3L, 1_792_000L),
                DispatchTierEdge(3L, 3L, 4L, 64_000L),
                DispatchTierEdge(4L, 2L, 5L, 32_784L),
                DispatchTierEdge(5L, 5L, 6L, 1_726_464L),
                DispatchTierEdge(6L, 6L, 3L, 32_784L),
                DispatchTierEdge(7L, 4L, 7L, 128_000L),
            ),
        )
        val tierLines = mutableListOf<String>()
        val tRng = Lcg(0x1821_1911uL)
        for (idx in 0 until 200) {
            val isRing = tRng.nextRange(6L) == 0L
            val isHighSpeed = tRng.nextRange(8L) == 0L
            val hasRuns = tRng.nextRange(3L) != 0L
            val stopCount = tRng.nextRange(3L).toInt() + 2
            val stops = (1L..stopCount.toLong()).toList()
            val runs = mutableListOf<DispatchTierRun>()
            if (hasRuns) {
                val rc = tRng.nextRange(10L).toInt() + 1
                repeat(rc) {
                    val from = if (tRng.nextRange(2L) == 0L) 0 else if (tRng.nextRange(2L) == 0L) stopCount - 1 else minOf(1, stopCount - 1)
                    val to = if (from == 0) stopCount - 1 else 0
                    val depMin = 400L + tRng.nextRange(160L)
                    val days = tRng.nextRange(127L).toInt() + 1
                    runs += DispatchTierRun(from, to, listOf(DispatchTierRunTime(depMin * 60L, depMin * 60L)), days)
                }
            }
            val peakTarget = if (tRng.nextRange(3L) == 0L) null else tRng.nextRange(15L) + 2L
            val line = DispatchTierLine(
                id = 1L,
                stops = stops,
                trains = listOf(1L),
                runs = runs,
                isRing = isRing,
                isHighSpeed = isHighSpeed,
                peakTargetHeadwayMinutes = peakTarget,
            )
            val noJourney = tRng.nextRange(10L) == 0L
            val journeys = HashMap<Long, DispatchTierJourney?>()
            if (!noJourney) {
                val startOnE1 = tRng.nextRange(2L) == 0L
                val startEdge = if (startOnE1) 1L else 2L
                val startOffset = tRng.nextRange(if (startOnE1) 200_000L else 1_000_000L)
                val legs = mutableListOf<DispatchTierLeg>()
                val legCount = if (isRing) stopCount else stopCount - 1
                var curEdge = startEdge
                var curOff = startOffset
                for (legIdx in 0 until legCount) {
                    if (curEdge == 1L && legIdx == 0 && tRng.nextRange(2L) == 0L) {
                        val toEnd = 256_000L - curOff
                        val onE2 = tRng.nextRange(1_500_000L) + 1_000L
                        legs += DispatchTierLeg(
                            DispatchTierPath(listOf(InterlockingTraversal(2L, InterlockingDirection.FORWARD)), onE2, toEnd + onE2),
                        )
                        curEdge = 2L
                        curOff = onE2
                    } else if (curEdge == 2L && tRng.nextRange(3L) == 0L) {
                        val toEnd = 1_792_000L - curOff
                        val onE3 = tRng.nextRange(60_000L) + 1_000L
                        legs += DispatchTierLeg(
                            DispatchTierPath(listOf(InterlockingTraversal(3L, InterlockingDirection.FORWARD)), onE3, toEnd + onE3),
                        )
                        curEdge = 3L
                        curOff = onE3
                    } else if (curEdge == 3L && tRng.nextRange(2L) == 0L) {
                        val toEnd = 64_000L - curOff
                        val onE7 = tRng.nextRange(120_000L) + 1_000L
                        legs += DispatchTierLeg(
                            DispatchTierPath(listOf(InterlockingTraversal(7L, InterlockingDirection.FORWARD)), onE7, toEnd + onE7),
                        )
                        curEdge = 7L
                        curOff = onE7
                    } else {
                        val edgeLen = baseNet.edge(curEdge)!!.length
                        val rem = maxOf(1L, edgeLen - curOff)
                        val dist = minOf(rem, tRng.nextRange(400_000L) + 1L)
                        val nextOff = curOff + dist
                        legs += DispatchTierLeg(
                            DispatchTierPath(emptyList(), if (nextOff == edgeLen) null else nextOff, dist),
                        )
                        curOff = nextOff
                    }
                }
                journeys[1L] = DispatchTierJourney(
                    isRing = isRing,
                    start = DispatchTierPosition(InterlockingTraversal(startEdge, InterlockingDirection.FORWARD), startOffset),
                    legs = legs,
                )
            }
            val w = DispatchTierWorld(baseNet, listOf(line), journeys)
            val memo = DispatchTierMemo()
            val way = DispatchTierEngine.dispatchWay(w, line, memo)
            val tier = DispatchTierEngine.dispatchTier(w, line, memo)
            val hops = DispatchTierEngine.singleHops(w, line, memo)
            val spread = DispatchTierEngine.isSpreadOut(w, line, memo)
            val sparse = DispatchTierEngine.isSparseAtPeak(line)
            val onSpread = DispatchTierEngine.isOnASpreadOutLine(w, 1L, DispatchTierMemo())
            val wayStr = way?.let { "${it.legs}/${it.length}/${it.single}/${it.longestSingle}" } ?: "nil"
            val tierStr = when (tier) {
                DispatchTier.SHORT -> "short"
                DispatchTier.MID -> "mid"
                DispatchTier.LONG -> "long"
            }
            tierLines += "t$idx:$wayStr|$tierStr|${hops.joinToString("") { if (it) "1" else "0" }}|$spread|$sparse|$onSpread"
        }
        assertEquals(
            "f599257dfd66fb8ba0a95115008092f5891bb7a5b8fac8cb73b430bf2c20f760",
            sha256Hex(tierLines.joinToString("\n")),
        )
    }

    // endregion

    // region 4. DoorCrowdingEngine

    @Test
    fun doorCrowdingHandWorkedValuesWorldToggleFreightAndSaveFixtureV44() {
        assertEquals(1_100L, DoorCrowdingEngine.LIMIT)
        assertEquals(1_500L, DoorCrowdingEngine.COEFFICIENT)
        assertEquals(4_000L, DoorCrowdingEngine.DEFAULT_STATION_CAPACITY)

        assertEquals(1_000L, DoorCrowdingEngine.multiplier(0L))
        assertEquals(1_000L, DoorCrowdingEngine.multiplier(75L))
        assertEquals(1_012L, DoorCrowdingEngine.multiplier(300L))
        assertEquals(1_093L, DoorCrowdingEngine.multiplier(500L))
        assertEquals(1_613L, DoorCrowdingEngine.multiplier(800L))
        assertEquals(2_500L, DoorCrowdingEngine.multiplier(1_000L))
        assertEquals(3_196L, DoorCrowdingEngine.multiplier(1_100L))
        assertEquals(3_196L, DoorCrowdingEngine.multiplier(5_000L))
        assertEquals(1_000L, DoorCrowdingEngine.multiplier(-40L))
        assertEquals(2_153L, DoorCrowdingEngine.multiplier(937L))
        assertEquals(1_472L, DoorCrowdingEngine.multiplier(750L))

        assertEquals(38L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 0L))
        assertEquals(41L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 500L))
        assertEquals(61L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 800L))
        assertEquals(81L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 937L))
        assertEquals(94L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 1_000L))
        assertEquals(120L, DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 1_100L))
        assertEquals(65L, DoorCrowdingEngine.exchangeSeconds(352L, rate = 8L, crowd = 750L))
        assertEquals(0L, DoorCrowdingEngine.exchangeSeconds(0L, rate = 8L, crowd = 1_100L))
        assertEquals(8L, DoorCrowdingEngine.exchangeSeconds(3L, rate = 1L, crowd = 1_000L))
        assertThrows(IllegalArgumentException::class.java) {
            DoorCrowdingEngine.exchangeSeconds(10L, rate = 0L, crowd = 500L)
        }

        // World toggle and freight exemption
        val offWorld = DoorCrowdWorld(
            doorCrowding = false,
            trains = listOf(
                DoorCrowdTrain(1L, ratedCapacity = 320L, riderCount = 300L),
                DoorCrowdTrain(2L, ratedCapacity = 320L, riderCount = 0L),
            ),
            lines = listOf(
                DoorCrowdLine(1L, setOf(1L), isFreight = false),
                DoorCrowdLine(2L, setOf(2L), isFreight = true),
            ),
            stations = listOf(
                DoorCrowdStation(1L, waitingCount = 2_000L, capacity = 4_000L),
                DoorCrowdStation(2L, waitingCount = 3_000L, capacity = 8_000L),
            ),
        )
        assertSame(offWorld, DoorCrowdingEngine.setDoorCrowding(offWorld, false))
        assertEquals(0L, DoorCrowdingEngine.doorCrowd(offWorld, 1L, 1L))
        val onWorld = DoorCrowdingEngine.setDoorCrowding(offWorld, true)
        assertTrue(onWorld.doorCrowding)
        assertEquals(937L, DoorCrowdingEngine.doorCrowd(onWorld, 1L, 1L))
        assertEquals(0L, DoorCrowdingEngine.doorCrowd(onWorld, 2L, 1L))
        assertEquals(0L, DoorCrowdingEngine.doorCrowd(onWorld, 99L, 1L))

        // SaveFixture v44 verification: 300 riders of 320 rated -> crowd 937 -> 81 s exchange -> 142 + 81 = 223
        val save = MultiRegionJsonObject(
            MultiRegionJson.parse(
                StringsAndWiringTestSources.repositoryFile("SaveFixtures/v44-door-crowding.json").readText(),
            ),
        )
        val worldObj = MultiRegionJsonObject(save.value("world"))
        assertTrue(worldObj.bool("doorCrowding"))
        val trainOne = MultiRegionJsonObject(worldObj.list("trains") { it }.first())
        val times = ServiceDwellTimes.fromJson(trainOne.value("times"))
        assertEquals(GameTime(134L), times.arrival)
        assertEquals(
            GameTime(134L + ServiceDwellEngine.DOOR_OPENING + DoorCrowdingEngine.exchangeSeconds(300L, rate = 8L, crowd = 937L)),
            times.exchangeEnd,
        )
    }

    @Test
    fun doorCrowdingMatchesSwift644GoldenDigest() {
        val doorLines = mutableListOf<String>()
        for (c in -100L..1_300L) {
            doorLines += "m:$c=${DoorCrowdingEngine.multiplier(c)}"
        }
        val dRng = Lcg(0x0169_0169uL)
        for (idx in 0 until 500) {
            val riders = dRng.nextRange(2_000L) - 50L
            val rated = dRng.nextRange(1_500L)
            val waiting = dRng.nextRange(10_000L) - 50L
            val holds = dRng.nextRange(8_000L)
            val c = DoorCrowdingEngine.crowd(riders, rated, waiting, holds)
            val rate = dRng.nextRange(200L) + 1L
            val count = dRng.nextRange(5_000L) - 10L
            val secs = DoorCrowdingEngine.exchangeSeconds(count, rate, c)
            doorLines += "d$idx:$c,$secs"
        }
        val ovf = DoorCrowdingEngine.exchangeSeconds(Long.MAX_VALUE / 2L, 8L, 1_100L)
        assertEquals(576_460_752_303_423_488L, ovf)
        doorLines += "ovf:$ovf"
        assertEquals(
            "5c67256d1840498c45727538e6cdd5e5519aa91030b76ddfff79a772c2cb9591",
            sha256Hex(doorLines.joinToString("\n")),
        )
    }

    // endregion

    // region 5. ServiceDwellEngine

    @Test
    fun serviceDwellConstantsJsonFitsLatestAndLateness() {
        assertEquals(36L, ServiceDwellEngine.MINIMUM)
        assertEquals(42L, ServiceDwellEngine.TERMINAL_MINIMUM)
        assertEquals(8L, ServiceDwellEngine.DOOR_OPENING)
        assertEquals(9L, ServiceDwellEngine.DOOR_CLOSING)
        assertEquals(36L, ServiceDwellEngine.minimumDwell(isTerminal = false))
        assertEquals(42L, ServiceDwellEngine.minimumDwell(isTerminal = true))
        assertEquals(8L, ServiceDwellEngine.passengersPerSecond(cars = 1))
        assertEquals(48L, ServiceDwellEngine.passengersPerSecond(cars = 6))
        assertEquals(0L, ServiceDwellEngine.exchangeSeconds(0L, cars = 1))
        assertEquals(1L, ServiceDwellEngine.exchangeSeconds(1L, cars = 1))
        assertEquals(1L, ServiceDwellEngine.exchangeSeconds(8L, cars = 1))
        assertEquals(2L, ServiceDwellEngine.exchangeSeconds(9L, cars = 1))
        assertEquals(44L, ServiceDwellEngine.exchangeSeconds(352L, cars = 1))
        assertEquals(44L, ServiceDwellEngine.exchangeSeconds(2_112L, cars = 6))

        // ServiceTimes JSON round-trip & null rejection
        assertEquals("""{"arrival":5}""", MultiRegionJson.encode(ServiceDwellTimes(GameTime(5L))))
        assertEquals(
            """{"arrival":5,"closing":40,"departure":2,"exchangeEnd":13}""",
            MultiRegionJson.encode(
                ServiceDwellTimes(GameTime(5L), GameTime(13L), GameTime(40L), GameTime(2L)),
            ),
        )
        for (bad in listOf(
            """{}""",
            """{"arrival":null}""",
            """{"arrival":5,"closing":null}""",
            """{"arrival":5,"exchangeEnd":"13"}""",
            """{"arrival":5,"run":{"start":10,"length":0,"seconds":10}}""",
            """{"arrival":5,"run":{"start":10,"length":100,"seconds":0}}""",
            """{"arrival":5,"run":{"start":10,"length":100,"seconds":10,"limits":null}}""",
            """{"arrival":5,"run":{"start":10,"length":100,"seconds":10,"limits":[{"start":0,"end":101,"speed":50}]}}""",
        )) {
            assertThrows(bad, MultiRegionDecodingException::class.java) {
                ServiceDwellTimes.fromJson(MultiRegionJson.parse(bad))
            }
        }

        // Overflow safety in fits and latest(throwing:)
        val nearMax = ServiceDwellTimes(arrival = GameTime(Long.MAX_VALUE - 4L), exchangeEnd = GameTime(Long.MAX_VALUE))
        assertFalse(nearMax.fits(ServiceDwellExecution.WaitingAtStop(0)))
        val nearMinRun = ServiceDwellTimes(
            arrival = GameTime(Long.MIN_VALUE),
            departure = GameTime(Long.MIN_VALUE),
            run = ServiceDwellRun(start = GameTime(Long.MIN_VALUE + 2L), length = 100L, seconds = 10L),
        )
        assertEquals(GameTime(Long.MIN_VALUE + 2L), nearMinRun.latest(throwing = 4L))
    }

    @Test
    fun serviceDwellMatchesSwift644GoldenDigest() {
        val dwellLines = mutableListOf<String>()
        dwellLines += "consts:${ServiceDwellEngine.MINIMUM},${ServiceDwellEngine.TERMINAL_MINIMUM},${ServiceDwellEngine.DOOR_OPENING},${ServiceDwellEngine.DOOR_CLOSING},${ServiceDwellEngine.PASSENGERS_PER_DOOR_PER_SECOND},${ServiceDwellEngine.DOORS_PER_CAR}"
        for (cars in 1..16) {
            for (count in listOf(0L, 1L, 7L, 8L, 9L, 48L, 300L, 352L, 2_112L)) {
                dwellLines += "ex:$cars,$count=${ServiceDwellEngine.exchangeSeconds(count, cars)}"
            }
        }
        val gapPairs = listOf(
            0L to 0L, 10L to 50L, 50L to 10L, -100L to 100L, Long.MIN_VALUE to 0L, 0L to Long.MIN_VALUE,
            Long.MIN_VALUE to 1L, 1L to Long.MIN_VALUE, Long.MAX_VALUE to -1L, -1L to Long.MAX_VALUE,
            Long.MIN_VALUE to Long.MIN_VALUE, Long.MAX_VALUE to Long.MAX_VALUE,
        )
        for ((a, b) in gapPairs) {
            dwellLines += "gap:$a,$b=${ServiceDwellEngine.gap(GameTime(a), GameTime(b))}"
        }
        val sRng = Lcg(0x0039_0039uL)
        val stops = listOf(
            ServiceDwellStop(1L, GameTime(0L), GameTime(60L)),
            ServiceDwellStop(2L, GameTime(180L), GameTime(240L)),
            ServiceDwellStop(3L, GameTime(400L), GameTime(460L)),
        )
        for (idx in 0 until 200) {
            val period = if (sRng.nextRange(2L) == 0L) 600L else null
            val cycle = if (period != null) sRng.nextRange(4L) else 0L
            val stopIdx = sRng.nextRange(3L).toInt()
            val isWaiting = sRng.nextRange(2L) == 0L
            val exec: ServiceDwellExecution = if (isWaiting) {
                ServiceDwellExecution.WaitingAtStop(stopIdx, cycle)
            } else {
                ServiceDwellExecution.TravellingToStop(stopIdx, cycle)
            }
            val arr = GameTime(sRng.nextRange(3_000L) - 200L)
            val exEnd = if (sRng.nextRange(2L) == 0L) GameTime(arr.seconds + sRng.nextRange(60L) - 5L) else null
            val closing = if (sRng.nextRange(2L) == 0L) GameTime(arr.seconds + sRng.nextRange(100L)) else null
            val dep = if (sRng.nextRange(2L) == 0L) GameTime(arr.seconds + sRng.nextRange(120L) - 40L) else null
            val run = if (sRng.nextRange(2L) == 0L) {
                ServiceDwellRun(GameTime((dep?.seconds ?: arr.seconds) + sRng.nextRange(20L) - 5L), 2_048L, 120L)
            } else {
                null
            }
            val times = ServiceDwellTimes(arr, exEnd, closing, dep, run)
            val now = GameTime(sRng.nextRange(3_000L) - 100L)
            val world = ServiceDwellWorld(
                now = now,
                trains = listOf(ServiceDwellTrain(1L, stops, period, exec, times)),
            )
            val fits = times.fits(exec)
            val lat = ServiceDwellEngine.lateness(world, 1L)?.toString() ?: "nil"
            val latest0 = times.latest.seconds
            val latest4 = times.latest(throwing = 4L).seconds
            dwellLines += "s$idx:$fits|$lat|$latest0|$latest4"
        }
        assertEquals(
            "6b30f2488036a0ac8e64702fee2d3626a68c6704ba5e944c4b2dec8ea0a12b2e",
            sha256Hex(dwellLines.joinToString("\n")),
        )
    }

    // endregion

    // region 6. FlexDispatchEngine

    @Test
    fun flexDispatchToggleOutlookNearerTieAndSaveFixtureV45() {
        val base = FlexDispWorld(
            flexDispatch = false,
            stations = listOf(
                FlexDispStation(1L, 0L, 0L),
                FlexDispStation(2L, 2_000L, 0L),
                FlexDispStation(3L, 4_000L, 0L),
            ),
            lines = listOf(
                FlexDispLine(id = 1L, stops = listOf(1L, 2L, 3L), trains = listOf(1L), deadheadDistance = 2_048L),
            ),
            trains = listOf(
                FlexDispTrain(id = 1L, isRunning = true, timetableLastStation = 2L),
            ),
        )
        assertSame(base, FlexDispatchEngine.setFlexDispatch(base, false))
        assertEquals(emptyList<TrainDispatchOutlook>(), FlexDispatchEngine.lineDispatchOutlook(base, 1L))
        assertEquals(2_048L, FlexDispatchEngine.lineDeadheadDistance(base, 1L))
        assertNull(FlexDispatchEngine.lineDeadheadDistance(base, 99L))

        val enabled = FlexDispatchEngine.setFlexDispatch(base, true)
        // Station 2 is equidistant from 1 and 3: first among equals -> station 1
        assertEquals(
            listOf(TrainDispatchOutlook(1L, isRunning = true, plan = TrainDispatchPlan.RunsEmpty(to = 1L))),
            FlexDispatchEngine.lineDispatchOutlook(enabled, 1L),
        )

        val save = MultiRegionJsonObject(
            MultiRegionJson.parse(
                StringsAndWiringTestSources.repositoryFile("SaveFixtures/v45-flex-dispatch.json").readText(),
            ),
        )
        val worldObj = MultiRegionJsonObject(save.value("world"))
        assertTrue(worldObj.bool("flexDispatch"))
        val savedLine = MultiRegionJsonObject(worldObj.list("lines") { it }.single())
        assertEquals(2_048L, savedLine.long("deadheadDistance"))
    }

    @Test
    fun flexDispatchMatchesSwift644GoldenDigest() {
        val flexLines = mutableListOf<String>()
        val fRng = Lcg(0x0172_0172uL)
        for (idx in 0 until 100) {
            val flexDispatch = fRng.nextRange(6L) != 0L
            val stations = (1L..5L).map { i ->
                FlexDispStation(i, fRng.nextRange(20_000L), fRng.nextRange(20_000L))
            }
            val isRing = fRng.nextRange(4L) == 0L
            val hasRuns = fRng.nextRange(7L) == 0L
            val patterns = if (!isRing) listOf(FlexDispPattern(listOf(1, 2, 3), listOf(1L, 4L))) else emptyList()
            val deadheadDistance = fRng.nextRange(100_000L)
            val line = FlexDispLine(
                id = 1L,
                stops = listOf(1L, 2L, 3L, 4L),
                trains = listOf(2L, 5L),
                patterns = patterns,
                isRing = isRing,
                hasRuns = hasRuns,
                deadheadDistance = deadheadDistance,
            )
            val trains = listOf(1L, 2L, 4L, 5L).map { tid ->
                when (fRng.nextRange(4L)) {
                    0L -> {
                        val endSt = if (fRng.nextRange(6L) != 0L) fRng.nextRange(5L) + 1L else null
                        FlexDispTrain(id = tid, isRunning = true, isPlaced = true, timetableLastStation = endSt)
                    }

                    1L -> FlexDispTrain(id = tid, isRunning = false, isPlaced = false)

                    else -> {
                        val stopped = if (fRng.nextRange(3L) != 0L) setOf(fRng.nextRange(5L) + 1L) else emptySet()
                        FlexDispTrain(id = tid, isRunning = false, isPlaced = true, stoppedAtStations = stopped)
                    }
                }
            }
            val world = FlexDispWorld(flexDispatch, stations, listOf(line), trains)
            val outlook = FlexDispatchEngine.lineDispatchOutlook(world, 1L) { ln, service, train ->
                val calls = ln.calls(service)
                if ((train.id + idx.toLong()) % 3L == 0L) null else ln.stops[if (train.id % 2L == 0L) calls.first() else calls.last()]
            }
            val desc = outlook.joinToString(",") { o ->
                val p = when (val plan = o.plan) {
                    TrainDispatchPlan.FromFirstStop -> "F"
                    TrainDispatchPlan.FromLastStop -> "L"
                    is TrainDispatchPlan.RunsEmpty -> "E(${plan.to})"
                    TrainDispatchPlan.Stranded -> "S"
                }
                "${o.train}:${if (o.isRunning) 1 else 0}:$p"
            }
            flexLines += "f$idx:$desc|${FlexDispatchEngine.lineDeadheadDistance(world, 1L) ?: -1L}"
        }
        assertEquals(
            "c2cf5a36e8557c3c9c8b2f7d1c5da757b8caf3a6056f8a0d6c11a5798d84f5b3",
            sha256Hex(flexLines.joinToString("\n")),
        )
    }

    // endregion

    // region Cross-platform source locks, constants and pure-integer guards

    @Test
    fun constantsMatchUnmodifiedSwiftSources() {
        val curve = swiftSource("CurveSpeedLimit.swift")
        assertTrue(curve.contains("kmhSquaredPerMetre: Int64 = 1940"))
        assertTrue(curve.contains("step: Int64 = 5"))
        assertTrue(curve.contains("lowest: Int64 = 15"))
        assertTrue(curve.contains("highest: Int64 = 400"))
        assertTrue(curve.contains("steps: Int64 = 64"))
        assertTrue(curve.contains("stretches: Int64 = 8"))
        assertTrue(curve.contains("smoothing: Int64 = 100 * WorldCoordinate.unitsPerMetre"))

        val pattern = swiftSource("DispatchPattern.swift")
        assertTrue(pattern.contains("staggerRange: ClosedRange<Int64> = ServiceLine.minimumHeadwayMinutes...30"))

        val tier = swiftSource("DispatchTier.swift")
        assertTrue(tier.contains("shortStopSpacing: Int64 = 2_000 * WorldCoordinate.unitsPerMetre"))
        assertTrue(tier.contains("longStopSpacing: Int64 = 5_000 * WorldCoordinate.unitsPerMetre"))
        assertTrue(tier.contains("sparseHeadway: Int64 = 10 * GameTime.secondsPerMinute"))
        assertTrue(tier.contains("singleStretch: Int64 = 3_000 * WorldCoordinate.unitsPerMetre"))
        assertTrue(tier.contains("singlePerMille: Int64 = 100"))
        assertTrue(tier.contains("singleHopTrack: Int64 = 1_000 * WorldCoordinate.unitsPerMetre"))

        val door = swiftSource("DoorCrowding.swift")
        assertTrue(door.contains("limit: Int64 = 1_100"))
        assertTrue(door.contains("coefficient: Int64 = 1_500"))

        val dwell = swiftSource("ServiceDwell.swift")
        assertTrue(dwell.contains("doorsPerCar: Int64 = 4"))
    }

    /**
     * Locks all six Swift source files without `//` comments or whitespace:
     * when any Swift rule changes, port it to Kotlin first, then update its lock.
     */
    @Test
    fun allSixSwiftSourceFilesMatchPortedLocks() {
        val expected = mapOf(
            "CurveSpeedLimit.swift" to "7a625749f15166505718a54fc4dcdefe6a8a17377b33ab95f47fd7a21ab75c9f",
            "DispatchPattern.swift" to "02e150944c94ceff6aedc6d7daa4ae7918f20241b516b95f84f7bf5034f8a56d",
            "DispatchTier.swift" to "bb4d76b206bf3317d78680a1c902e3e76fa249adf282fd8f33b4a75530803d8e",
            "DoorCrowding.swift" to "205d6617f1839b82d99427a3b634b6f42dfd910542b886d434d6ba450f733d77",
            "ServiceDwell.swift" to "d926818d15f99a9897f764db178238979867c70359f8b555ac3e0fc33b54f83c",
            "FlexDispatch.swift" to "146bbd65639cef9e061228501931fcae5a27f5a5f61840f5d9995de22fc716bf",
        )
        for ((file, expectedHash) in expected) {
            val stripped = swiftSource(file).replace(Regex("//.*"), "").replace(Regex("\\s+"), "")
            val actualHash = sha256Hex(stripped)
            assertEquals("$file changed: carry the change over to Kotlin, then update this lock", expectedHash, actualHash)
        }
    }

    @Test
    fun allSixEnginesAreWholeNumberPureKotlin() {
        val engineFiles = listOf(
            "CurveSpeedLimitEngine.kt",
            "DispatchPatternEngine.kt",
            "DispatchTierEngine.kt",
            "DoorCrowdingEngine.kt",
            "ServiceDwellEngine.kt",
            "FlexDispatchEngine.kt",
        )
        val floatPattern = Regex("""\b(Float|Double)\b|\b\d[\d_]*\.\d""")
        for (file in engineFiles) {
            val code = StringsAndWiringTestSources.source(file)
                .replace(Regex("(?s)/\\*.*?\\*/"), " ")
                .replace(Regex("//.*"), " ")
            assertEquals("$file must not use floating point", emptyList<String>(), floatPattern.findAll(code).map { it.value }.toList())
        }
    }

    // endregion
}
