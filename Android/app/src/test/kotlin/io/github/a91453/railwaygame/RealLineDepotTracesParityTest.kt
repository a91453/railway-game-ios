package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.RealLineDepotTracesEngine as Traces
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.io.File
import java.security.MessageDigest
import kotlin.math.asin
import kotlin.math.cos
import kotlin.math.sin
import kotlin.math.sqrt

/**
 * Decision 2603: 1:1 Swift ↔ Android parity, SHA-256 source locks, coordinate/bounds audit,
 * and layout-engine conversion verification for all 31 OSM real-depot traces (27 primary traces +
 * 4 secondary leads) and all 27 `onRealTracks` depot sites.
 */
class RealLineDepotTracesParityTest {
    private val swiftPresentationDir: File by lazy {
        val repoRoot = generateSequence(File("").absoluteFile) { it.parentFile }
            .firstOrNull { it.resolve("Sources/GamePresentation").isDirectory }
        checkNotNull(repoRoot) { "Sources/GamePresentation not found above ${File("").absolutePath}" }
            .resolve("Sources/GamePresentation")
    }

    private fun sha256(bytes: ByteArray): String = MessageDigest.getInstance("SHA-256")
        .digest(bytes)
        .joinToString("") { (it.toInt() and 0xFF).toString(16).padStart(2, '0') }

    private fun haversineMetres(lat1: Double, lon1: Double, lat2: Double, lon2: Double): Double {
        val radius = 6_371_000.0
        val p1 = Math.toRadians(lat1)
        val p2 = Math.toRadians(lat2)
        val dp = Math.toRadians(lat2 - lat1)
        val dl = Math.toRadians(lon2 - lon1)
        val a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2.0 * radius * asin(sqrt(a))
    }

    private data class SwiftNode(val latitude: Double, val longitude: Double, val level: String)
    private data class SwiftBerth(val way: Long, val nodes: List<Int>)
    private data class SwiftTrace(
        val id: String,
        val root: Long,
        val nodes: List<SwiftNode>,
        val berths: List<SwiftBerth>,
        val approach: List<SwiftNode>,
    )
    private data class SwiftSecondaryLead(
        val id: String,
        val root: Long,
        val nodes: List<SwiftNode>,
        val joinsWay: Long,
    )
    private data class SwiftSite(
        val id: String,
        val line: String,
        val english: String,
        val chinese: String,
        val junctionLat: Double,
        val junctionLon: Double,
        val beyond: String?,
        val compact: Boolean,
        val stablesFor: String?,
        val sidingCars: Int?,
        val standsClearOfItsCrossover: Boolean,
        val tracedId: String,
        val secondLeadId: String?,
        val tandem: Boolean,
        val throatTurnout: Boolean,
        val crossoverRamp: Double?,
        val farCrossoverFurther: Double,
    )

    private fun parseNodes(block: String): List<SwiftNode> =
        Regex("""Node\(([0-9.-]+),\s*([0-9.-]+),\s*\.([a-z]+)\)""")
            .findAll(block)
            .map { SwiftNode(it.groupValues[1].toDouble(), it.groupValues[2].toDouble(), it.groupValues[3]) }
            .toList()

