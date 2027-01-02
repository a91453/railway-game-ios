package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.security.MessageDigest

/**
 * Decision 2195: Android 1:1 ports of six GameCore `Railway/` and `World/`
 * pure rule engines:
 *
 * - `Sources/GameCore/Railway/WorldDeparture.swift` -> [WorldDepartureEngine]
 * - `Sources/GameCore/Railway/WorldDispatch.swift` -> [WorldDispatchEngine]
 * - `Sources/GameCore/Railway/WorldMovement.swift` -> [WorldMovementEngine]
 * - `Sources/GameCore/World/LegacyGrid.swift` -> [LegacyGridEngine]
 * - `Sources/GameCore/World/MultiRegionContracts.swift` -> [MultiRegionContractsEngine]
 * - `Sources/GameCore/World/SavedGame.swift` -> [SavedGameEngine]
 *
 * Verifies:
 * 1. SHA-256 source locks on all 6 Swift originals, constants/enums/schema
 *    checks, zero top-level symbol collision guard, and JDK 17 determinism;
 * 2. Six Swift 6.4.4 golden sweeps (2,139 lines total) generated from the
 *    unmodified `Sources/GameCore/` matching line-for-line in count and
 *    SHA-256, plus 15 real `SaveFixtures/` envelope/bounds checks;
 * 3. Targeted edge-case unit tests covering every branch and boundary across
 *    all 6 engines.
 */
class WorldSimAndSaveEnginesTest {
    private class SplitMix64(private var state: ULong) {
        fun next(): ULong {
            state += 0x9E37_79B9_7F4A_7C15uL
            var z = state
            z = (z xor (z shr 30)) * 0xBF58_476D_1CE4_E5B9uL
            z = (z xor (z shr 27)) * 0x94D0_49BB_1331_11EBuL
            return z xor (z shr 31)
        }

        fun nextLong(first: Long, last: Long): Long {
            val span = (last - first).toULong()
            if (span == ULong.MAX_VALUE) return next().toLong()
            val pick = next() % (span + 1uL)
            return first + pick.toLong()
        }

        fun nextInt(first: Int, last: Int): Int = nextLong(first.toLong(), last.toLong()).toInt()

        fun nextBool(): Boolean = (next() and 1uL) == 1uL
    }

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GameCore/$path").readText()

    private fun fixture(name: String): String =
        StringsAndWiringTestSources.repositoryFile("SaveFixtures/$name").readText()

    private fun sha256(text: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest(text.encodeToByteArray())
            .joinToString("") { "%02x".format(it) }

    private fun bare(source: String): String =
        source.replace(Regex("//.*"), "").replace(Regex("\\s+"), "")

    private fun fmtExec(exec: ServiceDwellExecution?): String = when (exec) {
        null -> "none"
        is ServiceDwellExecution.WaitingAtStop -> "wait:${exec.stop}:${exec.cycle}"
        is ServiceDwellExecution.TravellingToStop -> "travel:${exec.stop}:${exec.cycle}"
    }

    // region 1. Source locks, constants, zero-collision & determinism guards

    @Test
    fun swiftSourcesMatchLockedSha256() {
        val locks = linkedMapOf(
            "Railway/WorldDeparture.swift" to "ffda9f7dc7db77531561349b3f593e60132180b411d7fb1d6a656bf37138221e",
            "Railway/WorldDispatch.swift" to "9e62bd2a38ece4013f02a50bab393a09d20396c19e023cde9e223d05f04c30bd",
            "Railway/WorldMovement.swift" to "9ec776e108a776b808a358e3e340048224baa58b93425678127e522afe8447b8",
            "World/LegacyGrid.swift" to "3f9ea3aa5f1ceb03fab3dc87a1e0e6ca2c4e7e39e40f8220a9fbfe512bd769bd",
            "World/MultiRegionContracts.swift" to "4769edef2f7aba42a0c3335d11ffaef0e4415c76156fd5aec955d18a7d7ecdf3",
            "World/SavedGame.swift" to "5d83fbaa80398ebb8ad5054bfcf9c684d256bae271036cf9e01a4e2e341db56d",
        )
        for ((path, expected) in locks) {
            assertEquals(
                "$path changed: update Kotlin port before updating lock",
                expected,
                sha256(bare(swift(path))),
            )
        }
    }

    @Test
    fun constantsAndSchemasMatchSwiftSources() {
        val legacy = swift("World/LegacyGrid.swift")
        assertTrue(legacy.contains("static let tileLength: Int64 = 1_024"))
        assertTrue(legacy.contains("static let maximumTiles = 1_024"))
        assertEquals(1_024L, LegacyGridEngine.TILE_LENGTH)
        assertEquals(1_024, LegacyGridEngine.MAXIMUM_TILES)

        val saved = swift("World/SavedGame.swift")
        assertTrue(saved.contains("public static let currentVersion = 131"))
        assertEquals(131, SavedGameEngine.CURRENT_VERSION)
        assertTrue(saved.contains("version < 76 ? 3 : 1"))
        assertTrue(saved.contains("madeBeforeSpacing: version < 5"))
        assertTrue(saved.contains("if version == 72 { world.seedBoughtTilesRoads() }"))
        assertTrue(saved.contains("if version < 76 { world.convertHighSpeedFaresToNewTaiwanDollars() }"))
        assertTrue(saved.contains("if version < 105 { world.reclassifyNightMarkets() }"))
        assertTrue(saved.contains("if version < 106 { world.reclassifySightKinds() }"))
        assertTrue(saved.contains("if version < 107 { world.reclassifyHarbours() }"))
        assertTrue(saved.contains("if version < 112 { world.layGuideways() }"))
        assertTrue(saved.contains("if version < 114 { world.layGauges() }"))

        val contracts = swift("World/MultiRegionContracts.swift")
        fun enumCases(header: String): List<String> =
            Regex("""^\s*case\s+(\w+)(?:\s*=\s*"([^"]+)")?""", RegexOption.MULTILINE)
                .findAll(contracts.substringAfter(header).substringBefore("\n}"))
                .map { m -> m.groupValues[2].ifEmpty { m.groupValues[1] } }
                .toList()
        assertEquals(
            enumCases("public enum ServicePeriod: String"),
            MultiRegionContractsEngine.ServicePeriod.entries.map { it.rawValue },
        )
        assertEquals(
            listOf("up", "down"),
            MultiRegionContractsEngine.PortalHandover.Direction.entries.map { it.rawValue },
        )
        assertEquals(2_000L, MultiRegionContractsEngine.MAXIMUM_SPEED_KMH)
        assertEquals(5, MultiRegionContractsEngine.BorderPortalCatalog.all.size)
        assertEquals(
            listOf(
                "portal-kanmon",
                "portal-sanyo-kansai",
                "portal-tokaido-central",
                "portal-tokaido-east",
                "portal-hokuriku-south",
            ),
            MultiRegionContractsEngine.BorderPortalCatalog.all.map { it.id },
        )
    }

    @Test
    fun eachNewEngineDeclaresSingleTopLevelObjectAndUsesDeterministicApis() {
        val engineFiles = listOf(
            "WorldDepartureEngine.kt" to "WorldDepartureEngine",
            "WorldDispatchEngine.kt" to "WorldDispatchEngine",
            "WorldMovementEngine.kt" to "WorldMovementEngine",
            "LegacyGridEngine.kt" to "LegacyGridEngine",
            "MultiRegionContractsEngine.kt" to "MultiRegionContractsEngine",
            "SavedGameEngine.kt" to "SavedGameEngine",
        )
        val topLevelDecl = Regex(
            """^(?:public |internal |private )?(?:sealed |data |enum |value )?(?:class|interface|object|fun|val|var|typealias)\s+(\w+)""",
            RegexOption.MULTILINE,
        )
        val forbiddenApis = listOf("BreakIterator", "java.time", "Locale.", "Double", "Float")
        for ((file, expectedObject) in engineFiles) {
            val text = StringsAndWiringTestSources.source(file)
            val decls = topLevelDecl.findAll(text).map { it.groupValues[1] }.toList()
            assertEquals("$file must declare only $expectedObject at top level", listOf(expectedObject), decls)
            for (api in forbiddenApis) {
                assertFalse("$file must not reference $api", text.contains(api))
            }
        }
    }

    // endregion

    // region 2. Swift 6.4.4 golden sweeps (all 6 files, 2,139 lines)

    @Test
    fun goldenSweepG1LegacyGridMatchesSwift644() {
        val lines = ArrayList<String>(300)
        lines += "const|tileLength=${LegacyGridEngine.TILE_LENGTH}|maximumTiles=${LegacyGridEngine.MAXIMUM_TILES}"

        val rng = SplitMix64(0x2195_0001uL)
        val extremeVals = longArrayOf(
            Long.MIN_VALUE, Long.MIN_VALUE + 1L, -1_024L, -1L, 0L, 1L, 1_024L,
            Int.MAX_VALUE.toLong(), Int.MAX_VALUE.toLong() + 1L, Long.MAX_VALUE - 1L, Long.MAX_VALUE,
        )
        for (i in 0 until 200) {
            val x = if (i < extremeVals.size) extremeVals[i] else rng.nextLong(-100_000L, 100_000L)
            val y = if (i < extremeVals.size) extremeVals[extremeVals.size - 1 - i] else rng.nextLong(-100_000L, 100_000L)
            val cell = LegacyGridEngine.Cell.fromJson("""{"x":$x,"y":$y}""")
            lines += "cell|$i|${cell.x}|${cell.y}"
        }
        val badCells = listOf(
            "{}", """{"x":1}""", """{"y":2}""", """{"x":null,"y":2}""",
            """{"x":"1","y":2}""", """{"x":1.5,"y":2}""", "[1,2]", "null",
        )
        for ((idx, bad) in badCells.withIndex()) {
            val ok = try {
                LegacyGridEngine.Cell.fromJson(bad)
                true
            } catch (_: MultiRegionDecodingException) {
                false
            }
            lines += "badcell|$idx|$ok"
        }

        fun testLegacyMap(mapJson: String): String = try {
            val b = LegacyGridEngine.decodeLegacyMapBounds(mapJson)
            "OK|${b.width}x${b.height}"
        } catch (e: MultiRegionDecodingException) {
            "ERR|f3c=${e.message?.contains("the grid was removed in Stage F3c") == true}"
        }

        for (i in 0 until 60) {
            val w = if (i == 0) 1 else if (i == 1) 1_024 else rng.nextInt(1, 1_024)
            val h = if (i == 0) 1 else if (i == 1) 1_024 else rng.nextInt(1, 1_024)
            lines += "occ|$i|${w}x${h}|${testLegacyMap("""{"width":$w,"height":$h,"occupied":[]}""")}"
        }
        for ((w, h) in listOf(1 to 1, 2 to 3, 4 to 2, 5 to 4)) {
            val tiles = List(w * h) { """{"empty":{}}""" }.joinToString(",")
            lines += "dense|${w}x${h}|${testLegacyMap("""{"width":$w,"height":$h,"tiles":[$tiles]}""")}"
        }
        val badMaps = listOf(
            "w0" to """{"width":0,"height":4,"occupied":[]}""",
            "h0" to """{"width":4,"height":0,"occupied":[]}""",
            "wneg" to """{"width":-1,"height":4,"occupied":[]}""",
            "w1025" to """{"width":1025,"height":4,"occupied":[]}""",
            "h1025" to """{"width":4,"height":1025,"occupied":[]}""",
            "neither" to """{"width":4,"height":4}""",
            "both" to """{"width":4,"height":4,"occupied":[],"tiles":[]}""",
            "occ_empty_in" to """{"width":4,"height":4,"occupied":[{"x":1,"y":2,"tile":{"empty":{}}}]}""",
            "occ_empty_out" to """{"width":4,"height":4,"occupied":[{"x":4,"y":0,"tile":{"empty":{}}}]}""",
            "occ_empty_neg" to """{"width":4,"height":4,"occupied":[{"x":-1,"y":0,"tile":{"empty":{}}}]}""",
            "occ_track" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"track":{}}}]}""",
            "occ_turnout" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"turnout":{}}}]}""",
            "occ_crossing" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"crossing":{}}}]}""",
            "occ_station" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"station":{}}}]}""",
            "occ_empty_then_track" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"empty":{}}},{"x":2,"y":2,"tile":{"track":{}}}]}""",
            "occ_unknown" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"lake":{}}}]}""",
            "occ_multikey" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"empty":{},"track":{}}}]}""",
            "occ_empty_not_obj" to """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"empty":1}}]}""",
            "dense_short" to """{"width":2,"height":2,"tiles":[{"empty":{}},{"empty":{}}]}""",
            "dense_track" to """{"width":1,"height":2,"tiles":[{"empty":{}},{"track":{}}]}""",
            "dense_empty_extra" to """{"width":1,"height":1,"tiles":[{"empty":{"a":1}}]}""",
        )
        for ((tag, mj) in badMaps) {
            lines += "badmap|$tag|${testLegacyMap(mj)}"
        }

        assertEquals(294, lines.size)
        assertEquals(
            "16c96c02967f1ee59b99a0f83c6a9a728482609fb91c785fac3da59cdbc9dbca",
            sha256(lines.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepG2MultiRegionContractsMatchesSwift644() {
        val lines = ArrayList<String>(800)
        for (r in RegionID.entries) {
            lines += "region|${r.rawValue}|jp=${r.isJapanRegion}|open=${r.isOpenForGameplay}"
        }
        for (raw in listOf("taiwan", "fukuoka", "jp-kansai", "kansai", "yamaguchi", "")) {
            lines += "regionRaw|$raw|${MultiRegionContractsEngine.regionIdFromRaw(raw)?.rawValue ?: "nil"}"
        }
        val catalog = MultiRegionContractsEngine.BorderPortalCatalog
        for (p in catalog.all) {
            lines += "cat|${MultiRegionJson.encode(p)}"
        }
        for (a in RegionID.entries) {
            val touching = catalog.portalsTouching(a).joinToString(",") { it.id }
            val neigh = catalog.neighbours(a).joinToString(",") { it.rawValue }
            lines += "touch|${a.rawValue}|$touching|$neigh"
            for (b in RegionID.entries) {
                val between = catalog.portalsBetween(a, b).joinToString(",") { it.id }
                lines += "between|${a.rawValue}|${b.rawValue}|$between"
            }
        }
        for (p in catalog.all) {
            for (r in RegionID.entries) {
                val across = p.regionAcross(r)?.rawValue ?: "nil"
                val head = p.headingLeaving(r)?.toString() ?: "nil"
                lines += "dir|${p.id}|${r.rawValue}|across=$across|head=$head"
            }
        }
        lines += "unique_nfc_nfd|${MultiRegionContractsEngine.isUnique(listOf("\u00E9", "e\u0301"))}"
        lines += "unique_distinct|${MultiRegionContractsEngine.isUnique(listOf("a", "b", "c"))}"

        val rng = SplitMix64(0x2195_0002uL)
        val regions = RegionID.entries
        val periods = MultiRegionContractsEngine.ServicePeriod.entries

        for (i in 0 until 200) {
            val id = if (i % 19 == 0) "" else "portal-$i"
            val r1 = regions[rng.nextInt(0, regions.size - 1)]
            val r2 = if (i % 17 == 0) r1 else regions[rng.nextInt(0, regions.size - 1)]
            val lat = rng.nextLong(-900_000_005L, 900_000_005L)
            val lon = rng.nextLong(-1_800_000_005L, 1_800_000_005L)
            val head = rng.nextInt(-5, 365)
            val sysCount = rng.nextInt(0, 3)
            val systems = ArrayList<String>(sysCount)
            for (s in 0 until sysCount) {
                when {
                    i % 23 == 0 -> systems += ""
                    i % 29 == 0 && s > 0 -> systems += systems[0]
                    else -> systems += "sys-$s-${i % 5}"
                }
            }
            val tunnel = when (i % 5) {
                0 -> null
                1 -> ""
                else -> "tun-$i"
            }
            val kmh = rng.nextLong(-2L, 2_005L)
            val anchor = GeoAnchor.create(lat, lon)
            val spec = anchor?.let {
                MultiRegionContractsEngine.BorderPortalSpec.create(id, r1, r2, it, head, systems, tunnel, kmh)
            }
            if (spec != null) {
                val encoded = MultiRegionJson.encode(spec)
                assertEquals(spec, MultiRegionContractsEngine.BorderPortalSpec.fromJson(encoded))
                lines += "portal|$i|OK|$encoded"
            } else {
                lines += "portal|$i|NIL"
            }
        }

        val nullTunnelJson = """{"fromRegion":"jp-kansai","handoverSpeedLimitKmh":285,"headingDegrees":95,"id":"p-null","latitude":350000000,"longitude":1360000000,"systemIDs":["s1"],"toRegion":"jp-nagoya","tunnelSectionID":null}"""
        val nullTunnelPortal = MultiRegionContractsEngine.BorderPortalSpec.fromJson(nullTunnelJson)
        lines += "portal_null_tunnel|${MultiRegionJson.encode(nullTunnelPortal)}"

        for (i in 0 until 200) {
            val reg = regions[rng.nextInt(0, regions.size - 1)]
            val cap = rng.nextLong(-5L, 1_000_000L)
            val rev = Money(rng.nextLong(-10L, 50_000_000L))
            val cost = Money(rng.nextLong(-10L, 50_000_000L))
            val growth = rng.nextLong(-500L, 500L)

            val lineMetrics = ArrayList<MultiRegionContractsEngine.RegionStatisticalSnapshot.LineMetrics>()
            val lineCount = rng.nextInt(0, 3)
            var lineOk = true
            for (l in 0 until lineCount) {
                val lid = if (i % 31 == 0 && l == 0) "" else if (i % 37 == 0) "dup-line" else "line-$l"
                val pms = ArrayList<MultiRegionContractsEngine.RegionStatisticalSnapshot.PeriodMetrics>()
                val pOrder = ArrayList<MultiRegionContractsEngine.ServicePeriod>()
                for (p in periods) if (rng.nextBool()) pOrder += p
                if (i % 41 == 0 && pOrder.size >= 2) pOrder.reverse()
                for (p in pOrder) {
                    val d1 = rng.nextLong(-1L, 500L)
                    val d5 = rng.nextLong(0L, 200L)
                    val d15 = rng.nextLong(0L, 50L)
                    val dov = rng.nextLong(0L, 20L)
                    val ds = MultiRegionContractsEngine.RegionStatisticalSnapshot.DelaySpread.create(d1, d5, d15, dov)
                    if (ds == null) {
                        lineOk = false
                        break
                    }
                    val hw = rng.nextLong(-1L, 1_800L)
                    val seats = rng.nextLong(0L, 30_000L)
                    val otp = rng.nextInt(-2, 1_005)
                    val avg = rng.nextLong(-1L, 600L)
                    val pm = MultiRegionContractsEngine.RegionStatisticalSnapshot.PeriodMetrics.create(p, hw, seats, otp, avg, ds)
                    if (pm == null) {
                        lineOk = false
                        break
                    }
                    pms += pm
                }
                if (!lineOk) break
                val lm = MultiRegionContractsEngine.RegionStatisticalSnapshot.LineMetrics.create(lid, pms)
                if (lm == null) {
                    lineOk = false
                    break
                }
                lineMetrics += lm
            }

            val portalFlows = ArrayList<MultiRegionContractsEngine.RegionStatisticalSnapshot.PortalFlow>()
            val flowCount = rng.nextInt(0, 2)
            var flowOk = true
            for (f in 0 until flowCount) {
                val pid = if (i % 43 == 0) "dup-p" else "portal-$f"
                val hws = ArrayList<MultiRegionContractsEngine.RegionStatisticalSnapshot.PortalHeadway>()
                for (p in periods) {
                    if (!rng.nextBool()) continue
                    val ph = MultiRegionContractsEngine.RegionStatisticalSnapshot.PortalHeadway.create(
                        p,
                        rng.nextLong(-1L, 900L),
                        rng.nextLong(0L, 900L),
                    )
                    if (ph == null) {
                        flowOk = false
                        break
                    }
                    hws += ph
                }
                if (!flowOk) break
                val pf = MultiRegionContractsEngine.RegionStatisticalSnapshot.PortalFlow.create(
                    pid,
                    rng.nextLong(-1L, 200_000L),
                    rng.nextLong(0L, 200_000L),
                    hws,
                )
                if (pf == null) {
                    flowOk = false
                    break
                }
                portalFlows += pf
            }

            val snap = if (lineOk && flowOk) {
                MultiRegionContractsEngine.RegionStatisticalSnapshot.create(reg, cap, rev, cost, growth, lineMetrics, portalFlows)
            } else {
                null
            }
            if (snap != null) {
                val encoded = MultiRegionJson.encode(snap)
                assertEquals(snap, MultiRegionContractsEngine.RegionStatisticalSnapshot.fromJson(encoded))
                lines += "snap|$i|OK|$encoded"
            } else {
                lines += "snap|$i|NIL"
            }
        }

        val sparseSnapJson = """{"capturedAtSeconds":120,"cityGrowthRate":null,"dailyOperatingCost":200,"dailyRevenue":500,"lineMetrics":null,"portalFlows":null,"regionID":"jp-kansai"}"""
        val scaledSnap = MultiRegionContractsEngine.RegionStatisticalSnapshot.fromJson(sparseSnapJson, moneyScale = 3L)
        lines += "snap_scale3|${scaledSnap.dailyRevenue.amount}|${scaledSnap.dailyOperatingCost.amount}|${MultiRegionJson.encode(scaledSnap)}"

        val sanyoKansai = catalog.portal("portal-sanyo-kansai")!!
        for (i in 0 until 200) {
            val r1 = regions[rng.nextInt(0, regions.size - 1)]
            val r2 = if (i % 19 == 0) r1 else regions[rng.nextInt(0, regions.size - 1)]
            val dir = if (rng.nextBool()) {
                MultiRegionContractsEngine.PortalHandover.Direction.UP
            } else {
                MultiRegionContractsEngine.PortalHandover.Direction.DOWN
            }
            val cars = rng.nextInt(-1, 24).toLong()
            val cross = rng.nextLong(-5L, 1_000_000L)
            val delay = rng.nextLong(-600L, 3_600L)
            val total = rng.nextLong(-2L, 1_500L)
            val hubs = ArrayList<MultiRegionContractsEngine.PortalHandover.HubCount>()
            var hubOk = true
            val hc = rng.nextInt(0, 3)
            for (h in 0 until hc) {
                val hid = if (i % 29 == 0) "dup-h" else if (i % 31 == 0) "" else "hub-$h"
                val pax = rng.nextLong(-1L, 800L)
                val hub = MultiRegionContractsEngine.PortalHandover.HubCount.create(hid, pax)
                if (hub == null) {
                    hubOk = false
                    break
                }
                hubs += hub
            }
            val aboard = if (hubOk) MultiRegionContractsEngine.PortalHandover.AboardPassengers.create(total, hubs) else null
            val token = when (i % 4) {
                0 -> null
                1 -> ""
                else -> "tok-$i"
            }
            val throttle = if (rng.nextBool()) rng.nextInt(-1, 5).toLong() else null
            val brake = if (rng.nextBool()) rng.nextInt(-1, 8).toLong() else null
            val speed = if (rng.nextBool()) rng.nextLong(-2L, 2_005L) else null
            val ho = aboard?.let {
                MultiRegionContractsEngine.PortalHandover.create(
                    portalID = if (i % 23 == 0) "" else "portal-sanyo-kansai",
                    fromRegion = r1,
                    toRegion = r2,
                    direction = dir,
                    trainNumber = "Nozomi $i",
                    serviceTier = "nozomi",
                    rollingStockID = "n700s",
                    carCount = cars,
                    crossingTimeSeconds = cross,
                    delaySeconds = delay,
                    aboardPassengers = it,
                    cameraFollowToken = token,
                    manualDriveThrottle = throttle,
                    brakeStep = brake,
                    speedKmh = speed,
                )
            }
            if (ho != null) {
                val encoded = MultiRegionJson.encode(ho)
                assertEquals(ho, MultiRegionContractsEngine.PortalHandover.fromJson(encoded))
                lines += "ho|$i|OK|f=${ho.isFollowed}|c=${ho.crosses(sanyoKansai)}|$encoded"
            } else {
                lines += "ho|$i|NIL"
            }
        }

        val big1 = MultiRegionContractsEngine.PortalHandover.HubCount.create("a", Long.MAX_VALUE)!!
        val big2 = MultiRegionContractsEngine.PortalHandover.HubCount.create("b", 1L)!!
        lines += "ho_overflow|${MultiRegionContractsEngine.PortalHandover.AboardPassengers.create(Long.MAX_VALUE, listOf(big1, big2)) == null}"

        assertEquals(760, lines.size)
        assertEquals(
            "a39093f745340f468a12dfd14359afa5630c3b867ff4500a94b202529a780d3c",
            sha256(lines.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepG3SavedGameMatchesSwift644() {
        val lines = ArrayList<String>(170)
        lines += "currentVersion=${SavedGameEngine.CURRENT_VERSION}"

        // Mirror Swift's baseWorld after building 1 track edge (8×100=800) + 2 stations (2×1000=2000) => balance 997_200,
        // highSpeedFares: [500], tourism attractions: Raohe Night Market (town), National Palace Museum (town), Tamsui Fisherman's Wharf (coast).
        data class MiniWorld(
            val balance: Money,
            val highSpeedFare: Money,
            val tourism: Tourism,
        )

        val baseWorldJson = MultiRegionJson.obj(
            "balance" to MultiRegionJson.number(997_200L),
            "hsf" to MultiRegionJson.number(500L),
        )
        val initialTourism = Tourism(
            attractions = listOf(
                Attraction(
                    id = 1L,
                    name = "饒河街觀光夜市",
                    englishName = "Raohe Night Market",
                    point = CatalogPlanPoint(2_048L, 3_072L),
                    kind = AttractionKind.TOWN,
                    baseStars = 300L,
                ),
                Attraction(
                    id = 2L,
                    name = "故宮博物院",
                    englishName = "National Palace Museum",
                    point = CatalogPlanPoint(3_072L, 3_072L),
                    kind = AttractionKind.TOWN,
                    baseStars = 400L,
                ),
                Attraction(
                    id = 3L,
                    name = "淡水漁人碼頭",
                    englishName = "Tamsui Fisherman's Wharf",
                    point = CatalogPlanPoint(4_096L, 3_072L),
                    kind = AttractionKind.COAST,
                    baseStars = 300L,
                ),
            ),
        )

        val hooks = object : SavedGameEngine.MigrationHooks<MiniWorld> {
            override fun decodeWorld(json: JsonValue, moneyDecodingScale: Long, madeBeforeSpacing: Boolean): MiniWorld {
                val obj = MultiRegionJsonObject(json)
                return MiniWorld(
                    balance = MoneyEngine.required(obj, "balance", moneyDecodingScale),
                    highSpeedFare = MoneyEngine.required(obj, "hsf", moneyDecodingScale),
                    tourism = initialTourism,
                )
            }

            override fun seedBoughtTilesRoads(world: MiniWorld): MiniWorld = world

            override fun convertHighSpeedFaresToNewTaiwanDollars(world: MiniWorld): MiniWorld =
                // Mirrors `GameWorld.convertHighSpeedFaresToNewTaiwanDollars`: pre-v76 fares were decoded ×3,
                // then converted from NT$10/dollar => (amount / 3) * 10 = 5000 for 500.
                world.copy(highSpeedFare = Money(world.highSpeedFare.amount / 3L * 10L))

            override fun reclassifyNightMarkets(world: MiniWorld): MiniWorld =
                world.copy(tourism = TourismEngine.reclassifyNightMarkets(world.tourism)!!)

            override fun reclassifySightKinds(world: MiniWorld): MiniWorld =
                world.copy(tourism = TourismEngine.reclassifySightKinds(world.tourism)!!)

            override fun reclassifyHarbours(world: MiniWorld): MiniWorld =
                world.copy(tourism = TourismEngine.reclassifyHarbours(world.tourism)!!)

            override fun layGuideways(world: MiniWorld): MiniWorld = world
            override fun layGauges(world: MiniWorld): MiniWorld = world
        }

        for (v in -5..140) {
            val saveJson = MultiRegionJson.obj(
                "saveVersion" to MultiRegionJson.number(v.toLong()),
                "world" to baseWorldJson,
            )
            try {
                val decoded = SavedGameEngine.decode(saveJson, hooks)
                val w = decoded.world
                val kinds = w.tourism.attractions.joinToString(",") { "${it.id}:${it.kind.rawValue}" }
                lines += "v|$v|OK|bal=${w.balance.amount}|hsf=${w.highSpeedFare.amount}|kinds=$kinds"
            } catch (_: MultiRegionDecodingException) {
                lines += "v|$v|ERR"
            }
        }

        val encoded = SavedGameEngine.encode(SavedGameEngine.SavedGame(Unit)) { baseWorldJson }
        val encObj = MultiRegionJsonObject(encoded)
        lines += "encoded_version=${encObj.long("saveVersion")}|keys=${encObj.keys.sorted().joinToString(",")}"

        val fixtureFiles = listOf(
            "v1-demo-90-minutes.json", "v2-demo-90-minutes.json", "v4-demo-siding-90-minutes.json",
            "v5-demo-siding-90-minutes.json", "v6-demo-siding-90-minutes.json", "v72-roads.json",
            "v75-city-bus-roads.json", "v76-nt-dollar.json", "v104-event-venues.json",
            "v105-night-market-hours.json", "v106-sight-kinds.json", "v107-harbour-sights.json",
            "v112-track-system.json", "v114-track-gauge.json", "v131-economy-depth.json",
        )
        for (name in fixtureFiles) {
            val env = SavedGameEngine.inspectEnvelope(fixture(name))
            val worldObj = MultiRegionJsonObject(env.worldJson)
            val bounds = if ("bounds" in worldObj.keys) {
                WorldBoundsEngine.fromJson(worldObj.value("bounds"))
            } else {
                LegacyGridEngine.decodeLegacyMapBounds(worldObj.value("map"))
            }
            val clock = GameClock.fromJson(worldObj.value("clock"))
            lines += "fixture|$name|w=${bounds.width}|h=${bounds.height}|now=${clock.now.seconds}"
        }

        assertEquals(163, lines.size)
        assertEquals(
            "96e0cb5ec68a8bc2d283287c1cee950b4b20799e3fead46d1fb5df8d04ab338e",
            sha256(lines.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepG4WorldDepartureMatchesSwift644() {
        val lines = ArrayList<String>(550)
        val rng = SplitMix64(0x2195_0004uL)

        val satSamples = listOf(
            0L to 0L, 0L to 8L, 0L to -1L, Long.MAX_VALUE to 0L, Long.MAX_VALUE to 1L,
            (Long.MAX_VALUE - 5L) to 9L, Long.MIN_VALUE to 0L, Long.MIN_VALUE to -1L,
            (Long.MIN_VALUE + 5L) to -9L, Long.MAX_VALUE to Long.MIN_VALUE,
        )
        for ((i, pair) in satSamples.withIndex()) {
            val r = WorldDepartureEngine.saturatingPlus(GameTime(pair.first), pair.second)
            lines += "sat_edge|$i|${pair.first}|${pair.second}|${r.seconds}"
        }
        for (i in 0 until 200) {
            val base = rng.nextLong(Long.MIN_VALUE, Long.MAX_VALUE)
            val delta = rng.nextLong(-100_000L, 100_000L)
            val r = WorldDepartureEngine.saturatingPlus(GameTime(base), delta)
            lines += "sat|$i|${r.seconds}"
        }

        val t1 = TrainID(1L)
        val t2 = TrainID(2L)
        val indexLines = listOf(
            TrainLineIndexLine(id = 1L, trains = listOf(1L), isRing = false),
            TrainLineIndexLine(id = 2L, trains = listOf(2L), isRing = true),
        )
        val idx = TrainLineIndex()

        for (i in 0 until 200) {
            val isRingTrain = (i % 2 == 1)
            val tid = if (isRingTrain) t2 else t1
            val stopCount = rng.nextInt(2, 5)
            val tt = ArrayList<ScheduledStop>(stopCount)
            var cur = rng.nextLong(0L, 500L)
            for (s in 0 until stopCount) {
                val arr = cur
                val dep = cur + rng.nextLong(0L, 120L)
                tt += ScheduledStop(
                    station = StationID((s % 2 + 1).toLong()),
                    arrival = GameTime(arr),
                    departure = GameTime(dep),
                    reverses = rng.nextBool(),
                )
                cur = dep + rng.nextLong(60L, 300L)
            }
            val period = if (rng.nextBool()) cur + 600L else null
            val stop = rng.nextInt(0, stopCount - 1)
            val cycle = if (period != null) rng.nextLong(0L, 3L) else 0L
            val arrivalSec = if (i % 25 == 0) Long.MAX_VALUE - 10L else rng.nextLong(0L, 5_000L)
            val maxEx = if (arrivalSec > Long.MAX_VALUE - 300L) Long.MAX_VALUE else arrivalSec + 300L
            val exEnd = if (i % 13 == 0) null else GameTime(rng.nextLong(arrivalSec, maxEx))
            val closing = if (exEnd != null && rng.nextBool()) {
                WorldDepartureEngine.saturatingPlus(exEnd, rng.nextLong(0L, 50L))
            } else {
                null
            }
            val times = WorldDepartureEngine.SimTimes(arrival = GameTime(arrivalSec), exchangeEnd = exEnd, closing = closing)
            val exec = if (i % 11 == 0) {
                ServiceDwellExecution.TravellingToStop(maxOf(1, stop), cycle)
            } else {
                ServiceDwellExecution.WaitingAtStop(stop, cycle)
            }
            val train = WorldDepartureEngine.SimTrain(
                id = tid,
                timetable = tt,
                timetablePeriod = period,
                execution = exec,
                times = times,
            )
            val c1 = WorldDepartureEngine.closingStart(train, stop, cycle, times, indexLines)
            val c2 = WorldDepartureEngine.closingStart(train, stop, cycle, times, indexLines, idx)
            assertEquals(c1, c2)
            val due = WorldDepartureEngine.departureDue(train)
            lines += "close|$i|${c1?.seconds?.toString() ?: "nil"}|${due?.seconds?.toString() ?: "nil"}"
        }

        val depOps = singleEdgeDepartureOps()
        val runWorld = WorldDepartureEngine.DepartureWorld(
            now = GameTime.ZERO,
            trains = emptyList(),
            lines = indexLines,
            edgeLengths = mapOf(TrackEdgeID.edge(1L) to 8_192L),
        )
        val perfs = listOf(
            RollingStockPerformance.STANDARD,
            RollingStockPerformance.HIGH_SPEED,
            RollingStockPerformance.METRO_C381,
            RollingStockPerformance.STEAM,
        )
        for (i in 0 until 120) {
            val perf = perfs[i % perfs.size]
            val tr = WorldDepartureEngine.SimTrain(id = t1, performance = perf)
            val len = rng.nextLong(512L, 200_000L)
            val sched = if (rng.nextBool()) rng.nextLong(0L, 600L) else null
            val tt = if (rng.nextBool()) rng.nextLong(1L, 600L) else null
            val r = WorldDepartureEngine.run(runWorld, tr, len, scheduled = sched, timetabled = tt, ops = depOps)
            lines += "run|$i|${r?.start?.seconds?.toString() ?: "nil"}|${r?.length?.toString() ?: "nil"}|${r?.seconds?.toString() ?: "nil"}|${r?.limits?.size ?: -1}"
        }

        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val baseTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = 3_072L),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(60L)),
                ScheduledStop(st1, GameTime(120L), GameTime(180L)),
                ScheduledStop(st2, GameTime(300L), GameTime(360L), reverses = true),
                ScheduledStop(st1, GameTime(480L), GameTime(480L)),
            ),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L)),
        )
        var dw = WorldDepartureEngine.DepartureWorld(
            now = GameTime(0L),
            trains = listOf(baseTrain),
            edgeLengths = mapOf(TrackEdgeID.edge(1L) to 8_192L),
        )
        for (stop in listOf(0, 1, 3)) {
            val sample = dw.trains[0].copy(
                execution = ServiceDwellExecution.WaitingAtStop(stop, 0L),
                times = WorldDepartureEngine.SimTimes(GameTime(0L), exchangeEnd = GameTime(10L), closing = GameTime(51L)),
            )
            val lv = WorldDepartureEngine.leaving(dw, sample, stop, 0L, Unit, depOps)
            lines += when (lv) {
                is WorldDepartureEngine.Leaving.Completes ->
                    "leave|$stop|completes|exec=${fmtExec(lv.train.execution)}|end=${lv.train.movement.end?.toString() ?: "nil"}"
                is WorldDepartureEngine.Leaving.Arrives ->
                    "leave|$stop|arrives|exec=${fmtExec(lv.train.execution)}|dist=${lv.distance}"
                is WorldDepartureEngine.Leaving.SetsOff ->
                    "leave|$stop|setsOff|dist=${lv.distance}|runSec=${lv.train.times?.run?.seconds ?: -1L}|edges=${lv.train.movement.edges.size}"
                WorldDepartureEngine.Leaving.NoRoute -> "leave|$stop|noRoute"
            }
        }
        val unroutable = HashSet<TrainID>()
        val held = ArrayList<WorldDepartureEngine.HeldRoute>()
        dw = dw.copy(
            now = GameTime(60L),
            trains = listOf(
                dw.trains[0].copy(
                    times = WorldDepartureEngine.SimTimes(GameTime(0L), exchangeEnd = GameTime(10L), closing = GameTime(51L)),
                ),
            ),
        )
        val dep0 = WorldDepartureEngine.departService(dw, 0, dw.now, unroutable, held, WorldDispatchEngine.DispatchMemo(Unit), depOps)
        dw = dep0.world
        lines += "depart0|${dep0.changed}|exec=${fmtExec(dw.trains[0].execution)}"

        dw = dw.copy(
            now = GameTime(180L),
            trains = listOf(
                dw.trains[0].copy(
                    times = WorldDepartureEngine.SimTimes(GameTime(60L), exchangeEnd = GameTime(70L), closing = GameTime(171L)),
                ),
            ),
        )
        val dep1 = WorldDepartureEngine.departService(dw, 0, dw.now, unroutable, held, WorldDispatchEngine.DispatchMemo(Unit), depOps)
        dw = dep1.world
        lines += "depart1|${dep1.changed}|exec=${fmtExec(dw.trains[0].execution)}|runSec=${dw.trains[0].times?.run?.seconds ?: -1L}|end=${dw.trains[0].movement.end ?: -1L}"

        assertEquals(535, lines.size)
        assertEquals(
            "8480f9722b34a3d4d036dc973978dac9d135dad11453ebed97f87f749cd7ad90",
            sha256(lines.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepG5WorldDispatchMatchesSwift644() {
        val lines = ArrayList<String>(220)
        val rng = SplitMix64(0x2195_0005uL)

        val minEdges = listOf(
            0L to 0L, 0L to 1L, 0L to 59L, 0L to 60L, 0L to 61L, 60L to 180L, -60L to 0L,
            Long.MIN_VALUE to Long.MAX_VALUE, Long.MIN_VALUE to 0L, 0L to Long.MAX_VALUE,
        )
        for ((i, p) in minEdges.withIndex()) {
            lines += "min_edge|$i|${WorldDispatchEngine.minutes(GameTime(p.first), GameTime(p.second))}"
        }
        for (i in 0 until 150) {
            val a = rng.nextLong(-10_000L, 10_000L) * 60L
            val gap = rng.nextLong(0L, 200_000L)
            lines += "min|$i|${WorldDispatchEngine.minutes(GameTime(a), GameTime(a + gap))}"
        }

        val windows = listOf(
            LineJourneyEngine.ServiceWindow.AllDay,
            LineJourneyEngine.ServiceWindow.Hours(360, 1_440),
            LineJourneyEngine.ServiceWindow.Hours(1_320, 1_560),
        )
        val ncTimes = longArrayOf(-120L, -1L, 0L, 359L * 60L, 360L * 60L, 420L * 60L, 1_260L * 60L, 1_439L * 60L, Long.MAX_VALUE - 60L, Long.MAX_VALUE)
        for ((wi, win) in windows.withIndex()) {
            val sl = WorldDispatchEngine.DispatchLine(id = 1L, stops = listOf(StationID(1L), StationID(2L)), window = win)
            for ((ti, sec) in ncTimes.withIndex()) {
                val nc = sl.nextChange(GameTime(sec), LineJourneyEngine.ServiceDay.STANDARD)
                lines += "nc|$wi|$ti|${nc?.seconds?.toString() ?: "nil"}"
            }
        }

        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val tr1 = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = 3_072L),
        )
        val tr2 = WorldDepartureEngine.SimTrain(
            id = TrainID(2L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.BACKWARD), 2_048L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = 2_048L),
        )
        val baseLine = WorldDispatchEngine.DispatchLine(
            id = 1L,
            stops = listOf(st1, st2),
            trains = listOf(TrainID(1L), TrainID(2L)),
            window = LineJourneyEngine.ServiceWindow.Hours(360, 1_440),
        )
        val baseWorld = WorldDispatchEngine.DispatchWorld(
            now = GameTime(6L * 3_600L),
            trains = listOf(tr1, tr2),
            lines = listOf(baseLine),
            edgeLengths = mapOf(TrackEdgeID.edge(1L) to 8_192L),
            flexDispatch = true,
        )
        val ops = singleEdgeDispatchOps(tcBlocksTrack = false)
        val stream = baseLine.dispatchStreams[0]

        for ((modeName, pat) in listOf(
            "even" to DispatchPattern.Even,
            "both" to DispatchPattern.FromBothEnds,
            "stag4" to DispatchPattern.Staggered(4L),
        )) {
            var copy = baseWorld.copy(
                now = GameTime(7L * 3_600L),
                lines = listOf(baseLine.copy(dispatchPattern = pat)),
            )
            val memo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
            val planned = WorldDispatchEngine.plannedService(copy, copy.lines[0], 0, copy.now, memo, ops)
            val dueBefore = WorldDispatchEngine.isDispatchDue(copy, copy.lines[0], stream, copy.now, memo = memo, ops = ops)
            copy = WorldDispatchEngine.recordDispatch(copy, 0, stream, DispatchEnd.FIRST, copy.now, memo, ops)
            val a1 = "${copy.lines[0].lastDispatch?.seconds ?: -1L},${copy.lines[0].endLastDispatch?.seconds ?: -1L},${copy.lines[0].opensPair}"
            copy = WorldDispatchEngine.recordDispatch(copy, 0, stream, DispatchEnd.LAST, GameTime(7L * 3_600L + 240L), memo, ops)
            val a2 = "${copy.lines[0].lastDispatch?.seconds ?: -1L},${copy.lines[0].endLastDispatch?.seconds ?: -1L},${copy.lines[0].opensPair}"
            copy = WorldDispatchEngine.recordDispatch(copy, 0, stream, DispatchEnd.FIRST, GameTime(7L * 3_600L + 3_600L), memo, ops)
            val a3 = "${copy.lines[0].lastDispatch?.seconds ?: -1L},${copy.lines[0].endLastDispatch?.seconds ?: -1L},${copy.lines[0].opensPair}"
            lines += "rec|$modeName|p=${planned?.trains ?: -1},${planned?.headway ?: -1L}|due=$dueBefore|a1=$a1|a2=$a2|a3=$a3"
        }

        var dhW = WorldDispatchEngine.countDeadhead(baseWorld, 1_234L, TrainID(1L), ops)
        val dh1 = dhW.lines[0].deadheadDistance
        dhW = WorldDispatchEngine.countDeadhead(dhW, Long.MAX_VALUE, TrainID(1L), ops)
        val dh2 = dhW.lines[0].deadheadDistance
        lines += "deadhead|$dh1|$dh2"

        var sim = baseWorld
        val memo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
        val may0 = WorldDispatchEngine.anyTrainMayBeSentOut(sim, memo, ops)
        val minNext0 = WorldDispatchEngine.minutesUntilNextDispatch(sim, memo, ops)
        val minWait0 = WorldDispatchEngine.minutesUntilLineWaitsChange(sim, memo, ops)
        val dispRes = WorldDispatchEngine.dispatchTrains(sim, memo, ops)
        sim = dispRes.world
        val minNext1 = WorldDispatchEngine.minutesUntilNextDispatch(sim, memo, ops)
        val minWait1 = WorldDispatchEngine.minutesUntilLineWaitsChange(sim, memo, ops)
        lines += "disp0|may=$may0|mN0=${minNext0 ?: -1L}|mW0=${minWait0 ?: -1L}|sent=${dispRes.dispatched}|mN1=${minNext1 ?: -1L}|mW1=${minWait1 ?: -1L}"
        for (t in sim.trains) {
            lines += "disp0_t|${t.id.rawValue}|exec=${fmtExec(t.execution)}|arr=${t.times?.arrival?.seconds ?: -1L}|tt=${t.timetable.size}"
        }

        val unroutable = HashSet<TrainID>()
        val held = ArrayList<WorldDepartureEngine.HeldRoute>()
        var turningAside = false
        for (sec in intArrayOf(0, 7, 8, 32, 33, 41, 42)) {
            sim = sim.copy(now = GameTime(6L * 3_600L + sec.toLong()))
            val res = WorldDispatchEngine.runServices(sim, sim.now, unroutable, held, turningAside, memo, ops)
            sim = res.world
            turningAside = res.turningAside
            val t0 = sim.trains[0]
            lines += "dwell|$sec|ch=${res.changed}|ex=${t0.times?.exchangeEnd?.seconds ?: -1L}|cl=${t0.times?.closing?.seconds ?: -1L}|dep=${t0.times?.departure?.seconds ?: -1L}|exec=${fmtExec(t0.execution)}|held=${held.size}"
        }

        val tcWorld = baseWorld.copy(isTrafficControlEnabled = true)
        val tcOps = singleEdgeDispatchOps(tcBlocksTrack = true)
        val tcMemo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
        val tcMinNext = WorldDispatchEngine.minutesUntilNextDispatch(tcWorld, tcMemo, tcOps)
        val tcMinWait = WorldDispatchEngine.minutesUntilLineWaitsChange(tcWorld, tcMemo, tcOps)
        lines += "tc_waits|mN=${tcMinNext ?: -1L}|mW=${tcMinWait ?: -1L}"

        assertEquals(205, lines.size)
        assertEquals(
            "88a0ec5baac38bc2ddae3bcdfdff139a5a8b94aa53ca6e1953d42ae47394d6d5",
            sha256(lines.joinToString("\n")),
        )
    }

    @Test
    fun goldenSweepG6WorldMovementMatchesSwift644() {
        val lines = ArrayList<String>(200)

        // Single-edge 8192 network with West (1024..3072) and East (6144..8192), 2-car train (length 1024)
        val net1 = TrackResourcesNetwork(
            nodes = listOf(
                TrackResourcesNode(TrackNodeID.node(1L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
                TrackResourcesNode(TrackNodeID.node(2L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
            ),
            edges = listOf(
                TrackResourcesEdge(TrackEdgeID.edge(1L), TrackNodeID.node(1L), TrackNodeID.node(2L), 8_192L),
            ),
            platforms = listOf(
                TrackPlatform(station = 1L, edge = TrackEdgeID.edge(1L), start = 1_024L, end = 3_072L),
                TrackPlatform(station = 2L, edge = TrackEdgeID.edge(1L), start = 6_144L, end = 8_192L),
            ),
        )
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val startRun = ServiceRun(start = GameTime(21_642L), length = 5_120L, seconds = 26L)
        val ops1 = singleEdgeMovementOps()
        val memo1 = WorldMovementEngine.MovementMemo(Unit)
        val rawInitialTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = null),
            timetable = listOf(
                ScheduledStop(st1, GameTime(21_600L), GameTime(21_642L)),
                ScheduledStop(st2, GameTime(21_668L), GameTime(21_788L), reverses = true),
                ScheduledStop(st1, GameTime(21_814L), GameTime(21_814L), reverses = true),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(arrival = GameTime(21_600L), departure = GameTime(21_642L), run = startRun),
            cars = 2,
        )
        var w = WorldMovementEngine.MovementWorld(
            now = GameTime(21_642L),
            network = net1,
            trains = listOf(rawInitialTrain),
            lines = listOf(TrainLineIndexLine(id = 1L, trains = listOf(1L))),
            isTrafficControlEnabled = true,
            realisticOperation = true,
            switchInterlocking = true,
        )
        val sortedRes = ops1.envelopeCover(w, rawInitialTrain, memo1).resources.sorted()
        w = w.copy(trains = listOf(rawInitialTrain.copy(reservation = sortedRes)))
        w = WorldMovementEngine.solveRuns(w)
        val t0 = w.trains[0]
        assertTrue(t0.times!!.run!!.hasSolvedCurve)
        lines += "start_move|now=${w.now.seconds}|runLen=${t0.times.run.length}|runSec=${t0.times.run.seconds}|res=${t0.reservation.size}"
        val share = WorldMovementEngine.travelShare(w, t0, w.now, memo1, ops1)
        val shares = longArrayOf(0L, 1L, 2L, 5L, 10L, 15L, 20L).joinToString(",") { k -> "$k:${share(k)}" }
        lines += "share|$shares"
        val endSec = WorldMovementEngine.secondsUntilARouteEnds(w, w.now, 60L - w.now.secondOfMinute, memo1, ops1)
        val nextEv = WorldMovementEngine.nextServiceEvent(w, w.now)
        val wholeMin = WorldMovementEngine.wholeMinutesUntilNextServiceEvent(w, passengersWaiting = false)
        lines += "events|endSec=${endSec ?: -1L}|nextEv=${nextEv?.seconds ?: -1L}|wholeMin=${wholeMin ?: -1L}"

        val audit = WorldMovementEngine.AnswerAudit()
        var stepW = w
        val dm = WorldMovementEngine.MovementMemo(Unit)
        for (step in 0 until 30) {
            val start = stepW.now
            val moveRes = WorldMovementEngine.moveTrains(stepW, start, 1L, dm, ops1, answerAudit = audit)
            stepW = moveRes.world.copy(now = GameTime(start.seconds + 1L))
            val dropRes = WorldMovementEngine.dropRunsHeldUp(stepW, stepW.now, dm, ops1)
            stepW = dropRes.world
            val arrRes = WorldMovementEngine.recordArrivals(stepW, ops1)
            stepW = arrRes.world
            val extRes = WorldMovementEngine.extendAuthorities(stepW, dm, ops1)
            stepW = extRes.world
            val off = stepW.trains[0].position?.offset ?: -1L
            lines += "step|$step|m=${moveRes.moved}|d=${dropRes.dropped}|a=${arrRes.arrived}|e=${extRes.extended}|off=$off|res=${stepW.trains[0].reservation.size}|exec=${fmtExec(stepW.trains[0].execution)}"
            if (arrRes.arrived) break
        }
        lines += "audit_checked=${audit.checked}"

        // Slow-curve nextRunMove & wholeMinutesUntilNextServiceEvent
        val slowRun = ServiceRun(start = GameTime(0L), length = 10L, seconds = 3_000L)
        val slowTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 3_072L),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(0L)),
                ScheduledStop(st2, GameTime(10_000L), GameTime(10_000L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L), departure = GameTime(0L), run = slowRun),
        )
        for (sec in longArrayOf(0L, 60L, 120L, 300L, 600L, 1_500L, 2_999L, 3_000L)) {
            val slowW = WorldMovementEngine.MovementWorld(now = GameTime(sec), network = net1, trains = listOf(slowTrain))
            val wm = WorldMovementEngine.wholeMinutesUntilNextServiceEvent(slowW, passengersWaiting = false)
            lines += "slow_wm|$sec|${wm?.toString() ?: "nil"}"
        }

        // runDelay sweep
        val sampleRun = ServiceRun(start = GameTime(600L), length = 5_120L, seconds = 60L)
        val sampleCurve = sampleRun.curve(RollingStockPerformance.STANDARD)!!
        for (cov in longArrayOf(-1L, 0L, 500L, 1_000L, 2_500L, 5_000L, 5_120L)) {
            for (atSec in longArrayOf(599L, 600L, 615L, 630L, 660L, 700L)) {
                val d = WorldMovementEngine.runDelay(sampleRun, sampleCurve, cov, GameTime(atSec))
                lines += "rundelay|cov=$cov|at=$atSec|d=${d?.toString() ?: "nil"}"
            }
        }

        // TrackCover.covers sweep
        val rng = SplitMix64(0x2195_0006uL)
        for (i in 0 until 100) {
            val len = rng.nextLong(1_024L, 16_384L)
            val a = rng.nextLong(0L, len)
            val b = rng.nextLong(a, len)
            val s0 = rng.nextLong(0L, len - 1L)
            val s1 = rng.nextLong(s0 + 1L, len)
            val span = TrackSpan(TrackEdgeID.edge(1L), s0, s1)
            lines += "covers|$i|${WorldMovementEngine.trackCoverCovers(a, b, span, len)}"
        }

        // Two-edge following & secondsUntilARouteFrees + secondsUntilTrafficChanges
        val net2 = TrackResourcesNetwork(
            nodes = listOf(
                TrackResourcesNode(TrackNodeID.node(1L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
                TrackResourcesNode(
                    TrackNodeID.node(2L),
                    listOf(
                        TrackResourcesNodeEnd(TrackEdgeID.edge(1L), listOf(TrackEdgeID.edge(2L))),
                        TrackResourcesNodeEnd(TrackEdgeID.edge(2L), listOf(TrackEdgeID.edge(1L))),
                    ),
                ),
                TrackResourcesNode(TrackNodeID.node(3L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(2L)))),
            ),
            edges = listOf(
                TrackResourcesEdge(TrackEdgeID.edge(1L), TrackNodeID.node(1L), TrackNodeID.node(2L), 48_976L),
                TrackResourcesEdge(TrackEdgeID.edge(2L), TrackNodeID.node(2L), TrackNodeID.node(3L), 100_000L),
            ),
            platforms = listOf(
                TrackPlatform(1L, TrackEdgeID.edge(1L), 1_024L, 5_120L),
                TrackPlatform(2L, TrackEdgeID.edge(2L), 90_000L, 96_000L),
            ),
        )
        val fNow = GameTime(6L * 3_600L)
        val ft1 = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 40_000L),
            movement = TrainCoreMovement(rate = 60_000L, cursor = 0, edges = listOf(TrackEdgeID.edge(2L)), end = 96_000L),
            timetable = listOf(
                ScheduledStop(StationID(1L), fNow, fNow),
                ScheduledStop(StationID(2L), GameTime(fNow.seconds + 300L), GameTime(fNow.seconds + 360L)),
                ScheduledStop(StationID(1L), GameTime(fNow.seconds + 600L), GameTime(fNow.seconds + 600L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(fNow, departure = fNow),
        )
        val ft2 = WorldDepartureEngine.SimTrain(
            id = TrainID(2L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 5_120L),
            movement = TrainCoreMovement(rate = 60_000L, cursor = 0, edges = emptyList(), end = 5_120L),
            timetable = listOf(
                ScheduledStop(StationID(1L), fNow, fNow),
                ScheduledStop(StationID(2L), GameTime(fNow.seconds + 300L), GameTime(fNow.seconds + 300L)),
            ),
        )
        val fw = WorldMovementEngine.MovementWorld(
            now = fNow,
            network = net2,
            trains = listOf(ft1, ft2),
            lines = listOf(TrainLineIndexLine(id = 1L, trains = listOf(1L, 2L))),
            isTrafficControlEnabled = true,
            blockSections = true,
        )
        val cand = ft2.copy(
            movement = TrainCoreMovement(rate = 60_000L, cursor = 0, edges = listOf(TrackEdgeID.edge(2L)), end = 96_000L),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(fNow, departure = fNow),
        )
        val ops2 = twoEdgeFollowingMovementOps()
        val fMemo = WorldMovementEngine.MovementMemo(Unit)
        val moves = LinkedHashMap<Long, WorldMovementEngine.MoveSnapshot>()
        val freed = WorldMovementEngine.secondsUntilARouteFrees(
            world = fw,
            held = listOf(WorldDepartureEngine.HeldRoute(candidate = cand)),
            from = fNow,
            within = 60L,
            moves = moves,
            memo = fMemo,
            ops = ops2,
        )
        lines += "frees|freed=${freed?.toString() ?: "nil"}|probes=${moves.keys.sorted().joinToString(",")}"

        val tPlan = WorldMovementEngine.TrafficPlan(
            services = listOf(
                WorldMovementEngine.TrafficService(
                    trainId = TrainID(1L),
                    points = listOf(
                        WorldMovementEngine.TrafficPoint(station = StationID(2L), stop = 1, cycle = 0L, calls = true),
                    ),
                ),
            ),
            waits = listOf(
                WorldMovementEngine.TrafficWait(
                    train = TrainID(2L),
                    station = StationID(2L),
                    stop = 1,
                    cycle = 0L,
                    other = TrainID(1L),
                    otherStop = 1,
                    otherCycle = 0L,
                    departure = GameTime(fNow.seconds + 45L),
                ),
            ),
        )
        val tc1 = WorldMovementEngine.secondsUntilTrafficChanges(fw, tPlan, fNow, 60L, fMemo, ops2)
        val fwClose = fw.copy(
            trains = listOf(
                ft1.copy(
                    position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(2L), TrackEdgeDirection.FORWARD), 80_000L),
                    movement = TrainCoreMovement(rate = 60_000L, cursor = 0, edges = emptyList(), end = 96_000L),
                ),
                ft2,
            ),
        )
        val tc2 = WorldMovementEngine.secondsUntilTrafficChanges(fwClose, tPlan, fNow, 60L, fMemo, ops2)
        lines += "traffic_changes|tc1=${tc1?.toString() ?: "nil"}|tc2=${tc2?.toString() ?: "nil"}"

        assertEquals(182, lines.size)
        assertEquals(
            "377c9db4960d35f185269640d18553aced7074470f4429c324ff03c03d3eedee",
            sha256(lines.joinToString("\n")),
        )
    }

    // endregion

    // region 3. Targeted branch and boundary tests across all 6 engines

    @Test
    fun savedGameEngineEnforcesVersionBoundariesAndMigrationOrder() {
        val err0 = assertThrows(MultiRegionDecodingException::class.java) { SavedGameEngine.decodePlan(0L) }
        assertEquals("Save version 0 does not exist.", err0.message)
        val errFuture = assertThrows(MultiRegionDecodingException::class.java) { SavedGameEngine.decodePlan(132L) }
        assertEquals("The save is version 132; this build reads up to version 131.", errFuture.message)

        // Check exact threshold transitions
        assertTrue(SavedGameEngine.decodePlan(4L).madeBeforeSpacing)
        assertFalse(SavedGameEngine.decodePlan(5L).madeBeforeSpacing)
        assertEquals(3L, SavedGameEngine.decodePlan(75L).moneyDecodingScale)
        assertEquals(1L, SavedGameEngine.decodePlan(76L).moneyDecodingScale)

        // Only version 72 includes SEED_BOUGHT_TILES_ROADS, and it runs first!
        val v71 = SavedGameEngine.decodePlan(71L).migrations
        val v72 = SavedGameEngine.decodePlan(72L).migrations
        val v73 = SavedGameEngine.decodePlan(73L).migrations
        assertFalse(SavedGameEngine.MigrationStep.SEED_BOUGHT_TILES_ROADS in v71)
        assertEquals(SavedGameEngine.MigrationStep.SEED_BOUGHT_TILES_ROADS, v72.first())
        assertEquals(7, v72.size)
        assertFalse(SavedGameEngine.MigrationStep.SEED_BOUGHT_TILES_ROADS in v73)

        assertEquals(
            listOf(SavedGameEngine.MigrationStep.LAY_GUIDEWAYS, SavedGameEngine.MigrationStep.LAY_GAUGES),
            SavedGameEngine.decodePlan(111L).migrations,
        )
        assertEquals(
            listOf(SavedGameEngine.MigrationStep.LAY_GAUGES),
            SavedGameEngine.decodePlan(112L).migrations,
        )
        assertEquals(
            listOf(SavedGameEngine.MigrationStep.LAY_GAUGES),
            SavedGameEngine.decodePlan(113L).migrations,
        )
        assertTrue(SavedGameEngine.decodePlan(114L).migrations.isEmpty())
        assertTrue(SavedGameEngine.decodePlan(131L).migrations.isEmpty())

        // Verify exact execution trace order on version 72
        val trace = ArrayList<String>()
        val hooks = object : SavedGameEngine.MigrationHooks<String> {
            override fun decodeWorld(json: JsonValue, moneyDecodingScale: Long, madeBeforeSpacing: Boolean): String {
                trace += "decode(scale=$moneyDecodingScale,preSpacing=$madeBeforeSpacing)"
                return "w"
            }
            override fun seedBoughtTilesRoads(world: String): String = world.also { trace += "roads" }
            override fun convertHighSpeedFaresToNewTaiwanDollars(world: String): String = world.also { trace += "hsf" }
            override fun reclassifyNightMarkets(world: String): String = world.also { trace += "night" }
            override fun reclassifySightKinds(world: String): String = world.also { trace += "sight" }
            override fun reclassifyHarbours(world: String): String = world.also { trace += "harbour" }
            override fun layGuideways(world: String): String = world.also { trace += "guideway" }
            override fun layGauges(world: String): String = world.also { trace += "gauge" }
        }
        SavedGameEngine.decode("""{"saveVersion":72,"world":{}}""", hooks)
        assertEquals(
            listOf("decode(scale=3,preSpacing=false)", "roads", "hsf", "night", "sight", "harbour", "guideway", "gauge"),
            trace,
        )
        assertThrows(MultiRegionDecodingException::class.java) {
            SavedGameEngine.inspectEnvelope("""{"saveVersion":131}""")
        }
    }

    @Test
    fun legacyGridBoundsFromTileSizeAndOccupiedOrder() {
        assertNull(LegacyGridEngine.boundsFromTileSize(0L, 1L))
        assertNull(LegacyGridEngine.boundsFromTileSize(1_025L, 1L))
        assertEquals(CatalogWorldBounds(1_048_576L, 1_048_576L), LegacyGridEngine.boundsFromTileSize(1_024L, 1_024L))

        // Entry 0 is empty, entry 1 is track -> Swift decodes full array before .first, so F3c error wins!
        val ex = assertThrows(MultiRegionDecodingException::class.java) {
            LegacyGridEngine.decodeLegacyMapBounds(
                """{"width":4,"height":4,"occupied":[{"x":1,"y":1,"tile":{"empty":{}}},{"x":2,"y":2,"tile":{"track":{}}}]}""",
            )
        }
        assertTrue(ex.message!!.contains("the grid was removed in Stage F3c"))
    }

    @Test
    fun multiRegionContractsHandlesExtremesAndSparseJson() {
        val empty = MultiRegionContractsEngine.RegionStatisticalSnapshot.emptyLedgerFor(RegionID.JP_KANSAI)
        assertEquals(
            empty,
            MultiRegionContractsEngine.RegionStatisticalSnapshot.fromJson("""{"regionID":"jp-kansai","capturedAtSeconds":0}"""),
        )
        val minimalHandover = MultiRegionContractsEngine.PortalHandover.fromJson(
            """{"portalID":"portal-kanmon","fromRegion":"fukuoka","toRegion":"jp-sanyo","direction":"down","trainNumber":"Mizuho 600","serviceTier":"mizuho","rollingStockID":"n700-8000","carCount":8,"crossingTimeSeconds":0}""",
        )
        assertEquals(0L, minimalHandover.delaySeconds)
        assertEquals(MultiRegionContractsEngine.PortalHandover.AboardPassengers.EMPTY, minimalHandover.aboardPassengers)
        assertFalse(minimalHandover.isFollowed)
        assertFalse(MultiRegionJson.encode(minimalHandover).contains("cameraFollowToken"))

        // Neutral cab (throttle=0, brake=0) is valid and still counts as followed
        val neutral = MultiRegionContractsEngine.PortalHandover.create(
            portalID = "portal-kanmon",
            fromRegion = RegionID.FUKUOKA,
            toRegion = RegionID.JP_SANYO,
            direction = MultiRegionContractsEngine.PortalHandover.Direction.DOWN,
            trainNumber = "Sakura 1",
            serviceTier = "sakura",
            rollingStockID = "n700",
            carCount = 8L,
            crossingTimeSeconds = 0L,
            delaySeconds = 0L,
            aboardPassengers = MultiRegionContractsEngine.PortalHandover.AboardPassengers.EMPTY,
            manualDriveThrottle = 0L,
            brakeStep = 0L,
            speedKmh = 0L,
        )
        assertNotNull(neutral)
        assertTrue(neutral!!.isFollowed)

        // Power and brake together refused
        assertNull(
            MultiRegionContractsEngine.PortalHandover.create(
                portalID = "portal-kanmon",
                fromRegion = RegionID.FUKUOKA,
                toRegion = RegionID.JP_SANYO,
                direction = MultiRegionContractsEngine.PortalHandover.Direction.DOWN,
                trainNumber = "Sakura 1",
                serviceTier = "sakura",
                rollingStockID = "n700",
                carCount = 8L,
                crossingTimeSeconds = 0L,
                delaySeconds = 0L,
                aboardPassengers = MultiRegionContractsEngine.PortalHandover.AboardPassengers.EMPTY,
                manualDriveThrottle = 1L,
                brakeStep = 1L,
            ),
        )
    }

    @Test
    fun worldDeparturePriorityWaterfallTurnOwedAndPlatformListFallback() {
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val e1 = TrackEdgeID.edge(1L)
        val e2 = TrackEdgeID.edge(2L)
        val p1 = TrackPlatform(st2.rawValue, e1, 1_000L, 3_000L)
        val p2 = TrackPlatform(st2.rawValue, e2, 1_000L, 3_000L)
        val pref = LineRoutePreferenceEngine.LineRoutePreference(
            from = 0,
            to = 1,
            tracks = emptyList(),
            platform = p1,
            alternates = listOf(p2),
        )
        val train = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 1_000L),
            movement = TrainCoreMovement(rate = 1_000L, cursor = 0, edges = emptyList(), end = 1_000L),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(60L)),
                ScheduledStop(st2, GameTime(180L), GameTime(240L)),
            ),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L), exchangeEnd = GameTime(10L), closing = GameTime(51L)),
        )
        val world = WorldDepartureEngine.DepartureWorld(
            now = GameTime(60L),
            trains = listOf(train),
            edgeLengths = mapOf(e1 to 5_000L, e2 to 5_000L),
            isTrafficControlEnabled = false,
            blockSections = false,
        )

        // Decision 755: traffic control off falls back to second platform in platformList when primary has no preferredPath
        val altPath = WorldDepartureEngine.TrainPath(
            traversals = listOf(TrackTraversal(e2, TrackEdgeDirection.FORWARD)),
            end = 3_000L,
            distance = 3_000L,
        )
        val ops = object : BaseDepartureOps() {
            override fun routePreference(
                world: WorldDepartureEngine.DepartureWorld,
                train: WorldDepartureEngine.SimTrain,
                from: Int,
                to: Int,
                memo: Unit,
            ): LineRoutePreferenceEngine.LineRoutePreference = pref

            override fun preferredPath(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                preference: LineRoutePreferenceEngine.LineRoutePreference,
                length: Long,
                memo: Unit,
            ): WorldDepartureEngine.TrainPath? = if (preference.platform == p2) altPath else null
        }
        val lv = WorldDepartureEngine.preferredLeaving(world, train, 0, 0L, Unit, ops)
        assertTrue(lv is WorldDepartureEngine.Leaving.SetsOff)
        assertEquals(listOf(e2), (lv as WorldDepartureEngine.Leaving.SetsOff).train.movement.edges)

        // Decision 718: granted scheduled route blocked by turnOwed appends scheduled to HeldRoute.whole
        val schedPath = WorldDepartureEngine.TrainPath(
            traversals = listOf(TrackTraversal(e2, TrackEdgeDirection.FORWARD)),
            end = 3_000L,
            distance = 3_000L,
        )
        val defaultPath = WorldDepartureEngine.TrainPath(
            traversals = listOf(TrackTraversal(e1, TrackEdgeDirection.FORWARD)),
            end = 3_000L,
            distance = 2_000L,
        )
        val turnOwedOps = object : BaseDepartureOps() {
            override fun path(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                eligible: Set<WorldDepartureEngine.Berth>?,
                keepingLeft: Boolean,
                memo: Unit,
            ): WorldDepartureEngine.TrainPath = defaultPath

            override fun scheduledPath(
                world: WorldDepartureEngine.DepartureWorld,
                train: WorldDepartureEngine.SimTrain,
                from: TrainCorePosition,
                to: StationID,
                plan: Unit,
                memo: Unit,
            ): WorldDepartureEngine.ChosenPath = WorldDepartureEngine.ChosenPath(schedPath, seconds = 120L)

            override fun reserving(
                world: WorldDepartureEngine.DepartureWorld,
                train: WorldDepartureEngine.SimTrain,
                following: Boolean,
                memo: Unit,
            ): WorldDepartureEngine.Reserving = WorldDepartureEngine.Reserving.Granted(train)

            override fun turnOwed(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: Unit): TrainID =
                TrainID(99L)
        }
        val held = ArrayList<WorldDepartureEngine.HeldRoute>()
        val unroutable = HashSet<TrainID>()
        val res = WorldDepartureEngine.departService(
            world = world.copy(isTrafficControlEnabled = true),
            index = 0,
            at = GameTime(60L),
            unroutable = unroutable,
            held = held,
            memo = WorldDispatchEngine.DispatchMemo(Unit),
            ops = turnOwedOps,
        )
        assertFalse(res.changed)
        assertEquals(1, held.size)
        assertEquals(listOf(e1), held[0].candidate.movement.edges)
        assertEquals(1, held[0].whole.size)
        assertEquals(listOf(e2), held[0].whole[0].movement.edges)
    }

    @Test
    fun worldDispatchCoversGoOnSetOffMakeWayAndStepDwellWholeMinuteBoarding() {
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val e1 = TrackEdgeID.edge(1L)
        val train = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = 3_072L),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(120L)),
                ScheduledStop(st2, GameTime(240L), GameTime(240L)),
            ),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(arrival = GameTime(0L), exchangeEnd = GameTime(12L)),
        )
        val world = WorldDispatchEngine.DispatchWorld(
            now = GameTime(60L),
            trains = listOf(train),
            lines = listOf(WorldDispatchEngine.DispatchLine(id = 1L, stops = listOf(st1, st2), trains = listOf(TrainID(1L)))),
            edgeLengths = mapOf(e1 to 8_192L),
        )

        var boardedCalls = 0
        val dwellOps = object : BaseDispatchOps() {
            override fun doorCrowd(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID, atStation: StationID): Long = 500L
            override fun boardPassengers(
                world: WorldDispatchEngine.DispatchWorld,
                train: WorldDepartureEngine.SimTrain,
                atStop: Int,
            ): Pair<WorldDispatchEngine.DispatchWorld, Long> {
                boardedCalls += 1
                return world to 20L
            }
        }
        val memo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
        val step = WorldDispatchEngine.stepDwell(world, 0, GameTime(60L), memo, dwellOps)
        assertTrue(step.changed)
        assertEquals(1, boardedCalls)
        // 20 pax at 8 pax/s with crowd 500‰ -> exchangeSeconds(20, crowd = 500)
        val expectedEx = 60L + train.exchangeSeconds(20L, crowd = 500L)
        assertEquals(GameTime(expectedEx), step.world.trains[0].times?.exchangeEnd)

        // makeWayForDepot builds empty run & counts deadhead
        var deadheadLogged = 0L
        val makeWayOps = object : BaseDispatchOps() {
            override fun depotBoundMakingWay(
                world: WorldDispatchEngine.DispatchWorld,
                memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>,
            ): WorldDispatchEngine.DepotMakeWay = WorldDispatchEngine.DepotMakeWay(train, st2, 5_120L)

            override fun stationsStoppedAt(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID): List<StationID> =
                listOf(st1)

            override fun countLineDeadhead(
                world: WorldDispatchEngine.DispatchWorld,
                distance: Long,
                lineId: Long,
            ): WorldDispatchEngine.DispatchWorld {
                deadheadLogged += distance
                return world
            }
        }
        val mw = WorldDispatchEngine.makeWayForDepot(world, memo, makeWayOps)
        assertEquals(TrainID(1L), mw.trainId)
        assertEquals(5_120L, deadheadLogged)
        assertEquals(5_120L, mw.world.lines[0].deadheadDistance)
        assertTrue(mw.world.trains[0].isDeadheading)
        assertEquals(ServiceDwellExecution.TravellingToStop(1, 0L), mw.world.trains[0].execution)

        // setOff keeps trafficVisits and applies switch throw delay
        val thrownRun = ServiceRun(start = GameTime(64L), length = 5_120L, seconds = 26L)
        val visit = HeadwayOvTrafficVisit(station = st1.rawValue, stop = 0, cycle = 0L, arrival = GameTime(0L), departure = GameTime(60L))
        var depLogged = false
        val setOffOps = object : BaseDispatchOps() {
            override fun recordTrafficDeparture(world: WorldDispatchEngine.DispatchWorld, index: Int): WorldDispatchEngine.DispatchWorld {
                val ts = world.trains.toMutableList()
                ts[index] = ts[index].copy(trafficVisits = listOf(visit))
                return world.copy(trains = ts)
            }

            override fun runAfterThrowingSwitches(
                world: WorldDispatchEngine.DispatchWorld,
                train: WorldDepartureEngine.SimTrain,
            ): ServiceRun = thrownRun

            override fun logDeparture(
                world: WorldDispatchEngine.DispatchWorld,
                trainId: TrainID,
                fromStation: StationID,
            ): WorldDispatchEngine.DispatchWorld {
                depLogged = true
                return world
            }
        }
        val departedTrain = train.copy(
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L), departure = GameTime(60L), run = ServiceRun(GameTime(60L), 5_120L, 26L)),
        )
        val afterSetOff = WorldDispatchEngine.setOff(world, 0, departedTrain, setOffOps)
        assertTrue(depLogged)
        assertEquals(listOf(visit), afterSetOff.trains[0].trafficVisits)
        assertEquals(thrownRun, afterSetOff.trains[0].times?.run)
    }

    @Test
    fun worldMovementParityForSwiftEdgeCasesAndRouteStretchesCover() {
        val net = TrackResourcesNetwork(
            nodes = listOf(
                TrackResourcesNode(TrackNodeID.node(1L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
                TrackResourcesNode(TrackNodeID.node(2L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
            ),
            edges = listOf(
                TrackResourcesEdge(TrackEdgeID.edge(1L), TrackNodeID.node(1L), TrackNodeID.node(2L), 8_192L),
            ),
            platforms = listOf(
                TrackPlatform(1L, TrackEdgeID.edge(1L), 1_024L, 3_072L),
            ),
        )

        // Parity with Swift `WorldMovement.swift:62`: event at Long.MAX_VALUE is dropped
        val maxTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            timetable = listOf(ScheduledStop(StationID(1L), GameTime(0L), GameTime(0L))),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(arrival = GameTime(Long.MAX_VALUE - 5L)),
        )
        val maxWorld = WorldMovementEngine.MovementWorld(now = GameTime(Long.MAX_VALUE - 5L), network = net, trains = listOf(maxTrain))
        assertNull(WorldMovementEngine.nextServiceEvent(maxWorld, GameTime(Long.MAX_VALUE - 5L)))

        // Decision 2205: a train that cannot move keeps its whole spacing allowance; one that comes to its end pays the way it went
        val stoppedTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 6_000L, cursor = 0, edges = emptyList(), end = 3_072L),
        )
        val spWorld = WorldMovementEngine.MovementWorld(
            now = GameTime(0L),
            network = net,
            trains = listOf(stoppedTrain),
            spacingAllowances = mapOf(TrainID(1L) to WorldMovementEngine.SpacingAllowance(left = 500L, stop = 1, cycle = 0L)),
        )
        val mvRes = WorldMovementEngine.moveTrains(
            spWorld,
            GameTime(0L),
            1L,
            WorldMovementEngine.MovementMemo(Unit),
            singleEdgeMovementOps(),
        )
        assertFalse(mvRes.moved)
        assertEquals(500L, mvRes.world.spacingAllowances[TrainID(1L)]?.left)
        val nearEnd = spWorld.copy(trains = listOf(stoppedTrain.copy(movement = stoppedTrain.movement.copy(end = 3_072L + 150L))))
        fun moved(world: WorldMovementEngine.MovementWorld, second: Long, span: Long) = WorldMovementEngine.moveTrains(
            world, GameTime(second), span, WorldMovementEngine.MovementMemo(Unit), singleEdgeMovementOps(),
        ).world
        val whole = moved(nearEnd, 0L, 60L)
        assertEquals(3_222L, whole.trains[0].position?.offset)
        assertEquals(350L, whole.spacingAllowances[TrainID(1L)]?.left)
        val stepped = (0L until 60L).fold(nearEnd) { world, second -> moved(world, second, 1L) }
        assertEquals(whole.spacingAllowances, stepped.spacingAllowances)

        // routeStretchesCover: fouling node via table bitmask and fallback, backward traversal, and span binary search
        val stretchFwd = TrackStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 500L, 2_000L)
        val stretchBwd = TrackStretch(InterlockingTraversal(1L, InterlockingDirection.BACKWARD), 500L, 2_000L)
        assertTrue(
            WorldMovementEngine.routeStretchesCover(
                net,
                listOf(stretchFwd),
                TrackResource.Node(TrackNodeID.node(1L)),
                byteArrayOf(1),
            ) { _, _ -> false },
        )
        assertFalse(
            WorldMovementEngine.routeStretchesCover(
                net,
                listOf(stretchFwd),
                TrackResource.Node(TrackNodeID.node(1L)),
                byteArrayOf(0),
            ) { _, _ -> true },
        )
        assertTrue(
            WorldMovementEngine.routeStretchesCover(
                net,
                listOf(stretchBwd),
                TrackResource.Node(TrackNodeID.node(2L)),
                byteArrayOf(), // empty table triggers fallback callback
            ) { _, node -> node == TrackNodeID.node(2L) },
        )
        val realSpan = net.spans(TrackEdgeID.edge(1L)).first { it.start == 1_024L }
        val fakeSpan = TrackSpan(TrackEdgeID.edge(1L), 1_024L, 1_500L)
        assertTrue(
            WorldMovementEngine.routeStretchesCover(net, listOf(stretchFwd), TrackResource.Span(realSpan), byteArrayOf()) { _, _ -> false },
        )
        assertFalse(
            WorldMovementEngine.routeStretchesCover(net, listOf(stretchFwd), TrackResource.Span(fakeSpan), byteArrayOf()) { _, _ -> false },
        )

        // wholeMinutesUntilNextServiceEvent returns 0 while doors are open and passengers are waiting or readyAt >= now
        val openDoorsTrain = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            timetable = listOf(ScheduledStop(StationID(1L), GameTime(0L), GameTime(600L))),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(arrival = GameTime(0L), exchangeEnd = GameTime(10L), closing = null),
        )
        val openW = WorldMovementEngine.MovementWorld(
            now = GameTime(60L),
            network = net,
            trains = listOf(openDoorsTrain),
            passengers = listOf(WorldMovementEngine.StationWaitingReadiness(listOf(GameTime(120L)))),
        )
        assertEquals(0L, WorldMovementEngine.wholeMinutesUntilNextServiceEvent(openW, passengersWaiting = false))
        assertEquals(
            0L,
            WorldMovementEngine.wholeMinutesUntilNextServiceEvent(openW.copy(passengers = emptyList()), passengersWaiting = true),
        )
    }

    @Test
    fun worldDepartureLookaheadLineAgainstUnroutableAndCurveLimits() {
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val st3 = StationID(3L)
        val e1 = TrackEdgeID.edge(1L)
        val e2 = TrackEdgeID.edge(2L)
        val deadBerth = WorldDepartureEngine.Berth(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_000L)
        val goodBerth = WorldDepartureEngine.Berth(TrackTraversal(e2, TrackEdgeDirection.FORWARD), 3_000L)
        val deadPath = WorldDepartureEngine.TrainPath(listOf(TrackTraversal(e1, TrackEdgeDirection.FORWARD)), 3_000L, 2_000L)
        val goodPath = WorldDepartureEngine.TrainPath(listOf(TrackTraversal(e2, TrackEdgeDirection.FORWARD)), 3_000L, 2_500L)
        val onwardPath = WorldDepartureEngine.TrainPath(listOf(TrackTraversal(e2, TrackEdgeDirection.FORWARD)), 4_000L, 1_000L)

        val train = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 1_000L),
            movement = TrainCoreMovement(rate = 1_000L, cursor = 0, edges = emptyList(), end = 1_000L),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(60L)),
                ScheduledStop(st2, GameTime(180L), GameTime(240L)),
                ScheduledStop(st3, GameTime(360L), GameTime(360L)),
            ),
            execution = ServiceDwellExecution.WaitingAtStop(0, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L), exchangeEnd = GameTime(10L), closing = GameTime(51L)),
        )
        val world = WorldDepartureEngine.DepartureWorld(
            now = GameTime(60L),
            trains = listOf(train),
            edgeLengths = mapOf(e1 to 5_000L, e2 to 5_000L),
        )

        // Decision 735: lookahead avoids deadBerth (no way on to st3) and reroutes to goodBerth
        val lookaheadOps = object : BaseDepartureOps() {
            override fun path(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                eligible: Set<WorldDepartureEngine.Berth>?,
                keepingLeft: Boolean,
                memo: Unit,
            ): WorldDepartureEngine.TrainPath? = when {
                toStation == st2 && eligible == null -> deadPath
                toStation == st2 && eligible == setOf(goodBerth) -> goodPath
                toStation == st3 && from.traversal.edge == e2 -> onwardPath
                else -> null
            }

            override fun berthEndingAt(
                world: WorldDepartureEngine.DepartureWorld,
                path: WorldDepartureEngine.TrainPath,
                from: TrackTraversal,
            ): WorldDepartureEngine.Berth? = if (path == deadPath) deadBerth else goodBerth

            override fun berths(world: WorldDepartureEngine.DepartureWorld, station: StationID, length: Long) =
                if (station == st2) listOf(deadBerth, goodBerth) else emptyList()
        }
        val lv = WorldDepartureEngine.leaving(world, train, 0, 0L, Unit, lookaheadOps)
        assertTrue(lv is WorldDepartureEngine.Leaving.SetsOff)
        assertEquals(2_500L, (lv as WorldDepartureEngine.Leaving.SetsOff).distance)
        assertEquals(listOf(e2), lv.train.movement.edges)

        // Decision 217/306: real timetable keeps curve limits when timetabled fits even if late scheduled=1 does not,
        // and drops them when timetabled itself cannot fit
        val tightLimits = listOf(TrackSpeedLimit(start = 1_000L, end = 49_000L, speed = 30L))
        val limitOps = object : BaseDepartureOps() {
            override fun followsRealTimetable(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain) = true
            override fun speedLimitsAhead(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, distance: Long) =
                tightLimits
        }
        val runKeep = WorldDepartureEngine.run(world, train, length = 50_000L, scheduled = 1L, timetabled = 600L, ops = limitOps)
        assertNotNull(runKeep)
        assertEquals(tightLimits, runKeep!!.limits)
        val runDrop = WorldDepartureEngine.run(world, train, length = 50_000L, scheduled = 40L, timetabled = 40L, ops = limitOps)
        assertNotNull(runDrop)
        assertTrue(runDrop!!.limits.isEmpty())

        // unroutable caching & waitsForPlatform without adding to held
        var pathCalls = 0
        val noRouteOps = object : BaseDepartureOps() {
            override fun path(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                eligible: Set<WorldDepartureEngine.Berth>?,
                keepingLeft: Boolean,
                memo: Unit,
            ): WorldDepartureEngine.TrainPath? {
                pathCalls += 1
                return null
            }
        }
        val unroutable = HashSet<TrainID>()
        val held = ArrayList<WorldDepartureEngine.HeldRoute>()
        val memo = WorldDispatchEngine.DispatchMemo(Unit)
        assertFalse(WorldDepartureEngine.departService(world, 0, GameTime(60L), unroutable, held, memo, noRouteOps).changed)
        assertTrue(train.id in unroutable)
        assertEquals(1, pathCalls)
        assertFalse(WorldDepartureEngine.departService(world, 0, GameTime(60L), unroutable, held, memo, noRouteOps).changed)
        assertEquals(1, pathCalls)

        val waitPlatOps = object : BaseDepartureOps() {
            override fun path(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                eligible: Set<WorldDepartureEngine.Berth>?,
                keepingLeft: Boolean,
                memo: Unit,
            ) = deadPath

            override fun waitsForPlatform(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain) = true
        }
        assertFalse(WorldDepartureEngine.departService(world, 0, GameTime(60L), HashSet(), held, memo, waitPlatOps).changed)
        assertTrue(held.isEmpty())
    }

    @Test
    fun worldDispatchCoversRunsGoOnResumeRunChangeBerthAndReadyTripMemo() {
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val e1 = TrackEdgeID.edge(1L)
        val run = LineRunsEngine.LineRun(
            from = 0,
            to = 1,
            times = listOf(LineRunsEngine.LineRunTime(600L, 600L), LineRunsEngine.LineRunTime(720L, 720L)),
        )
        val t1 = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = 3_072L),
            isStandingAside = true,
        )
        val runLine = WorldDispatchEngine.DispatchLine(
            id = 1L,
            stops = listOf(st1, st2),
            trains = listOf(TrainID(1L)),
            runs = listOf(run),
            runDays = listOf(null),
        )
        val w = WorldDispatchEngine.DispatchWorld(
            now = GameTime(600L),
            trains = listOf(t1),
            lines = listOf(runLine),
            edgeLengths = mapOf(e1 to 8_192L),
            realisticOperation = true,
        )

        var holderSwaps = 0
        val runOps = object : BaseDispatchOps() {
            override fun exchangeHolders(memo: TrainLineIndex, store: Unit) {
                holderSwaps += 1
            }

            override fun dueRuns(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex) =
                listOf(WorldDispatchEngine.DueRun(0, 0L))

            override fun readyRunTrain(
                world: WorldDispatchEngine.DispatchWorld,
                line: WorldDispatchEngine.DispatchLine,
                run: LineRunsEngine.LineRun,
                day: Long,
                memo: TrainLineIndex,
            ) = WorldDispatchEngine.ReadyRun(
                index = 0,
                timetable = listOf(
                    ScheduledStop(st1, GameTime(600L), GameTime(600L)),
                    ScheduledStop(st2, GameTime(720L), GameTime(720L)),
                ),
            )
        }
        val memo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
        val disp = WorldDispatchEngine.dispatchTrains(w, memo, runOps)
        assertTrue(disp.dispatched)
        assertEquals(2, holderSwaps)
        assertEquals(0L, disp.world.lines[0].runDays[0])
        assertFalse(disp.world.trains[0].isStandingAside)

        // resumeRun drops expired run and starts a new one from stand
        val expiredRun = ServiceRun(start = GameTime(600L), length = 5_120L, seconds = 20L)
        val travelling = t1.copy(
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = null),
            timetable = listOf(
                ScheduledStop(st1, GameTime(600L), GameTime(600L)),
                ScheduledStop(st2, GameTime(720L), GameTime(720L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(600L), departure = GameTime(600L), run = expiredRun),
        )
        val resumeW = w.copy(now = GameTime(630L), trains = listOf(travelling))
        val resumeOps = object : BaseDispatchOps() {
            override fun routeStretches(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                WorldDepartureEngine.RouteStretches(
                    listOf(TrackStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3_072L, 8_192L)),
                    moves = true,
                )

            override fun travellingOneUnit(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                WorldDispatchEngine.TravelStep(
                    TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_073L),
                    0,
                )
        }
        val resumed = WorldDispatchEngine.resumeRun(resumeW, 0, GameTime(630L), resumeOps)
        assertTrue(resumed.changed)
        assertEquals(GameTime(630L), resumed.world.trains[0].times?.run?.start)
        assertEquals(90L, resumed.world.trains[0].times?.run?.seconds) // 720 - 630 = 90s remaining under realisticOperation

        // Decision 2205: held past its scheduled arrival, it still goes on under the curve limits its timetable's
        // 120 s for the leg fit under; only where those do not fit does it go without.
        fun lateRun(limits: List<TrackSpeedLimit>) = WorldDispatchEngine.resumeRun(
            resumeW.copy(now = GameTime(1_500L)),
            0,
            GameTime(1_500L),
            object : BaseDispatchOps() {
                override fun routeStretches(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                    resumeOps.routeStretches(world, train)

                override fun travellingOneUnit(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                    resumeOps.travellingOneUnit(world, train)

                override fun departureOps() = object :
                    WorldDepartureEngine.DepartureOps<Unit, TrainLineIndex, TrainLineIndex, WorldDispatchEngine.DispatchMemo<TrainLineIndex>>
                    by resumeOps.departureOps() {
                    override fun followsRealTimetable(
                        world: WorldDepartureEngine.DepartureWorld,
                        train: WorldDepartureEngine.SimTrain,
                    ) = true

                    override fun speedLimitsAhead(
                        world: WorldDepartureEngine.DepartureWorld,
                        train: WorldDepartureEngine.SimTrain,
                        distance: Long,
                    ) = limits
                }
            },
        ).world.trains[0].times!!.run!!
        val gentle = listOf(TrackSpeedLimit(start = 1_000L, end = 4_000L, speed = 10L))
        val late = lateRun(gentle)
        assertEquals(gentle, late.limits)
        val crawl = lateRun(listOf(TrackSpeedLimit(start = 0L, end = 5_120L, speed = 1L)))
        assertTrue(crawl.limits.isEmpty())
        assertTrue(late.seconds > crawl.seconds)

        // goOn resumes at passing place, falls through to default & recomputes fastest run
        val held = ArrayList<WorldDepartureEngine.HeldRoute>()
        val goOnOps = object : BaseDispatchOps() {
            override fun goingOn(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) = train
        }
        val gone = WorldDispatchEngine.goOn(resumeW, 0, held, memo, goOnOps)
        assertTrue(gone.changed)
        assertTrue(held.isEmpty())
        assertEquals(25L, gone.world.trains[0].times?.run?.seconds)

        // changeBerth & replacing
        val movedBerth = t1.copy(position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 4_096L))
        val cbOps = object : BaseDispatchOps() {
            override fun berthChange(world: WorldDispatchEngine.DispatchWorld, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>) =
                movedBerth
        }
        val cb = WorldDispatchEngine.changeBerth(w, memo, cbOps)
        assertEquals(TrainID(1L), cb.trainId)
        assertEquals(4_096L, cb.world.trains[0].position?.offset)
        assertEquals(4_096L, WorldDispatchEngine.replacing(w, movedBerth).trains[0].position?.offset)

        // readyTrip memoization & !flexDispatch standing aside deadhead
        var dhCalls = 0
        val dhTrip = LineJourneyEngine.LineTrip(
            turnsFirst = false,
            journey = LineJourneyEngine.LineJourney(
                start = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3_072L),
                legs = emptyList(),
                roundTripSeconds = 60L,
            ),
            deadhead = LineJourneyEngine.DeadheadRun(st2, st1, 30L),
        )
        val rtOps = object : BaseDispatchOps() {
            override fun deadheadTrip(
                world: WorldDispatchEngine.DispatchWorld,
                line: WorldDispatchEngine.DispatchLine,
                service: Int,
                train: WorldDepartureEngine.SimTrain,
                toFirstCallOnly: Boolean,
            ): LineJourneyEngine.LineTrip {
                dhCalls += 1
                assertTrue(toFirstCallOnly)
                return dhTrip
            }
        }
        val rtMemo = WorldDispatchEngine.DispatchMemo(TrainLineIndex())
        val headwayLine = WorldDispatchEngine.DispatchLine(id = 1L, stops = listOf(st1, st2), trains = listOf(TrainID(1L)))
        assertEquals(dhTrip, WorldDispatchEngine.readyTrip(w, t1, headwayLine, 0, rtMemo, rtOps))
        assertEquals(dhTrip, WorldDispatchEngine.readyTrip(w, t1, headwayLine, 0, rtMemo, rtOps))
        assertEquals(1, dhCalls)
    }

    @Test
    fun worldMovementCoversExtendAuthoritiesDropRunsHeldUpAndPunctuality() {
        val net = TrackResourcesNetwork(
            nodes = listOf(
                TrackResourcesNode(TrackNodeID.node(1L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
                TrackResourcesNode(TrackNodeID.node(2L), listOf(TrackResourcesNodeEnd(TrackEdgeID.edge(1L)))),
            ),
            edges = listOf(
                TrackResourcesEdge(TrackEdgeID.edge(1L), TrackNodeID.node(1L), TrackNodeID.node(2L), 8_192L),
            ),
            platforms = listOf(
                TrackPlatform(1L, TrackEdgeID.edge(1L), 1_024L, 3_072L),
                TrackPlatform(2L, TrackEdgeID.edge(1L), 6_144L, 8_192L),
            ),
        )
        val st1 = StationID(1L)
        val st2 = StationID(2L)
        val e1 = TrackEdgeID.edge(1L)

        // 1. dropRunsHeldUp on real-timetable train with traffic control OFF:
        //    non-whole-minute keeps run; whole-minute delays run via runDelay!
        val run = ServiceRun(start = GameTime(0L), length = 5_120L, seconds = 60L)
        val stuck = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 3_072L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = null),
            timetable = listOf(
                ScheduledStop(st1, GameTime(0L), GameTime(0L)),
                ScheduledStop(st2, GameTime(60L), GameTime(60L)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(0L), departure = GameTime(0L), run = run),
        )
        val realOps = object : BaseMovementOps() {
            override fun followsRealTimetable(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain) = true
        }
        val stuckW = WorldMovementEngine.MovementWorld(now = GameTime(30L), network = net, trains = listOf(stuck))
        val memo = WorldMovementEngine.MovementMemo(Unit)
        assertFalse(WorldMovementEngine.dropRunsHeldUp(stuckW, GameTime(30L), memo, realOps).dropped)
        val atMin = WorldMovementEngine.dropRunsHeldUp(stuckW, GameTime(60L), memo, realOps)
        assertTrue(atMin.dropped)
        assertEquals(GameTime(60L), atMin.world.trains[0].times?.run?.start)

        // 2. recordArrivals counts punctuality on final non-deadhead passenger call, skips freight and deadhead
        val arrivedPax = stuck.copy(
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 8_192L),
        )
        val arrivedDeadhead = arrivedPax.copy(id = TrainID(2L), isDeadheading = true)
        val arrivedFreight = arrivedPax.copy(id = TrainID(3L))
        val lates = ArrayList<Pair<Long, Long>>()
        val arrOps = object : BaseMovementOps() {
            override fun countLineTrip(world: WorldMovementEngine.MovementWorld, lineId: Long, lateSeconds: Long): WorldMovementEngine.MovementWorld {
                lates += lineId to lateSeconds
                return world
            }
        }
        val arrW = WorldMovementEngine.MovementWorld(
            now = GameTime(75L),
            network = net,
            trains = listOf(arrivedPax, arrivedDeadhead, arrivedFreight),
            lines = listOf(
                TrainLineIndexLine(id = 10L, trains = listOf(1L, 2L)),
                TrainLineIndexLine(id = 20L, trains = listOf(3L)),
            ),
            freightLineIds = setOf(20L),
            realisticOperation = true,
        )
        val arrRes = WorldMovementEngine.recordArrivals(arrW, arrOps)
        assertTrue(arrRes.arrived)
        assertEquals(listOf(10L to 15L), lates)

        // 3. extendAuthorities: blocked by approachesStandingTrain when !blockSections, granted whole when blockSections=true
        val leaderStanding = stuck.copy(
            id = TrainID(2L),
            position = TrainCorePosition(TrackTraversal(e1, TrackEdgeDirection.FORWARD), 8_192L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 0, edges = emptyList(), end = null),
            execution = null,
            times = null,
        )
        val stretch = TrackStretch(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3_072L, 8_192L)
        val env = WorldMovementEngine.AuthorityEnvelopes(listOf(stretch), listOf(5_120L), emptyList())
        val extOps = object : BaseMovementOps() {
            override fun authority(
                world: WorldMovementEngine.MovementWorld,
                train: WorldDepartureEngine.SimTrain,
                memo: WorldMovementEngine.MovementMemo<Unit>,
            ) = if (train.id == TrainID(1L)) WorldMovementEngine.Authority(1_000L, env) else null

            override fun holder(
                world: WorldMovementEngine.MovementWorld,
                cover: WorldMovementEngine.CoverView,
                except: TrainID,
                holders: Unit,
            ) = TrainID(2L)

            override fun holdersHolding(
                world: WorldMovementEngine.MovementWorld,
                cover: WorldMovementEngine.CoverView,
                except: TrainID,
                holders: Unit,
            ) = listOf(false, true)

            override fun reachToExtend(
                world: WorldMovementEngine.MovementWorld,
                envelopes: WorldMovementEngine.AuthorityEnvelopes,
                beyond: Long,
            ) = 2_000L

            override fun longestAuthority(
                world: WorldMovementEngine.MovementWorld,
                envelopes: WorldMovementEngine.AuthorityEnvelopes,
                from: Long,
                upTo: Long?,
                clearBase: Boolean,
                startLeading: Int,
                clear: (TrackStretch) -> Boolean,
            ) = 4_000L

            override fun followingAuthority(
                world: WorldMovementEngine.MovementWorld,
                envelopes: WorldMovementEngine.AuthorityEnvelopes,
                free: Long,
            ) = 3_000L

            override fun extendReservation(
                world: WorldMovementEngine.MovementWorld,
                reservation: List<TrackResource>,
                envelopes: WorldMovementEngine.AuthorityEnvelopes,
                from: Long,
                to: Long,
            ) = listOf(TrackResource.Node(TrackNodeID.node(2L)))
        }
        val extWNoBlocks = WorldMovementEngine.MovementWorld(
            now = GameTime(0L),
            network = net,
            trains = listOf(stuck, leaderStanding),
            lines = listOf(TrainLineIndexLine(id = 1L, trains = listOf(1L, 2L))),
            isTrafficControlEnabled = true,
            blockSections = false,
        )
        assertFalse(WorldMovementEngine.extendAuthorities(extWNoBlocks, memo, extOps).extended)
        val extWithBlocks = WorldMovementEngine.extendAuthorities(extWNoBlocks.copy(blockSections = true), memo, extOps)
        assertTrue(extWithBlocks.extended)
        assertEquals(listOf(TrackResource.Node(TrackNodeID.node(2L))), extWithBlocks.world.trains[0].reservation)
    }

    /**
     * Decision 2439: the world of `CurveSpeedRunTests.testATrainHeldUpKeepsWhatItsLegSetOffWith`, and what
     * GameCore answered in it: A and B on 64 m platforms, 1 km each side of a quarter circle limited to 75 km/h.
     */
    private val quarter = CurveSpeedRunState(
        curveSpeedLimits = true,
        network = CurveSpeedRunNetwork(
            edges = listOf(4_096L, 64_000L, 30_144L, 64_000L, 4_096L).mapIndexed { index, length ->
                CurveSpeedRunEdge(
                    id = TrackEdgeID.edge(index + 1),
                    from = TrackNodeID.node(index + 1),
                    to = TrackNodeID.node(index + 2),
                    length = length,
                    speedLimits = if (index == 2) listOf(TrackSpeedLimit(0L, 30_144L, 75L)) else emptyList(),
                )
            },
            platforms = listOf(
                TrackPlatform(station = 1L, edge = TrackEdgeID.edge(1), start = 0L, end = 4_096L),
                TrackPlatform(station = 2L, edge = TrackEdgeID.edge(5), start = 0L, end = 4_096L),
            ),
        ),
    )

    private fun traversal(name: String) = TrackTraversal(
        TrackEdgeID.edge(name.dropLast(1).toInt()),
        if (name.endsWith("F")) TrackEdgeDirection.FORWARD else TrackEdgeDirection.BACKWARD,
    )

    @Test
    fun theWholeLegIsFoundFromAnywhereOnItAsInGameCore() {
        class Place(
            val head: String,
            val offset: Long,
            val cursor: Int,
            val trail: List<Int>,
            val left: Long,
            val from: String,
            val back: List<String>,
        )
        // The head, its offset, the edges entered, the body's, what is left, and the way back GameCore found and from where.
        val out = listOf(
            Place("2F", 13L, 1, listOf(1), 162_227L, "1F", emptyList()),
            Place("2F", 2_253L, 1, emptyList(), 159_987L, "2F", listOf("1B")),
            Place("3F", 402L, 2, listOf(2), 97_838L, "2F", listOf("1B")),
            Place("4F", 2_390L, 3, emptyList(), 65_706L, "2F", listOf("1B")),
            Place("5F", 359L, 0, listOf(4), 3_737L, "4F", listOf("3B", "2B", "1B")),
            Place("5F", 2_308L, 0, emptyList(), 1_788L, "5F", listOf("4B", "3B", "2B", "1B")),
        )
        val home = listOf(
            Place("5B", 2_061L, 0, emptyList(), 164_275L, "5B", emptyList()),
            Place("4B", 205L, 1, listOf(5), 162_035L, "5B", emptyList()),
            Place("4B", 2_272L, 1, emptyList(), 159_968L, "4B", listOf("5F")),
            Place("3B", 2_623L, 2, emptyList(), 95_617L, "4B", listOf("5F")),
            Place("2B", 2_135L, 3, emptyList(), 65_961L, "4B", listOf("5F")),
            Place("1B", 354L, 0, listOf(2), 3_742L, "2B", listOf("3F", "4F", "5F")),
            Place("1B", 2_305L, 0, emptyList(), 1_791L, "1B", listOf("2F", "3F", "4F", "5F")),
        )
        fun check(places: List<Place>, edges: List<Int>, station: Long, reverses: Boolean, whole: CurveSpeedRunLeg) {
            for (place in places) {
                val onLast = place.head.dropLast(1).toInt() == edges.last()
                val train = CurveSpeedRunTrain(
                    id = 1L,
                    position = CurveSpeedRunPosition(traversal(place.head), place.offset),
                    movement = CurveSpeedRunMovement(if (onLast) emptyList() else edges.map { TrackEdgeID.edge(it) }, place.cursor),
                    length = 2_048L,
                    topSpeed = 110L,
                    trailEdges = place.trail.map { TrackEdgeID.edge(it) },
                )
                val found = CurveSpeedRunsEngine.wholeLeg(quarter, train, StationID(station), reverses, place.left) { from, offset ->
                    assertEquals(place.head, traversal(place.from).reversed, from)
                    assertEquals(quarter.network.edge(from.edge)!!.length, offset)
                    place.back.map { traversal(it) }
                }
                assertEquals("${place.head} ${place.offset}", whole, found)
                assertNull(
                    CurveSpeedRunsEngine.wholeLeg(quarter.copy(curveSpeedLimits = false), train, StationID(station), reverses, place.left) { _, _ -> null },
                )
            }
        }
        check(out, listOf(2, 3, 4, 5), station = 1L, reverses = false, CurveSpeedRunLeg(162_240L, listOf(TrackSpeedLimit(64_000L, 96_192L, 75L))))
        check(home, listOf(4, 3, 2, 1), station = 2L, reverses = true, CurveSpeedRunLeg(164_288L, listOf(TrackSpeedLimit(66_048L, 98_240L, 75L))))
        // Its track behind is gone, or there is no way back: not found.
        val held = CurveSpeedRunTrain(id = 1L, position = CurveSpeedRunPosition(traversal("4F"), 2_390L), length = 2_048L, topSpeed = 110L)
        assertNull(CurveSpeedRunsEngine.wholeLeg(quarter, held, StationID(1L), false, 65_706L) { _, _ -> null })
        assertNull(CurveSpeedRunsEngine.wholeLeg(quarter, held.copy(trailEdges = listOf(TrackEdgeID.edge(9))), StationID(1L), false, 65_706L) { _, _ -> null })
    }

    @Test
    fun aTrainHeldUpKeepsWhatItsLegSetOffWithAsInGameCore() {
        fun simTrain(time: Long) = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(traversal("2F"), 32_013L),
            movement = TrainCoreMovement(rate = 1_024L, cursor = 1, edges = listOf(2, 3, 4, 5).map { TrackEdgeID.edge(it) }),
            timetable = listOf(
                ScheduledStop(StationID(1L), GameTime(300L), GameTime(600L)),
                ScheduledStop(StationID(2L), GameTime(600L + time), GameTime(600L + time)),
            ),
            execution = ServiceDwellExecution.TravellingToStop(1, 0L),
            times = WorldDepartureEngine.SimTimes(GameTime(300L), departure = GameTime(600L)),
        )
        fun asCurveTrain(train: WorldDepartureEngine.SimTrain) = CurveSpeedRunTrain(
            id = train.id.rawValue,
            position = train.position?.let { CurveSpeedRunPosition(it.traversal, it.offset) },
            movement = CurveSpeedRunMovement(train.movement.edges, train.movement.cursor),
            length = train.length,
            topSpeed = train.performance.topSpeed,
            trailEdges = train.trailEdges,
        )
        val left = listOf(
            TrackStretch(traversal("2F").toInterlocking(), 32_013L, 64_000L),
            TrackStretch(traversal("3F").toInterlocking(), 0L, 30_144L),
            TrackStretch(traversal("4F").toInterlocking(), 0L, 64_000L),
            TrackStretch(traversal("5F").toInterlocking(), 0L, 4_096L),
        )
        val ops = object : BaseDispatchOps() {
            override fun departureOps() = object :
                WorldDepartureEngine.DepartureOps<Unit, TrainLineIndex, TrainLineIndex, WorldDispatchEngine.DispatchMemo<TrainLineIndex>>
                by super.departureOps() {
                override fun followsRealTimetable(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain) = true
                override fun speedLimitsAhead(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, distance: Long) =
                    CurveSpeedRunsEngine.speedLimitsAhead(quarter, asCurveTrain(train), distance)
            }

            override fun routeStretches(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                WorldDepartureEngine.RouteStretches(left, moves = true)

            override fun travellingOneUnit(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain) =
                WorldDispatchEngine.TravelStep(TrainCorePosition(traversal("2F"), 32_014L), 1)

            override fun endsElsewhere(world: WorldDispatchEngine.DispatchWorld, end: TrackStretch, station: StationID) =
                CurveSpeedRunsEngine.endsElsewhere(quarter.network, TrackTraversal.fromInterlocking(end.traversal), end.to, station)

            override fun wholeLeg(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, since: Int, left: Long) =
                train.timetable[since].let { call ->
                    CurveSpeedRunsEngine.wholeLeg(quarter, asCurveTrain(train), call.station, call.reverses, left) { from, _ ->
                        assertEquals(traversal("2B"), from)
                        listOf(traversal("1B"))
                    }
                }
        }
        fun again(train: WorldDepartureEngine.SimTrain, realistic: Boolean): ServiceRun {
            val world = WorldDispatchEngine.DispatchWorld(now = GameTime(659L), trains = listOf(train), lines = emptyList(), realisticOperation = realistic)
            return WorldDispatchEngine.resumeRun(world, 0, GameTime(659L), ops).world.trains[0].times!!.run!!
        }
        for (realistic in listOf(true, false)) {
            // 153 s is a second short of the whole leg under the limits: it set off without them, and stays so.
            assertEquals(ServiceRun(GameTime(659L), 130_227L, 126L, emptyList()), again(simTrain(153L), realistic))
            assertEquals(ServiceRun(GameTime(659L), 130_227L, 132L, listOf(TrackSpeedLimit(31_987L, 62_131L, 75L))), again(simTrain(154L), realistic))
            // Bound for a passing place (B is not its call): as fast as it can, not in the time left to its call.
            val passing = simTrain(1_000L).let { it.copy(timetable = listOf(it.timetable[0], it.timetable[1].copy(station = StationID(3L)))) }
            assertEquals(132L, again(passing, realistic).seconds)
        }
        assertEquals(941L, again(simTrain(1_000L), realistic = true).seconds)
        // The end of the way: B's platform, either way along it, and track with no platform.
        assertTrue(CurveSpeedRunsEngine.endsElsewhere(quarter.network, traversal("5F"), 4_096L, StationID(1L)))
        assertTrue(CurveSpeedRunsEngine.endsElsewhere(quarter.network, traversal("5B"), 4_096L, StationID(1L)))
        assertFalse(CurveSpeedRunsEngine.endsElsewhere(quarter.network, traversal("5F"), 4_096L, StationID(2L)))
        assertFalse(CurveSpeedRunsEngine.endsElsewhere(quarter.network, traversal("3F"), 30_144L, StationID(1L)))
    }

    @Test
    fun runServicesChecksFreePlatformOnTheWayOnlyAtWholeMinutes() {
        var standingCalls = 0
        var movingCalls = 0
        var freePlatformCalls = 0
        val ops = object : BaseDispatchOps() {
            override fun standingEdges(world: WorldDispatchEngine.DispatchWorld): Set<TrackEdgeID> {
                standingCalls += 1
                return emptySet()
            }

            override fun movingEdges(world: WorldDispatchEngine.DispatchWorld): Set<TrackEdgeID> {
                movingCalls += 1
                return emptySet()
            }

            override fun freePlatformOnTheWay(
                world: WorldDispatchEngine.DispatchWorld,
                train: WorldDepartureEngine.SimTrain,
                standing: Set<TrackEdgeID>,
                moving: Set<TrackEdgeID>,
                paths: TrainLineIndex,
            ): WorldDepartureEngine.TrainPath? {
                freePlatformCalls += 1
                return null
            }
        }
        val train = WorldDepartureEngine.SimTrain(
            id = TrainID(1L),
            position = TrainCorePosition(TrackTraversal(TrackEdgeID.edge(1L), TrackEdgeDirection.FORWARD), 0L),
            movement = TrainCoreMovement(rate = 100L, cursor = 0, edges = emptyList(), end = 0L),
            execution = ServiceDwellExecution.TravellingToStop(stop = 1, cycle = 0L),
        )
        val world = WorldDispatchEngine.DispatchWorld(now = GameTime(61L), trains = listOf(train), lines = emptyList())
        WorldDispatchEngine.runServices(world, GameTime(61L), LinkedHashSet(), ArrayList(), false, WorldDispatchEngine.DispatchMemo(TrainLineIndex()), ops)
        assertEquals(0, standingCalls)
        assertEquals(0, movingCalls)
        assertEquals(0, freePlatformCalls)

        WorldDispatchEngine.runServices(world.copy(now = GameTime(60L)), GameTime(60L), LinkedHashSet(), ArrayList(), false, WorldDispatchEngine.DispatchMemo(TrainLineIndex()), ops)
        assertEquals(1, standingCalls)
        assertEquals(1, movingCalls)
        assertEquals(1, freePlatformCalls)
    }

    // endregion

    // region Test adapters matching single-edge & two-edge GameWorld setups

    private open class BaseDepartureOps :
        WorldDepartureEngine.DepartureOps<Unit, Unit, Unit, WorldDispatchEngine.DispatchMemo<Unit>> {
        override fun directions(memo: WorldDispatchEngine.DispatchMemo<Unit>) = Unit
        override fun paths(memo: Unit) = Unit
        override fun trafficPlan(world: WorldDepartureEngine.DepartureWorld, memo: Unit) = Unit
        override fun currentTrafficWait(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, plan: Unit, memo: Unit): Any? = null
        override fun pathIntoDepot(world: WorldDepartureEngine.DepartureWorld, station: StationID, from: TrainCorePosition, train: WorldDepartureEngine.SimTrain, memo: Unit): WorldDepartureEngine.TrainPath? = null
        override fun turnBackBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, from: TrainCorePosition, memo: Unit): Set<WorldDepartureEngine.Berth>? = null
        override fun freeEndBerths(world: WorldDepartureEngine.DepartureWorld, station: StationID, train: WorldDepartureEngine.SimTrain, memo: Unit): List<WorldDepartureEngine.Berth> = emptyList()
        override fun ringPullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: Unit): Set<WorldDepartureEngine.Berth>? = null
        override fun pullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: Unit): Set<WorldDepartureEngine.Berth>? = null
        override fun intermediatePullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: Unit): Set<WorldDepartureEngine.Berth>? = null
        override fun ownBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, at: StationID, memo: Unit): Set<WorldDepartureEngine.Berth>? = null
        override fun ownWay(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, eligible: Set<WorldDepartureEngine.Berth>, memo: Unit): WorldDepartureEngine.TrainPath? = null
        override fun path(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, toStation: StationID, length: Long, eligible: Set<WorldDepartureEngine.Berth>?, keepingLeft: Boolean, memo: Unit): WorldDepartureEngine.TrainPath? = null
        override fun keptToOwnBerths(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, own: Set<WorldDepartureEngine.Berth>?, memo: Unit): WorldDepartureEngine.TrainPath = nearest
        override fun berthEndingAt(world: WorldDepartureEngine.DepartureWorld, path: WorldDepartureEngine.TrainPath, from: TrackTraversal): WorldDepartureEngine.Berth? = null
        override fun berths(world: WorldDepartureEngine.DepartureWorld, station: StationID, length: Long): List<WorldDepartureEngine.Berth> = emptyList()
        override fun pathOutOfDepot(world: WorldDepartureEngine.DepartureWorld, fromStation: StationID, toStation: StationID, from: TrainCorePosition, train: WorldDepartureEngine.SimTrain, nearest: WorldDepartureEngine.TrainPath): Pair<WorldDepartureEngine.TrainPath, Set<TrackEdgeID>>? = null
        override fun lineAgainst(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: Unit): Set<TrackTraversal>? = null
        override fun lineDirectionPath(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, against: Set<TrackTraversal>, avoiding: Set<TrackEdgeID>): WorldDepartureEngine.TrainPath? = null
        override fun endsAtOwnBerth(world: WorldDepartureEngine.DepartureWorld, path: WorldDepartureEngine.TrainPath, from: TrainCorePosition, own: Set<WorldDepartureEngine.Berth>?): Boolean = true
        override fun freePlatformPath(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, next: TrainCall, among: Set<TrackEdgeID>?, memo: Unit): WorldDepartureEngine.TrainPath? = null
        override fun routePreference(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, from: Int, to: Int, memo: Unit): LineRoutePreferenceEngine.LineRoutePreference? = null
        override fun preferredPath(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, preference: LineRoutePreferenceEngine.LineRoutePreference, length: Long, memo: Unit): WorldDepartureEngine.TrainPath? = null
        override fun joiningPreferredPath(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, preference: LineRoutePreferenceEngine.LineRoutePreference, length: Long, along: WorldDepartureEngine.TrainPath): WorldDepartureEngine.TrainPath? = null
        override fun followsRealTimetable(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
        override fun scheduledPath(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, from: TrainCorePosition, to: StationID, plan: Unit, memo: Unit): WorldDepartureEngine.ChosenPath? = null
        override fun turnedRound(world: WorldDepartureEngine.DepartureWorld, placement: WorldDepartureEngine.TrainPlacement): WorldDepartureEngine.TrainPlacement {
            val edgeLen = world.edgeLengths[placement.position.traversal.edge]!!
            val revDir = if (placement.position.traversal.direction == TrackEdgeDirection.FORWARD) TrackEdgeDirection.BACKWARD else TrackEdgeDirection.FORWARD
            return placement.copy(
                position = TrainCorePosition(
                    traversal = TrackTraversal(placement.position.traversal.edge, revDir),
                    offset = edgeLen - placement.position.offset + placement.length,
                ),
            )
        }
        override fun speedLimitsAhead(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, distance: Long): List<TrackSpeedLimit> = emptyList()
        override fun reserving(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, following: Boolean, memo: Unit): WorldDepartureEngine.Reserving =
            WorldDepartureEngine.Reserving.Granted(train)
        override fun reservingDeparture(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: Unit): WorldDepartureEngine.Reserving =
            WorldDepartureEngine.Reserving.Granted(train)
        override fun turnOwed(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: Unit): TrainID? = null
        override fun waitsForPlatform(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
        override fun routeLength(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Long {
            val pos = train.position ?: return 0L
            val edgeLen = world.edgeLengths[pos.traversal.edge] ?: return 0L
            return (train.movement.end ?: edgeLen) - pos.offset
        }
        override fun setOff(world: WorldDepartureEngine.DepartureWorld, index: Int, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.DepartureWorld {
            val ts = world.trains.toMutableList()
            ts[index] = train
            return world.copy(trains = ts)
        }
        override fun serveDeparture(world: WorldDepartureEngine.DepartureWorld, train: TrainID, fromStop: Int, distance: Long?): WorldDepartureEngine.DepartureWorld = world
    }

    private fun singleEdgeDepartureOps(): WorldDepartureEngine.DepartureOps<Unit, Unit, Unit, WorldDispatchEngine.DispatchMemo<Unit>> =
        object : BaseDepartureOps() {
            override fun path(
                world: WorldDepartureEngine.DepartureWorld,
                from: TrainCorePosition,
                toStation: StationID,
                length: Long,
                eligible: Set<WorldDepartureEngine.Berth>?,
                keepingLeft: Boolean,
                memo: Unit,
            ): WorldDepartureEngine.TrainPath? {
                val target = when (toStation) {
                    StationID(1L) -> if (from.traversal.direction == TrackEdgeDirection.FORWARD) 3_072L else 7_168L
                    StationID(2L) -> if (from.traversal.direction == TrackEdgeDirection.FORWARD) 8_192L else 2_048L
                    else -> return null
                }
                if (target < from.offset) return null
                val end = if (target < 8_192L) target else null
                return WorldDepartureEngine.TrainPath(emptyList(), end = end, distance = target - from.offset)
            }
        }

    private open class BaseDispatchOps :
        WorldDispatchEngine.DispatchOps<Unit, TrainLineIndex, TrainLineIndex, Unit> {
        private val depOps = object :
            WorldDepartureEngine.DepartureOps<Unit, TrainLineIndex, TrainLineIndex, WorldDispatchEngine.DispatchMemo<TrainLineIndex>> {
            override fun directions(memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>) = memo.directions
            override fun paths(memo: TrainLineIndex) = memo
            override fun trafficPlan(world: WorldDepartureEngine.DepartureWorld, memo: TrainLineIndex) = Unit
            override fun currentTrafficWait(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, plan: Unit, memo: TrainLineIndex): Any? = null
            override fun pathIntoDepot(world: WorldDepartureEngine.DepartureWorld, station: StationID, from: TrainCorePosition, train: WorldDepartureEngine.SimTrain, memo: TrainLineIndex): WorldDepartureEngine.TrainPath? = null
            override fun turnBackBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, from: TrainCorePosition, memo: TrainLineIndex): Set<WorldDepartureEngine.Berth>? = null
            override fun freeEndBerths(world: WorldDepartureEngine.DepartureWorld, station: StationID, train: WorldDepartureEngine.SimTrain, memo: TrainLineIndex): List<WorldDepartureEngine.Berth> = emptyList()
            override fun ringPullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: TrainLineIndex): Set<WorldDepartureEngine.Berth>? = null
            override fun pullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: TrainLineIndex): Set<WorldDepartureEngine.Berth>? = null
            override fun intermediatePullOutBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, leaving: Int, to: StationID, memo: TrainLineIndex): Set<WorldDepartureEngine.Berth>? = null
            override fun ownBerths(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, at: StationID, memo: TrainLineIndex): Set<WorldDepartureEngine.Berth>? = null
            override fun ownWay(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, eligible: Set<WorldDepartureEngine.Berth>, memo: TrainLineIndex): WorldDepartureEngine.TrainPath? = null
            override fun path(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, toStation: StationID, length: Long, eligible: Set<WorldDepartureEngine.Berth>?, keepingLeft: Boolean, memo: TrainLineIndex): WorldDepartureEngine.TrainPath? {
                val target = when (toStation) {
                    StationID(1L) -> if (from.traversal.direction == TrackEdgeDirection.FORWARD) 3_072L else 7_168L
                    StationID(2L) -> if (from.traversal.direction == TrackEdgeDirection.FORWARD) 8_192L else 2_048L
                    else -> return null
                }
                if (target < from.offset) return null
                return WorldDepartureEngine.TrainPath(emptyList(), end = if (target < 8_192L) target else null, distance = target - from.offset)
            }
            override fun keptToOwnBerths(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, own: Set<WorldDepartureEngine.Berth>?, memo: TrainLineIndex): WorldDepartureEngine.TrainPath = nearest
            override fun berthEndingAt(world: WorldDepartureEngine.DepartureWorld, path: WorldDepartureEngine.TrainPath, from: TrackTraversal): WorldDepartureEngine.Berth? = null
            override fun berths(world: WorldDepartureEngine.DepartureWorld, station: StationID, length: Long): List<WorldDepartureEngine.Berth> = emptyList()
            override fun pathOutOfDepot(world: WorldDepartureEngine.DepartureWorld, fromStation: StationID, toStation: StationID, from: TrainCorePosition, train: WorldDepartureEngine.SimTrain, nearest: WorldDepartureEngine.TrainPath): Pair<WorldDepartureEngine.TrainPath, Set<TrackEdgeID>>? = null
            override fun lineAgainst(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: TrainLineIndex): Set<TrackTraversal>? = null
            override fun lineDirectionPath(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, against: Set<TrackTraversal>, avoiding: Set<TrackEdgeID>): WorldDepartureEngine.TrainPath? = null
            override fun endsAtOwnBerth(world: WorldDepartureEngine.DepartureWorld, path: WorldDepartureEngine.TrainPath, from: TrainCorePosition, own: Set<WorldDepartureEngine.Berth>?): Boolean = true
            override fun freePlatformPath(world: WorldDepartureEngine.DepartureWorld, nearest: WorldDepartureEngine.TrainPath, from: TrainCorePosition, toStation: StationID, train: WorldDepartureEngine.SimTrain, next: TrainCall, among: Set<TrackEdgeID>?, memo: TrainLineIndex): WorldDepartureEngine.TrainPath? = null
            override fun routePreference(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, from: Int, to: Int, memo: TrainLineIndex): LineRoutePreferenceEngine.LineRoutePreference? = null
            override fun preferredPath(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, preference: LineRoutePreferenceEngine.LineRoutePreference, length: Long, memo: TrainLineIndex): WorldDepartureEngine.TrainPath? = null
            override fun joiningPreferredPath(world: WorldDepartureEngine.DepartureWorld, from: TrainCorePosition, preference: LineRoutePreferenceEngine.LineRoutePreference, length: Long, along: WorldDepartureEngine.TrainPath): WorldDepartureEngine.TrainPath? = null
            override fun followsRealTimetable(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
            override fun scheduledPath(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, from: TrainCorePosition, to: StationID, plan: Unit, memo: TrainLineIndex): WorldDepartureEngine.ChosenPath? = null
            override fun turnedRound(world: WorldDepartureEngine.DepartureWorld, placement: WorldDepartureEngine.TrainPlacement): WorldDepartureEngine.TrainPlacement {
                val edgeLen = world.edgeLengths[placement.position.traversal.edge]!!
                val revDir = if (placement.position.traversal.direction == TrackEdgeDirection.FORWARD) TrackEdgeDirection.BACKWARD else TrackEdgeDirection.FORWARD
                return placement.copy(
                    position = TrainCorePosition(
                        traversal = TrackTraversal(placement.position.traversal.edge, revDir),
                        offset = edgeLen - placement.position.offset + placement.length,
                    ),
                )
            }
            override fun speedLimitsAhead(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, distance: Long): List<TrackSpeedLimit> = emptyList()
            override fun reserving(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, following: Boolean, memo: TrainLineIndex): WorldDepartureEngine.Reserving =
                reserveCheck(world, train)
            override fun reservingDeparture(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: TrainLineIndex): WorldDepartureEngine.Reserving =
                reserveCheck(world, train)
            override fun turnOwed(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain, memo: TrainLineIndex): TrainID? = null
            override fun waitsForPlatform(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
            override fun routeLength(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): Long {
                val pos = train.position ?: return 0L
                val edgeLen = world.edgeLengths[pos.traversal.edge] ?: return 0L
                return (train.movement.end ?: edgeLen) - pos.offset
            }
            override fun setOff(world: WorldDepartureEngine.DepartureWorld, index: Int, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.DepartureWorld {
                val ts = world.trains.toMutableList()
                ts[index] = train
                return world.copy(trains = ts)
            }
            override fun serveDeparture(world: WorldDepartureEngine.DepartureWorld, train: TrainID, fromStop: Int, distance: Long?): WorldDepartureEngine.DepartureWorld = world
        }

        protected open fun reserveCheck(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.Reserving =
            WorldDepartureEngine.Reserving.Granted(train)

        override fun departureOps() = depOps
        override fun paths(memo: TrainLineIndex) = memo
        override fun trainLines(memo: TrainLineIndex) = memo
        override fun newDirMemo() = TrainLineIndex()
        override fun newHolderStore() = Unit
        override fun exchangeHolders(memo: TrainLineIndex, store: Unit) = Unit
        override fun exchangeRoutes(first: TrainLineIndex, second: TrainLineIndex) = Unit
        override fun runDepotMove(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDispatchEngine.SelectedTrip? = null
        override fun trainToFarEnd(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, stream: DispatchPatStream, at: GameTime, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDispatchEngine.SelectedTrip? = null
        override fun trainLeavingDepot(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, stream: DispatchPatStream, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDispatchEngine.SelectedTrip? = null
        override fun trainEnteringDepot(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, stream: DispatchPatStream, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDispatchEngine.SelectedTrip? = null
        override fun dueRuns(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex): List<WorldDispatchEngine.DueRun> = emptyList()
        override fun readyRunTrain(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, run: LineRunsEngine.LineRun, day: Long, memo: TrainLineIndex): WorldDispatchEngine.ReadyRun? = null
        override fun runningTrains(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, stream: DispatchPatStream): Int =
            line.trains(stream).count { id -> world.train(id)?.execution != null }
        override fun capacityLayout(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine) =
            LineCapacityEngine.LineCapacityLayout(emptyList(), emptySet())
        override fun journey(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, service: Int, direction: EmptyRunPlatRingDirection): LineJourneyEngine.LineJourney? = null
        override fun capacityProfile(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, service: Int, journey: LineJourneyEngine.LineJourney, layout: LineCapacityEngine.LineCapacityLayout, outer: LineJourneyEngine.LineJourney?) =
            LineCapacityEngine.ServiceCapacityProfile(emptyList(), 2L, false)
        override fun lineServices(line: WorldDispatchEngine.DispatchLine, level: LineJourneyEngine.ServiceLevel, roundTrips: List<Long?>, capacities: List<LineCapacityEngine.ServiceCapacityProfile?>): List<DispatchPatPlannedService?> =
            listOf(null)
        override fun isInDepot(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, line: WorldDispatchEngine.DispatchLine): Boolean = false
        override fun standsInADepot(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
        override fun isStopped(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, atStation: StationID): Boolean = false
        override fun trip(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, service: Int, train: WorldDepartureEngine.SimTrain, from: LineJourneyEngine.TripStart): LineJourneyEngine.LineTrip? = null
        override fun deadheadTrip(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, service: Int, train: WorldDepartureEngine.SimTrain, toFirstCallOnly: Boolean): LineJourneyEngine.LineTrip? = null
        override fun hasReadyRun(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex): Boolean = false
        override fun nextRunChange(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, after: GameTime, paths: TrainLineIndex): GameTime? = null
        override fun heldRunStart(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex): GameTime? = null
        override fun minutesUntilRunDepotMove(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): Long? = null
        override fun minutesUntilDepotMove(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, stream: DispatchPatStream, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): Long? = null
        override fun hasRunWaitingForRoute(world: WorldDispatchEngine.DispatchWorld, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex): Boolean = false
        override fun standingEdges(world: WorldDispatchEngine.DispatchWorld): Set<TrackEdgeID> = emptySet()
        override fun movingEdges(world: WorldDispatchEngine.DispatchWorld): Set<TrackEdgeID> = emptySet()
        override fun freePlatformOnTheWay(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, standing: Set<TrackEdgeID>, moving: Set<TrackEdgeID>, paths: TrainLineIndex): WorldDepartureEngine.TrainPath? = null
        override fun standingAsideOnTheWay(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, plan: Unit, memo: TrainLineIndex): WorldDispatchEngine.OnTheWayOutcome? = null
        override fun keepingStraightOnTheWay(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, plan: Unit, memo: TrainLineIndex): WorldDispatchEngine.OnTheWayOutcome? = null
        override fun goingOn(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.SimTrain? = null
        override fun preferredGoingOn(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.SimTrain? = null
        override fun berthChange(world: WorldDispatchEngine.DispatchWorld, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDepartureEngine.SimTrain? = null
        override fun depotBoundMakingWay(world: WorldDispatchEngine.DispatchWorld, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): WorldDispatchEngine.DepotMakeWay? = null
        override fun stationsStoppedAt(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID): List<StationID> = emptyList()
        override fun dueRunDeparture(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, line: WorldDispatchEngine.DispatchLine, memo: TrainLineIndex): Any? = null
        override fun doorCrowd(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID, atStation: StationID): Long = 0L
        override fun boardPassengers(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, atStop: Int): Pair<WorldDispatchEngine.DispatchWorld, Long> = world to 0L
        override fun exchangePassengers(world: WorldDispatchEngine.DispatchWorld, index: Int, atStop: Int, memo: WorldDispatchEngine.DispatchMemo<TrainLineIndex>): Pair<WorldDispatchEngine.DispatchWorld, Long> = world to 0L
        override fun routeStretches(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.RouteStretches =
            WorldDepartureEngine.RouteStretches(emptyList(), false)
        override fun travellingOneUnit(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): WorldDispatchEngine.TravelStep =
            WorldDispatchEngine.TravelStep(train.position!!, train.movement.cursor)
        override fun endsElsewhere(world: WorldDispatchEngine.DispatchWorld, end: TrackStretch, station: StationID): Boolean = false
        override fun wholeLeg(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, since: Int, left: Long): CurveSpeedRunLeg? = null
        override fun recordTrafficDeparture(world: WorldDispatchEngine.DispatchWorld, index: Int) = world
        override fun runAfterThrowingSwitches(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain): ServiceRun? = null
        override fun logArrival(world: WorldDispatchEngine.DispatchWorld, index: Int) = world
        override fun logDeparture(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID, fromStation: StationID) = world
        override fun countLineDeadhead(world: WorldDispatchEngine.DispatchWorld, distance: Long, lineId: Long) = world
        override fun serveDeparture(world: WorldDispatchEngine.DispatchWorld, trainId: TrainID, fromStop: Int, distance: Long?) = world
    }

    private fun singleEdgeDispatchOps(tcBlocksTrack: Boolean): WorldDispatchEngine.DispatchOps<Unit, TrainLineIndex, TrainLineIndex, Unit> {
        val legOut = LineJourneyEngine.LineLeg(
            from = 0,
            to = 1,
            path = EmptyRunPlatPath(emptyList(), end = null, distance = 5_120L),
            seconds = 25L,
        )
        val legBack = LineJourneyEngine.LineLeg(
            from = 1,
            to = 0,
            path = EmptyRunPlatPath(emptyList(), end = 7_168L, distance = 5_120L),
            seconds = 25L,
        )
        val journey = LineJourneyEngine.LineJourney(
            start = TrainPosition.OnEdge(InterlockingTraversal(1L, InterlockingDirection.FORWARD), 3_072L),
            legs = listOf(legOut, legBack),
            roundTripSeconds = 290L, // 25 + 120 + 25 + 120 = 290 s => 5 min
        )
        return object : BaseDispatchOps() {
            override fun reserveCheck(world: WorldDepartureEngine.DepartureWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.Reserving =
                if (tcBlocksTrack) WorldDepartureEngine.Reserving.Held(TrainID(2L)) else WorldDepartureEngine.Reserving.Granted(train)

            override fun journey(
                world: WorldDispatchEngine.DispatchWorld,
                line: WorldDispatchEngine.DispatchLine,
                service: Int,
                direction: EmptyRunPlatRingDirection,
            ): LineJourneyEngine.LineJourney = journey

            override fun lineServices(
                line: WorldDispatchEngine.DispatchLine,
                level: LineJourneyEngine.ServiceLevel,
                roundTrips: List<Long?>,
                capacities: List<LineCapacityEngine.ServiceCapacityProfile?>,
            ): List<DispatchPatPlannedService?> = listOf(
                if (tcBlocksTrack) DispatchPatPlannedService(trains = 1, headway = 5L)
                else DispatchPatPlannedService(trains = 2, headway = 3L),
            )

            override fun isStopped(world: WorldDispatchEngine.DispatchWorld, train: WorldDepartureEngine.SimTrain, atStation: StationID): Boolean {
                val pos = train.position ?: return false
                if (train.movement.remainingEdges.isNotEmpty()) return false
                return when (atStation) {
                    StationID(1L) -> (pos.traversal.direction == TrackEdgeDirection.FORWARD && pos.offset == 3_072L && train.movement.end == 3_072L) ||
                        (pos.traversal.direction == TrackEdgeDirection.BACKWARD && pos.offset == 7_168L && train.movement.end == 7_168L)
                    StationID(2L) -> (pos.traversal.direction == TrackEdgeDirection.FORWARD && pos.offset == 8_192L && train.movement.end == null) ||
                        (pos.traversal.direction == TrackEdgeDirection.BACKWARD && pos.offset == 2_048L && train.movement.end == 2_048L)
                    else -> false
                }
            }

            override fun trip(
                world: WorldDispatchEngine.DispatchWorld,
                line: WorldDispatchEngine.DispatchLine,
                service: Int,
                train: WorldDepartureEngine.SimTrain,
                from: LineJourneyEngine.TripStart,
            ): LineJourneyEngine.LineTrip = LineJourneyEngine.LineTrip(turnsFirst = false, journey = journey)
        }
    }

    private open class BaseMovementOps : WorldMovementEngine.MovementOps<Unit, Unit, Unit> {
        override fun isStopped(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, atStation: StationID): Boolean {
            val pos = train.position ?: return false
            if (train.movement.remainingEdges.isNotEmpty()) return false
            return world.network.platforms.any { p ->
                p.station == atStation.rawValue && p.edge == pos.traversal.edge && when (pos.traversal.direction) {
                    TrackEdgeDirection.FORWARD -> pos.offset == p.end && (train.movement.end ?: world.network.edge(p.edge)!!.length) == p.end
                    TrackEdgeDirection.BACKWARD -> {
                        val target = world.network.edge(p.edge)!!.length - p.start
                        pos.offset == target && (train.movement.end ?: world.network.edge(p.edge)!!.length) == target
                    }
                }
            }
        }
        override fun logArrival(world: WorldMovementEngine.MovementWorld, index: Int) = world
        override fun assignedLine(world: WorldMovementEngine.MovementWorld, trainId: TrainID): Long? =
            world.lines.firstOrNull { trainId.rawValue in it.trains }?.id
        override fun countLineTrip(world: WorldMovementEngine.MovementWorld, lineId: Long, lateSeconds: Long) = world
        override fun routeStretches(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain): WorldDepartureEngine.RouteStretches {
            val pos = train.position ?: return WorldDepartureEngine.RouteStretches(emptyList(), false)
            val firstEdge = world.network.edge(pos.traversal.edge) ?: return WorldDepartureEngine.RouteStretches(emptyList(), false)
            val rem = train.movement.remainingEdges
            if (rem.isEmpty()) {
                val stop = train.movement.end ?: firstEdge.length
                return WorldDepartureEngine.RouteStretches(
                    stretches = listOf(TrackStretch(pos.traversal.toInterlocking(), pos.offset, maxOf(pos.offset, stop))),
                    moves = stop > pos.offset,
                )
            }
            val stretches = ArrayList<TrackStretch>()
            stretches += TrackStretch(pos.traversal.toInterlocking(), pos.offset, firstEdge.length)
            var curTraversal = pos.traversal.toInterlocking()
            for ((idx, nextEdgeId) in rem.withIndex()) {
                val entry = networkEntry(world, curTraversal, nextEdgeId.number) ?: break
                val to = if (idx == rem.lastIndex) (train.movement.end ?: entry.length) else entry.length
                stretches += TrackStretch(entry.traversal, 0L, to)
                curTraversal = entry.traversal
            }
            return WorldDepartureEngine.RouteStretches(stretches, true)
        }
        override fun bodyStretches(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain): List<TrackStretch> {
            val pos = train.position ?: return emptyList()
            return listOf(
                TrackStretch(pos.traversal.toInterlocking(), maxOf(0L, pos.offset - train.length), pos.offset),
            )
        }
        override fun networkEntry(world: WorldMovementEngine.MovementWorld, after: InterlockingTraversal, intoEdge: Long): TrainMovementEntry? {
            val cur = world.network.edge(TrackEdgeID.edge(after.edge)) ?: return null
            val node = if (after.direction == InterlockingDirection.FORWARD) cur.to else cur.from
            val next = world.network.edge(TrackEdgeID.edge(intoEdge)) ?: return null
            val nextDir = when (node) {
                next.from -> InterlockingDirection.FORWARD
                next.to -> InterlockingDirection.BACKWARD
                else -> return null
            }
            return TrainMovementEntry(InterlockingTraversal(intoEdge, nextDir), next.length)
        }
        override fun networkTrail(world: WorldMovementEngine.MovementWorld, after: TrackEdgeID, trail: List<TrackEdgeID>, entered: List<TrackEdgeID>, offset: Long, length: Long): List<TrackEdgeID> =
            emptyList()
        override fun noteSwitches(world: WorldMovementEngine.MovementWorld, from: TrackTraversal, entering: List<TrackEdgeID>) = world
        override fun followsRealTimetable(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain): Boolean = false
        override fun authority(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, memo: WorldMovementEngine.MovementMemo<Unit>): WorldMovementEngine.Authority? = null
        override fun isFollowing(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, memo: WorldMovementEngine.MovementMemo<Unit>): Boolean = false
        override fun foulingEndsTable(world: WorldMovementEngine.MovementWorld, paths: Unit): ByteArray =
            ByteArray(world.network.edges.size)
        override fun isFoulingEnd(world: WorldMovementEngine.MovementWorld, edge: TrackEdgeID, node: TrackNodeID): Boolean = false
        override fun cover(world: WorldMovementEngine.MovementWorld, stretches: List<TrackStretch>, foulingEnds: ByteArray): WorldMovementEngine.CoverView {
            val res = resourcesCovering(world, stretches).toSet()
            return object : WorldMovementEngine.CoverView {
                override fun contains(resource: TrackResource): Boolean = resource in res
                override val resources: Set<TrackResource> = res
                override fun kept(reservation: List<TrackResource>): List<TrackResource> = reservation.filter { it in res }
            }
        }
        override fun resourcesCovering(world: WorldMovementEngine.MovementWorld, stretches: List<TrackStretch>): List<TrackResource> {
            val out = LinkedHashSet<TrackResource>()
            for (s in stretches) {
                val edgeId = TrackEdgeID.edge(s.traversal.edge)
                val edge = world.network.edge(edgeId) ?: continue
                val fwd = s.traversal.direction == InterlockingDirection.FORWARD
                val low = if (fwd) s.from else edge.length - s.to
                val high = if (fwd) s.to else edge.length - s.from
                if (if (fwd) s.from == 0L else s.to == edge.length) out += TrackResource.Node(edge.from)
                if (if (fwd) s.to == edge.length else s.from == 0L) out += TrackResource.Node(edge.to)
                for (span in world.network.spans(edgeId)) {
                    if (WorldMovementEngine.trackCoverCovers(low, high, span, edge.length)) {
                        out += TrackResource.Span(span)
                    }
                }
            }
            return out.toList()
        }
        override fun foulingNodesCovering(world: WorldMovementEngine.MovementWorld, stretches: List<TrackStretch>): List<TrackResource> = emptyList()
        override fun envelopeCover(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, memo: WorldMovementEngine.MovementMemo<Unit>): WorldMovementEngine.CoverView {
            val stretches = bodyStretches(world, train) + routeStretches(world, train).stretches
            return cover(world, stretches, foulingEndsTable(world, memo.paths))
        }
        override fun approachLimit(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, holding: Long, envelopes: WorldMovementEngine.AuthorityEnvelopes, paths: Unit): Long? = null
        override fun followingCover(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, envelopes: WorldMovementEngine.AuthorityEnvelopes, memo: WorldMovementEngine.MovementMemo<Unit>): WorldMovementEngine.CoverView =
            envelopeCover(world, train, memo)
        override fun trackHolders(world: WorldMovementEngine.MovementWorld, memo: WorldMovementEngine.MovementMemo<Unit>) = Unit
        override fun holder(world: WorldMovementEngine.MovementWorld, cover: WorldMovementEngine.CoverView, except: TrainID, holders: Unit): TrainID? = null
        override fun holdersHolding(world: WorldMovementEngine.MovementWorld, cover: WorldMovementEngine.CoverView, except: TrainID, holders: Unit): List<Boolean> =
            List(world.trains.size) { false }
        override fun stopsOn(world: WorldMovementEngine.MovementWorld, route: WorldMovementEngine.CoverView, train: WorldDepartureEngine.SimTrain): Boolean = false
        override fun reachToExtend(world: WorldMovementEngine.MovementWorld, envelopes: WorldMovementEngine.AuthorityEnvelopes, beyond: Long): Long? = null
        override fun blockedTrack(world: WorldMovementEngine.MovementWorld, except: TrainID, holders: Unit) = Unit
        override fun clearOfBlocked(world: WorldMovementEngine.MovementWorld, blocked: Unit, foulingEnds: ByteArray) =
            object : WorldMovementEngine.ClearView {
                override fun base(resources: List<TrackResource>): Boolean = true
                override fun stretch(stretch: TrackStretch): Boolean = true
            }
        override fun longestAuthority(world: WorldMovementEngine.MovementWorld, envelopes: WorldMovementEngine.AuthorityEnvelopes, from: Long, upTo: Long?, clearBase: Boolean, startLeading: Int, clear: (TrackStretch) -> Boolean): Long = 0L
        override fun followingAuthority(world: WorldMovementEngine.MovementWorld, envelopes: WorldMovementEngine.AuthorityEnvelopes, free: Long): Long = 0L
        override fun isAuthority(world: WorldMovementEngine.MovementWorld, envelopes: WorldMovementEngine.AuthorityEnvelopes, to: Long, clearBase: Boolean, clear: (TrackStretch) -> Boolean): Boolean = false
        override fun extendReservation(world: WorldMovementEngine.MovementWorld, reservation: List<TrackResource>, envelopes: WorldMovementEngine.AuthorityEnvelopes, from: Long, to: Long): List<TrackResource> = reservation
        override fun reserving(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, following: Boolean, memo: WorldMovementEngine.MovementMemo<Unit>): WorldDepartureEngine.Reserving =
            WorldDepartureEngine.Reserving.Held(TrainID(1L))
        override fun reservingDeparture(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, memo: WorldMovementEngine.MovementMemo<Unit>): WorldDepartureEngine.Reserving =
            WorldDepartureEngine.Reserving.Held(TrainID(1L))
        override fun turnOwed(world: WorldMovementEngine.MovementWorld, train: WorldDepartureEngine.SimTrain, memo: WorldMovementEngine.MovementMemo<Unit>): TrainID? = null
        override fun trafficHoldEnd(world: WorldMovementEngine.MovementWorld, wait: WorldMovementEngine.TrafficWait, train: WorldDepartureEngine.SimTrain): GameTime? = null
        override fun trafficReleased(world: WorldMovementEngine.MovementWorld, wait: WorldMovementEngine.TrafficWait): GameTime? = null
        override fun berths(world: WorldMovementEngine.MovementWorld, station: StationID, length: Long): List<WorldDepartureEngine.Berth> =
            world.network.platforms.filter { it.station == station.rawValue && it.length >= length }.flatMap { p ->
                val edgeLen = world.network.edge(p.edge)!!.length
                listOf(
                    WorldDepartureEngine.Berth(TrackTraversal(p.edge, TrackEdgeDirection.FORWARD), p.end),
                    WorldDepartureEngine.Berth(TrackTraversal(p.edge, TrackEdgeDirection.BACKWARD), edgeLen - p.start),
                )
            }
        override fun newPathMemo() = Unit
    }

    private fun singleEdgeMovementOps(): WorldMovementEngine.MovementOps<Unit, Unit, Unit> = BaseMovementOps()

    private fun twoEdgeFollowingMovementOps(): WorldMovementEngine.MovementOps<Unit, Unit, Unit> =
        object : BaseMovementOps() {
            override fun reservingDeparture(
                world: WorldMovementEngine.MovementWorld,
                train: WorldDepartureEngine.SimTrain,
                memo: WorldMovementEngine.MovementMemo<Unit>,
            ): WorldDepartureEngine.Reserving {
                // On our two-edge block-section track (fe1: 48,976 + fe2: 100,000), ft2 at fe1:5,120 can follow ft1 once
                // ft1 clears the first block boundary (fn1 = end of fe1) plus followingGap (25,600) plus 1 span buffer:
                // ft1 starts at fe1:40,000, rate 1000/s => enters fe2 at 9s, clears fe2:25,600 + 1,024 span at 36s.
                val leader = world.trains[0]
                val pos = leader.position ?: return WorldDepartureEngine.Reserving.Held(leader.id)
                val leaderCleared = pos.traversal.edge == TrackEdgeID.edge(2L) && pos.offset >= 26_624L
                return if (leaderCleared) {
                    WorldDepartureEngine.Reserving.Granted(train)
                } else {
                    WorldDepartureEngine.Reserving.Held(leader.id)
                }
            }
        }

    // endregion
}