    private fun parseSwiftDepotFiles(): Triple<Map<String, SwiftTrace>, Map<String, SwiftSecondaryLead>, Map<String, SwiftSite>> {
        val branchLineIds = mapOf(
            "RealBranchLine.pingtungLine" to "tra:屏東線",
            "RealBranchLine.northLinkLine" to "tra:北迴線",
            "RealBranchLine.taitungLine" to "tra:臺東線",
            "RealBranchLine.yilanLine" to "tra:宜蘭線",
        )
        val traces = LinkedHashMap<String, SwiftTrace>()
        val leads = LinkedHashMap<String, SwiftSecondaryLead>()
        val sites = LinkedHashMap<String, SwiftSite>()
        val files = swiftPresentationDir.listFiles { f ->
            f.isFile && f.name.startsWith("RealLineDepotTraces") && f.name.endsWith(".swift")
        }?.sortedBy { it.name }.orEmpty()

        val approachRegex = Regex("""private static let (\w+Approach)\s*=\s*\[(.*?)\n    ]""", RegexOption.DOT_MATCHES_ALL)
        val traceRegex = Regex(
            """static let (\w+)\s*=\s*RealLineDepotTrace\((.*?)\n    \)(?:\.with\(approach:\s*(\w+)\))?""",
            RegexOption.DOT_MATCHES_ALL,
        )
        val leadRegex = Regex(
            """static let (\w+)\s*=\s*RealLineDepotTrace\.SecondaryLead\((.*?)\n    \)""",
            RegexOption.DOT_MATCHES_ALL,
        )
        val siteRegex = Regex(
            """static let (\w+OnRealTracks)\s*=\s*RealLineDepotSite\((.*?)\n    \)""",
            RegexOption.DOT_MATCHES_ALL,
        )
        val berthRegex = Regex("""Berth\(way:\s*(\d+),\s*nodes:\s*\[([^\]]+)]""")

        for (file in files) {
            val text = file.readText()
            val approaches = approachRegex.findAll(text).associate { it.groupValues[1] to parseNodes(it.groupValues[2]) }
            for (m in traceRegex.findAll(text)) {
                val id = m.groupValues[1]
                val body = m.groupValues[2]
                val approachName = m.groupValues[3]
                val root = checkNotNull(Regex("""root:\s*(\d+)""").find(body)).groupValues[1].toLong()
                val nodes = parseNodes(body)
                val berths = berthRegex.findAll(body).map { b ->
                    val way = b.groupValues[1].toLong()
                    val idxs = b.groupValues[2].split(",").mapNotNull { it.trim().takeIf(String::isNotEmpty)?.toInt() }
                    SwiftBerth(way, idxs)
                }.toList()
                traces[id] = SwiftTrace(id, root, nodes, berths, approaches[approachName].orEmpty())
            }
            for (m in leadRegex.findAll(text)) {
                val id = m.groupValues[1]
                val body = m.groupValues[2]
                val root = checkNotNull(Regex("""root:\s*(\d+)""").find(body)).groupValues[1].toLong()
                val joinsWay = checkNotNull(Regex("""joinsWay:\s*(\d+)""").find(body)).groupValues[1].toLong()
                leads[id] = SwiftSecondaryLead(id, root, parseNodes(body), joinsWay)
            }
            for (m in siteRegex.findAll(text)) {
                val id = m.groupValues[1]
                val body = m.groupValues[2]
                fun str(key: String): String? = Regex("""\b$key:\s*"([^"]*)"""").find(body)?.groupValues?.get(1)
                val lineMatch = checkNotNull(Regex("""\bline:\s*(?:"([^"]*)"|(RealBranchLine\.\w+))""").find(body))
                val line = lineMatch.groupValues[1].takeIf(String::isNotEmpty)
                    ?: checkNotNull(branchLineIds[lineMatch.groupValues[2]]) { "Unknown branch line ${lineMatch.groupValues[2]}" }
                val junc = checkNotNull(Regex("""junction:\s*\(([0-9.-]+),\s*([0-9.-]+)\)""").find(body))
                val tracedMatch = checkNotNull(Regex("""traced:\s*\.(\w+)(?:\.with\(secondLead:\s*\.(\w+)\))?""").find(body))
                val rampMatch = Regex("""crossoverRamp:\s*([0-9.]+)\s*\*\s*RealLineAcquisition\.metre""").find(body)
                val farMatch = Regex("""farCrossoverFurther:\s*([0-9.]+)""").find(body)
                val carsMatch = Regex("""sidingCars:\s*(\d+)""").find(body)
                sites[id] = SwiftSite(
                    id = id,
                    line = line,
                    english = checkNotNull(str("english")),
                    chinese = checkNotNull(str("chinese")),
                    junctionLat = junc.groupValues[1].toDouble(),
                    junctionLon = junc.groupValues[2].toDouble(),
                    beyond = str("beyond"),
                    compact = body.contains("compact: true"),
                    stablesFor = str("stablesFor"),
                    sidingCars = carsMatch?.groupValues?.get(1)?.toInt(),
                    standsClearOfItsCrossover = body.contains("standsClearOfItsCrossover: true"),
                    tracedId = tracedMatch.groupValues[1],
                    secondLeadId = tracedMatch.groupValues[2].takeIf(String::isNotEmpty),
                    tandem = body.contains("tandem: true"),
                    throatTurnout = body.contains("throatTurnout: true"),
                    crossoverRamp = rampMatch?.groupValues?.get(1)?.toDouble()?.times(RealLineDepotEngine.metre),
                    farCrossoverFurther = farMatch?.groupValues?.get(1)?.toDouble() ?: 0.0,
                )
            }
        }
        return Triple(traces, leads, sites)
    }

    @Test fun swiftSourcesSha256Locks() {
        val expected = mapOf(
            "RealLineDepotTraces.swift" to "dd0e508e28dca6890173af30aae5d5dc66f55dfdbdd565cf09113b0919d4b768",
            "RealLineDepotTracesEast.swift" to "9485b06cd4b85b5028c16bc9499f28a9099956b38015608a363165b0e2a9a1fd",
            "RealLineDepotTracesKansaiPhase2h.swift" to "3f3ebea6adb9bbcfa3342ff4c74e97cc553fbf1262ec734950031af71d9f76ce",
            "RealLineDepotTracesPhase2g2i.swift" to "e409bf96fcc8e1987b9b7c61575e77ab7fda229c74985986dfcb961acdc45e1d",
            "RealLineDepotTracesSanying.swift" to "f0338e05b57e2239bf7ee92027ff038e725a88106614fdadaf021b33ec2b4bc5",
            "RealLineDepotTracesSecondLeads.swift" to "fa9351fb9195f52b4931db131fbb320dcd25e8e3cf099b842294e823adea29e0",
            "RealLineDepotTracesTHSRZuoying.swift" to "cb15f24e85b0b7e18840cc20b10d51970f7e17d6e5ad0c7ecc1022393f268634",
            "RealLineDepotTracesTaiwanWaveE1.swift" to "7cea3b6369389ed4e1e02a1ac9a19aee485de98343e1f6c234b0d89bbd0d611d",
            "RealLineDepotTracesTandem.swift" to "8d03d0ee751dfd9216cd95ef5a7c89d890d5ac0bbdac83dcaac70b85f5ce6b20",
        )
        val actualFiles = swiftPresentationDir.listFiles { f ->
            f.isFile && f.name.startsWith("RealLineDepotTraces") && f.name.endsWith(".swift")
        }?.map { it.name }?.toSet().orEmpty()
        assertEquals("Swift RealLineDepotTraces*.swift inventory drifted", expected.keys, actualFiles)
        for ((name, digest) in expected) {
            assertEquals(name, digest, sha256(swiftPresentationDir.resolve(name).readBytes()))
        }
    }

    @Test fun all31TracesAndSecondLeadsMatchSwiftSourceExactly() {
        val (swiftTraces, swiftLeads, _) = parseSwiftDepotFiles()
        assertEquals(27, swiftTraces.size)
        assertEquals(4, swiftLeads.size)
        assertEquals(31, swiftTraces.size + swiftLeads.size)

        assertEquals(swiftTraces.keys, Traces.tracesById.keys)
        assertEquals(swiftLeads.keys, Traces.secondLeadsById.keys)
        assertEquals(31, Traces.tracesById.size + Traces.secondLeadsById.size)

        for ((id, expected) in swiftTraces) {
            val actual = checkNotNull(Traces.tracesById[id]) { "Missing Kotlin trace $id" }
            assertEquals("$id root", expected.root, actual.root)
            assertEquals("$id node count", expected.nodes.size, actual.nodes.size)
            assertEquals("$id first node", expected.nodes.first(), actual.nodes.first().let { SwiftNode(it.latitude, it.longitude, it.level.name) })
            assertEquals("$id last node", expected.nodes.last(), actual.nodes.last().let { SwiftNode(it.latitude, it.longitude, it.level.name) })
            assertEquals("$id all nodes", expected.nodes, actual.nodes.map { SwiftNode(it.latitude, it.longitude, it.level.name) })
            assertEquals("$id berths", expected.berths, actual.berths.map { SwiftBerth(it.way, it.nodes) })
            assertEquals("$id approach", expected.approach, actual.approach.map { SwiftNode(it.latitude, it.longitude, it.level.name) })
        }

        for ((id, expected) in swiftLeads) {
            val actual = checkNotNull(Traces.secondLeadsById[id]) { "Missing Kotlin secondary lead $id" }
            assertEquals("$id root", expected.root, actual.root)
            assertEquals("$id joinsWay", expected.joinsWay, actual.joinsWay)
            assertEquals("$id node count", expected.nodes.size, actual.nodes.size)
            assertEquals("$id first node", expected.nodes.first(), actual.nodes.first().let { SwiftNode(it.latitude, it.longitude, it.level.name) })
            assertEquals("$id last node", expected.nodes.last(), actual.nodes.last().let { SwiftNode(it.latitude, it.longitude, it.level.name) })
            assertEquals("$id all nodes", expected.nodes, actual.nodes.map { SwiftNode(it.latitude, it.longitude, it.level.name) })
        }
    }

    @Test fun all27OnRealTracksSitesAndBoughtDefaultsMatchSwiftSource() {
        val (_, _, swiftSites) = parseSwiftDepotFiles()
        val depotSwift = swiftPresentationDir.resolve("RealLineDepot.swift").readText()
        fun parseList(label: String): List<String> {
            val section = depotSwift.substringAfter("static let $label: [RealLineDepotSite] = [").substringBefore("\n    ]")
            return Regex("""\b(\w+OnRealTracks)\b""").findAll(section).map { it.groupValues[1] }.toList()
        }
        val swiftOnRealOrder = parseList("onRealTracks")
        val swiftBoughtOrder = parseList("boughtOnRealTracks")

        assertEquals(27, swiftOnRealOrder.size)
        assertEquals(12, swiftBoughtOrder.size)
        assertEquals(swiftOnRealOrder, RealLineDepotEngine.onRealTracks)
        assertEquals(swiftBoughtOrder, RealLineDepotEngine.boughtOnRealTracks)
        assertEquals(swiftOnRealOrder, Traces.onRealTracksById.keys.toList())
        assertEquals(27, Traces.onRealTracks.size)
        assertEquals(12, Traces.boughtOnRealTracks.size)
        assertEquals(swiftBoughtOrder.map { checkNotNull(Traces.onRealTracksById[it]) }, Traces.boughtOnRealTracks)
        assertEquals("Legacy 8-site list unchanged", 8, Traces.sites.size)

        for ((id, expected) in swiftSites) {
            val actual = checkNotNull(Traces.onRealTracksById[id]) { "Missing Kotlin site $id" }
            val expectedTrace = checkNotNull(Traces.tracesById[expected.tracedId])
            val expectedLead = expected.secondLeadId?.let { checkNotNull(Traces.secondLeadsById[it]) }
            assertEquals("$id line", expected.line, actual.line)
            assertEquals("$id english", expected.english, actual.english)
            assertEquals("$id chinese", expected.chinese, actual.chinese)
            assertEquals("$id junction lat", expected.junctionLat.toRawBits(), actual.junction.latitude.toRawBits())
            assertEquals("$id junction lon", expected.junctionLon.toRawBits(), actual.junction.longitude.toRawBits())
            assertEquals("$id yard", expectedTrace.yard, actual.yard)
            assertEquals("$id sidings", expectedTrace.berths.size, actual.sidings)
            assertEquals("$id beyond", expected.beyond, actual.beyond)
            assertEquals("$id compact", expected.compact, actual.compact)
            assertEquals("$id stablesFor", expected.stablesFor, actual.stablesFor)
            assertEquals("$id sidingCars", expected.sidingCars, actual.sidingCars)
            assertEquals("$id standsClearOfItsCrossover", expected.standsClearOfItsCrossover, actual.standsClearOfItsCrossover)
            assertEquals("$id tandem", expected.tandem, actual.tandem)
            assertEquals("$id throatTurnout", expected.throatTurnout, actual.throatTurnout)
            assertEquals("$id crossoverRamp", expected.crossoverRamp, actual.crossoverRamp)
            assertEquals("$id farCrossoverFurther", expected.farCrossoverFurther.toRawBits(), actual.farCrossoverFurther.toRawBits())
            assertEquals("$id trace root", expectedTrace.root, actual.traced.root)
            assertEquals("$id trace nodes", expectedTrace.nodes, actual.traced.nodes)
            assertEquals("$id trace berths", expectedTrace.berths, actual.traced.berths)
            assertEquals("$id trace approach", expectedTrace.approach, actual.traced.approach)
            assertEquals("$id secondLead", expectedLead, actual.traced.secondLead)
        }
    }

    @Test fun auditCoordinatesRegionBoundsAndDualLeadContinuity() {
        val regionBounds = mapOf(
            "TAIWAN" to Pair(21.5..26.5, 118.0..122.5),
            "KYUSHU" to Pair(30.0..35.0, 128.5..132.6),
            "KANSAI" to Pair(33.3..36.0, 134.0..137.0),
        )
        fun regionOf(line: String): String = when {
            line.startsWith("kyushushinkansen:") || line.startsWith("fksubway:") -> "KYUSHU"
            line.startsWith("jrwest:") || line.startsWith("kintetsu:") || line.startsWith("tokaidoshinkansen:") -> "KANSAI"
            else -> "TAIWAN"
        }

        val dualLeadSites = mutableListOf<String>()
        for ((id, site) in Traces.onRealTracksById) {
            val trace = site.traced
            assertTrue("$id must have >= 2 nodes", trace.nodes.size >= 2)
            assertTrue("$id must have >= 1 berth", trace.berths.isNotEmpty())
            assertEquals("$id sidings == berths.size", trace.berths.size, site.sidings)
            for (berth in trace.berths) {
                assertTrue("$id berth ${berth.way} must have >= 2 nodes", berth.nodes.size >= 2)
                assertTrue("$id berth ${berth.way} indices valid", berth.nodes.all { it in trace.nodes.indices })
                assertEquals("$id berth ${berth.way} starts at root index 0", 0, berth.nodes.first())
            }

            val rootNode = trace.nodes.first()
            val junctionGapM = haversineMetres(site.junction.latitude, site.junction.longitude, rootNode.latitude, rootNode.longitude)
            assertTrue("$id junction gap ${junctionGapM} m exceeds 1 m", junctionGapM <= 1.0)

            val (latRange, lonRange) = checkNotNull(regionBounds[regionOf(site.line)])
            val allNodes = trace.nodes + trace.approach + trace.secondLead?.nodes.orEmpty()
            for (node in allNodes) {
                assertTrue("$id positive lat ${node.latitude}", node.latitude > 0.0)
                assertTrue("$id positive lon ${node.longitude}", node.longitude > 0.0)
                assertTrue("$id lat ${node.latitude} outside $latRange", node.latitude in latRange)
                assertTrue("$id lon ${node.longitude} outside $lonRange", node.longitude in lonRange)
            }

            trace.secondLead?.let { lead ->
                dualLeadSites += id
                assertTrue("$id secondLead must have >= 2 nodes", lead.nodes.size >= 2)
                val joinNode = lead.nodes.last()
                val minDist = trace.nodes.minOf { n -> haversineMetres(joinNode.latitude, joinNode.longitude, n.latitude, n.longitude) }
                assertTrue("$id secondLead terminal node ${minDist} m away from primary trace", minDist <= 0.01)
            }
        }
        assertEquals(
            setOf("hinenoOnRealTracks", "klrtOnRealTracks", "luzhuOnRealTracks", "shisizhangOnRealTracks"),
            dualLeadSites.toSet(),
        )
    }

    @Test fun auditEmptyCollectionsEngineConversionAndCatalogIntegration() {
        val emptyTrace = Traces.RealLineDepotTrace(0L, emptyList(), emptyList())
        assertEquals(Traces.Point(0.0, 0.0) to Traces.Point(0.0, 0.0), emptyTrace.yard)

        val singleNodeBerth = Traces.RealLineDepotTrace(
            1L,
            listOf(Traces.Node(25.0, 121.5, Traces.Level.surface)),
            listOf(Traces.Berth(1L, listOf(0)), Traces.Berth(2L, listOf(0, 99))),
        )
        assertEquals(Traces.Point(25.0, 121.5) to Traces.Point(25.0, 121.5), singleNodeBerth.yard)

        // Verify approach + secondLead ordering stays disjoint in RealLineDepotTraceEngine.Trace.
        val combined = Traces.beitun.with(RealLineDepotTracesSecondLeadsEngine.klrtSouth)
        val combinedEngine = Traces.toEngineTrace(combined)
        assertEquals(Traces.beitun.nodes.size until Traces.beitun.nodes.size + Traces.beitun.approach.size, combinedEngine.approachNodes)
        val expectedLeadStart = Traces.beitun.nodes.size + Traces.beitun.approach.size
        assertEquals(expectedLeadStart until expectedLeadStart + RealLineDepotTracesSecondLeadsEngine.klrtSouth.nodes.size, combinedEngine.secondLeadNodes)

        // Verify all 27 surveyed sites convert cleanly to RealLineDepotEngine.Site and plug into Catalog.
        val converted = Traces.onRealTracksById.mapValues { (_, site) -> Traces.toEngineSite(site) }
        val catalog = RealLineDepotEngine.Catalog { id -> checkNotNull(converted[id]) { "Missing converted site $id" } }
        for ((id, site) in Traces.onRealTracksById) {
            val engineSite = checkNotNull(converted[id])
            val engineTrace = checkNotNull(engineSite.traced)
            assertEquals("$id engine lead >= 1", true, RealLineDepotTraceEngine.lead(engineTrace) >= 1)
            val realVectors = engineTrace.nodes.map { n -> RealLineDepotEngine.V(n.longitude * 100_000.0, n.latitude * 100_000.0) }
            assertTrue("$id groundSamples non-empty", RealLineDepotTraceEngine.groundSamples(engineTrace, realVectors, 500.0).isNotEmpty())
            assertEquals("$id approachNodes size", site.traced.approach.size, engineTrace.approachNodes.count())
            assertEquals("$id secondLeadNodes size", site.traced.secondLead?.nodes?.size ?: 0, engineTrace.secondLeadNodes.count())
            if (site.traced.secondLead != null) assertNotNull("$id engine secondLead", engineTrace.secondLead)

            val realSites = catalog.sites(site.line, real = true)
            assertTrue("$id present in Catalog.sites(real=true)", realSites.any { it.chinese == site.chinese && it.traced != null })
            val boughtRealSites = catalog.bought(site.line, real = true, blockSections = true)
            assertTrue("$id present in Catalog.bought(real=true)", boughtRealSites.any { it.chinese == site.chinese && it.traced != null })
        }
    }
}
