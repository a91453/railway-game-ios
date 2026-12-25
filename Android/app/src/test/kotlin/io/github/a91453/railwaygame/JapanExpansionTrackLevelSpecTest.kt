package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ExpansionTrackElevationTier.AT_GRADE
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.DEEP_UNDERGROUND
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.LOW_VIADUCT
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.MOUNTAIN_TUNNEL
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.SEA_BRIDGE
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.SHALLOW_UNDERGROUND
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.STANDARD_VIADUCT
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.STREET_TRAM
import io.github.a91453.railwaygame.ExpansionTrackElevationTier.UPPER_VIADUCT
import io.github.a91453.railwaygame.JapanExpansionTrackLevelProblem as Problem
import io.github.a91453.railwaygame.JapanExpansionTrackLevelSpec as Spec
import io.github.a91453.railwaygame.TrackElevationPendingScope as PendingScope
import io.github.a91453.railwaygame.TrackSurveyStatus as SurveyStatus
import io.github.a91453.railwaygame.TractionClearanceClass as Clearance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier

/**
 * Decision 2109: the Android copy of iOS's decision 1491
 * (`Tests/GamePresentationStandaloneTests/JapanExpansionTrackLevelTests.swift`),
 * plus cross-platform zero-drift checks against the Swift sources, the wiring
 * specs, `MultiRegionContracts.swift` and `tools/japan-corridor/track_elevation_spec.json`.
 */
class JapanExpansionTrackLevelSpecTest {
    private val specPath = "Sources/GamePresentation/JapanExpansionTrackLevelSpec.swift"
    private val swiftTestsPath = "Tests/GamePresentationStandaloneTests/JapanExpansionTrackLevelTests.swift"
    private val nagoyaSwiftPath = "Sources/GamePresentation/NagoyaWave1WiringSpec.swift"
    private val tokyoSwiftPath = "Sources/GamePresentation/TokyoWave12WiringSpec.swift"
    private val portalSwiftPath = "Sources/GameCore/World/MultiRegionContracts.swift"
    private val jsonPath = "tools/japan-corridor/track_elevation_spec.json"

    @Suppress("UNCHECKED_CAST")
    private fun obj(value: Any?): Map<String, Any?> = value as Map<String, Any?>

    @Suppress("UNCHECKED_CAST")
    private fun arr(value: Any?): List<Any?> = value as List<Any?>

    private fun str(value: Any?): String = value as String

    private fun bool(value: Any?): Boolean = value as Boolean

    private fun wholeInt(value: Any?): Int {
        val text = (value as StyleJsonNumber).text
        require('.' !in text && 'e' !in text && 'E' !in text) { "Non-integer JSON number: $text" }
        return text.toInt()
    }

    private fun region(raw: String): Map3DCorridorRegion =
        checkNotNull(Map3DCorridorRegion.entries.firstOrNull { it.rawValue == raw }) { "Unknown region: $raw" }

    private fun tier(raw: String): ExpansionTrackElevationTier =
        checkNotNull(ExpansionTrackElevationTier.fromRawValue(raw)) { "Unknown tier: $raw" }

    private fun traction(raw: String): Clearance =
        checkNotNull(Clearance.fromRawValue(raw)) { "Unknown clearance class: $raw" }

    private fun status(raw: String): SurveyStatus =
        checkNotNull(SurveyStatus.fromRawValue(raw)) { "Unknown survey status: $raw" }

    private fun scope(raw: String): PendingScope =
        checkNotNull(PendingScope.fromRawValue(raw)) { "Unknown pending scope: $raw" }

    private fun loadJson(): Map<String, Any?> =
        obj(StyleJson.parse(StringsAndWiringTestSources.repositoryFile(jsonPath).readText()))

    private fun findFloatPaths(value: Any?, path: String = "$"): List<String> = when (value) {
        is StyleJsonNumber -> if ('.' in value.text || 'e' in value.text || 'E' in value.text) listOf(path) else emptyList()
        is Map<*, *> -> value.entries.flatMap { (k, v) -> findFloatPaths(v, "$path.$k") }
        is List<*> -> value.flatMapIndexed { i, v -> findFloatPaths(v, "$path[$i]") }
        else -> emptyList()
    }

    // The JSON, row by row

    @Test
    fun tiersAndClearancesMatchTheJSON() {
        val file = loadJson()
        assertEquals("no float anywhere in track_elevation_spec.json", emptyList<String>(), findFloatPaths(file))
        assertEquals("JAPAN-EXPANSION-TRACK-LEVEL-SPEC", str(file["schema"]))
        assertEquals(1_491, wholeInt(file["decision"]))
        assertEquals("cm", str(file["unit"]))

        val jsonTiers = arr(file["tiers"]).map { obj(it) }
        assertEquals(jsonTiers.map { str(it["id"]) }, ExpansionTrackElevationTier.entries.map { it.rawValue })
        for (row in jsonTiers) {
            val id = str(row["id"])
            assertEquals(id, wholeInt(row["elevationCm"]), ExpansionTrackElevationTier.fromRawValue(id)?.elevationCm)
        }

        val jsonClearances = arr(file["clearanceClasses"]).map { obj(it) }
        assertEquals(jsonClearances.map { str(it["id"]) }, Clearance.entries.map { it.rawValue })
        for (row in jsonClearances) {
            val id = str(row["id"])
            assertEquals(id, wholeInt(row["minimumCm"]), Clearance.fromRawValue(id)?.minimumClearanceCm)
        }
        assertEquals(600, Clearance.OVERHEAD.minimumClearanceCm)
        assertEquals(500, Clearance.THIRD_RAIL.minimumClearanceCm)
        assertEquals(550, Clearance.STREET_TRAM.minimumClearanceCm)
    }

    @Test
    fun tablesMatchTheJSONRowByRow() {
        val file = loadJson()

        val jsonExternal = arr(file["externalLines"]).map {
            val row = obj(it)
            ExternalTrackLine(
                lineID = str(row["lineID"]),
                traction = traction(str(row["traction"])),
                provisional = bool(row["provisional"]),
            )
        }
        assertEquals(jsonExternal, Spec.externalLines)

        val jsonSegments = arr(file["segments"]).map {
            val row = obj(it)
            TrackElevationSegment(
                id = str(row["id"]),
                region = region(str(row["region"])),
                lineID = str(row["lineID"]),
                from = str(row["from"]),
                to = str(row["to"]),
                branch = bool(row["branch"]),
                tier = tier(str(row["tier"])),
                deckTiers = arr(row["deckTiers"]).map { d -> tier(str(d)) },
                surveyStatus = status(str(row["surveyStatus"])),
            )
        }
        assertEquals(jsonSegments.size, Spec.segments.size)
        for ((jsonRow, kotlinRow) in jsonSegments.zip(Spec.segments)) {
            assertEquals(jsonRow.id, jsonRow, kotlinRow)
        }

        val jsonCrossings = arr(file["crossings"]).map {
            val row = obj(it)
            GradeSeparatedCrossing(
                id = str(row["id"]),
                region = region(str(row["region"])),
                surveyStatus = status(str(row["surveyStatus"])),
                levels = arr(row["levels"]).map { levelRaw ->
                    val lvl = obj(levelRaw)
                    GradeSeparatedLevel(
                        tier = tier(str(lvl["tier"])),
                        lines = arr(lvl["lines"]).map { refRaw ->
                            val r = obj(refRaw)
                            TrackLineReference(
                                lineID = str(r["lineID"]),
                                station = str(r["station"]),
                                track = str(r["track"]),
                                traction = traction(str(r["traction"])),
                            )
                        },
                    )
                },
            )
        }
        assertEquals(jsonCrossings.size, Spec.crossings.size)
        for ((jsonRow, kotlinRow) in jsonCrossings.zip(Spec.crossings)) {
            assertEquals(jsonRow.id, jsonRow, kotlinRow)
        }

        val jsonPortals = arr(file["portals"]).map {
            val row = obj(it)
            PortalElevationAnchor(
                portalID = str(row["portalID"]),
                fromRegion = region(str(row["fromRegion"])),
                toRegion = region(str(row["toRegion"])),
                systemID = str(row["systemID"]),
                lineID = str(row["lineID"]),
                tunnelSectionID = row["tunnelSectionID"] as String?,
                fromSideTier = tier(str(row["fromSideTier"])),
                toSideTier = tier(str(row["toSideTier"])),
                surveyStatus = status(str(row["surveyStatus"])),
            )
        }
        assertEquals(jsonPortals, Spec.portalAnchors)

        val jsonPending = arr(file["pendingItems"]).map {
            val row = obj(it)
            TrackElevationPending(id = str(row["id"]), scope = scope(str(row["scope"])))
        }
        assertEquals(jsonPending, Spec.pendingItems)
    }

    // The wiring specs and the portal catalog

    @Test
    fun validateAgainstWiringSpecsFindsNothing() {
        assertEquals(emptyList<Problem>(), Spec.validateAgainstWiringSpecs())
    }

    @Test
    fun everyWiringSpecStationIsOnATier() {
        val segments = Spec.segments
        var rows = 0
        for (line in Spec.nagoyaWiringLines) {
            val codes = line.main
            val covered = segments.filter { it.lineID == line.id }.flatMap { segment ->
                val a = codes.indexOf(segment.from)
                val b = codes.indexOf(segment.to)
                if (a < 0 || b < 0 || a > b) emptyList() else codes.subList(a, b + 1)
            }
            assertEquals(line.id, codes, covered)
            rows += covered.size
        }
        assertEquals(Spec.NAGOYA_EXPECTED_ROWS, rows)

        rows = 0
        for (line in Spec.tokyoWiringLines) {
            for ((branch, codes) in listOf(false to line.main, true to line.branch)) {
                val covered = segments.filter { it.lineID == line.id && it.branch == branch }.flatMap { segment ->
                    val a = codes.indexOf(segment.from)
                    val b = codes.indexOf(segment.to)
                    if (a < 0 || b < 0 || a > b) emptyList() else codes.subList(a, b + 1)
                }
                assertEquals("${line.id} branch $branch", codes, covered)
                rows += covered.size
            }
        }
        assertEquals(Spec.TOKYO_EXPECTED_ROWS, rows)
    }

    @Test
    fun theFourShinkansenPortalsKeepOneLevel() {
        val anchors = Spec.portalAnchors
        assertEquals(Spec.REQUIRED_PORTALS, anchors.map { it.portalID })
        for (anchor in anchors) {
            val portal = Spec.borderPortal(anchor.portalID)
            assertNotNull(anchor.portalID, portal)
            portal!!
            assertEquals(anchor.portalID, portal.fromRegion, anchor.fromRegion)
            assertEquals(anchor.portalID, portal.toRegion, anchor.toRegion)
            assertEquals(anchor.portalID, portal.tunnelSectionID, anchor.tunnelSectionID)
            assertTrue(anchor.portalID, anchor.systemID in portal.systemIDs)
            assertEquals(anchor.portalID, anchor.fromSideTier, anchor.toSideTier)
            assertEquals(anchor.portalID, anchor.tunnelSectionID != null, anchor.fromSideTier == MOUNTAIN_TUNNEL)
        }
    }

    // Clearances

    @Test
    fun everyCrossingIsSafe() {
        val crossings = Spec.crossings
        assertTrue(crossings.size >= 12)
        for (crossing in crossings) {
            assertTrue(crossing.id, Spec.isClearanceSafe(crossing))
            assertEquals(crossing.id, emptyList<Problem>(), Spec.clearanceProblems(crossing))
        }
        val ids = crossings.map { it.id }.toSet()
        for (id in listOf("nagoya-station", "tokyo-station", "hiroshima", "keikyu-kamata", "shinagawa", "shibuya", "shinjuku", "oimachi", "okayama")) {
            assertTrue(id, id in ids)
        }
    }

    @Test
    fun unsafeClearancesAreRejected() {
        val wire = TrackLineReference("jreast:JY", "JY01", "both", Clearance.OVERHEAD)
        val rail = TrackLineReference("metro:G", "G01", "both", Clearance.THIRD_RAIL)
        val tram = TrackLineReference("hiroden:city", "広島駅", "both", Clearance.STREET_TRAM)
        fun crossing(levels: List<Pair<ExpansionTrackElevationTier, List<TrackLineReference>>>) =
            GradeSeparatedCrossing(
                id = "probe",
                region = Map3DCorridorRegion.JP_TOKYO,
                surveyStatus = SurveyStatus.TEMPLATE_BASELINE,
                levels = levels.map { GradeSeparatedLevel(tier = it.first, lines = it.second) },
            )

        // 300 cm over a wire, a third rail and a tram: too little for each.
        val tight = crossing(listOf(STANDARD_VIADUCT to listOf(wire), LOW_VIADUCT to listOf(wire)))
        assertFalse(Spec.isClearanceSafe(tight))
        assertEquals(
            listOf(Problem.InsufficientClearance("probe", STANDARD_VIADUCT, LOW_VIADUCT, 300, 600)),
            Spec.clearanceProblems(tight),
        )
        assertEquals(
            listOf(Problem.InsufficientClearance("probe", STANDARD_VIADUCT, LOW_VIADUCT, 300, 500)),
            Spec.clearanceProblems(crossing(listOf(STANDARD_VIADUCT to listOf(wire), LOW_VIADUCT to listOf(rail)))),
        )
        assertEquals(
            listOf(Problem.InsufficientClearance("probe", STANDARD_VIADUCT, LOW_VIADUCT, 300, 550)),
            Spec.clearanceProblems(crossing(listOf(STANDARD_VIADUCT to listOf(wire), LOW_VIADUCT to listOf(tram, rail)))),
        )
        // 650 cm is enough over a wire, 950 cm over a tram.
        assertTrue(Spec.isClearanceSafe(crossing(listOf(UPPER_VIADUCT to listOf(wire), STANDARD_VIADUCT to listOf(wire)))))
        assertTrue(Spec.isClearanceSafe(crossing(listOf(UPPER_VIADUCT to listOf(wire), LOW_VIADUCT to listOf(tram)))))

        // Two levels at one height: a tram in the street over a line on the ground.
        assertEquals(
            listOf(Problem.Collision("probe", AT_GRADE)),
            Spec.clearanceProblems(crossing(listOf(STREET_TRAM to listOf(tram), AT_GRADE to listOf(wire)))),
        )
        assertTrue(
            Problem.Collision("probe", AT_GRADE) in
                Spec.clearanceProblems(crossing(listOf(AT_GRADE to listOf(wire), AT_GRADE to listOf(rail)))),
        )
        assertEquals(
            listOf(Problem.LevelsOutOfOrder("probe", DEEP_UNDERGROUND, AT_GRADE)),
            Spec.clearanceProblems(crossing(listOf(DEEP_UNDERGROUND to listOf(wire), AT_GRADE to listOf(wire)))),
        )
        assertEquals(
            listOf(Problem.TooFewLevels("probe")),
            Spec.clearanceProblems(crossing(listOf(AT_GRADE to listOf(wire)))),
        )
        assertTrue(
            Problem.EmptyLevel("probe", SHALLOW_UNDERGROUND) in
                Spec.clearanceProblems(crossing(listOf(AT_GRADE to listOf(wire), SHALLOW_UNDERGROUND to emptyList()))),
        )
        assertEquals(null, Spec.requiredClearanceCm(GradeSeparatedLevel(AT_GRADE, emptyList())))
    }

    @Test
    fun theCheckerCatchesBrokenTables() {
        fun editSegment(
            checker: JapanExpansionTrackLevelChecker,
            id: String,
            transform: (TrackElevationSegment) -> TrackElevationSegment,
        ): JapanExpansionTrackLevelChecker {
            val index = checker.segments.indexOfFirst { it.id == id }
            assertTrue("segment $id", index >= 0)
            return checker.copy(segments = checker.segments.toMutableList().apply { this[index] = transform(this[index]) })
        }

        fun editCrossing(
            checker: JapanExpansionTrackLevelChecker,
            id: String,
            transform: (GradeSeparatedCrossing) -> GradeSeparatedCrossing,
        ): JapanExpansionTrackLevelChecker {
            val index = checker.crossings.indexOfFirst { it.id == id }
            assertTrue("crossing $id", index >= 0)
            return checker.copy(crossings = checker.crossings.toMutableList().apply { this[index] = transform(this[index]) })
        }

        val fakeLine = editSegment(JapanExpansionTrackLevelChecker(), "nagoyasubway:H|H01..H04") {
            it.copy(lineID = "nagoyasubway:Z")
        }.problems()
        assertTrue(Problem.UnknownLine("nagoyasubway:Z") in fakeLine)
        assertTrue(Problem.Coverage("nagoyasubway:H", branch = false) in fakeLine)

        val fakeStation = editCrossing(JapanExpansionTrackLevelChecker(), "nagoya-station") { c ->
            val levels = c.levels.toMutableList()
            val lines = levels[2].lines.toMutableList()
            lines[0] = lines[0].copy(station = "H99")
            levels[2] = levels[2].copy(lines = lines)
            c.copy(levels = levels)
        }.problems()
        assertTrue(Problem.UnknownStation("nagoyasubway:H", "H99") in fakeStation)

        val sameLevel = editCrossing(JapanExpansionTrackLevelChecker(), "shinagawa") { c ->
            val levels = c.levels.toMutableList()
            levels[0] = levels[0].copy(tier = AT_GRADE)
            c.copy(levels = levels)
        }.problems()
        assertTrue(Problem.Collision("shinagawa", AT_GRADE) in sameLevel)

        val tightChecker = editSegment(
            editCrossing(JapanExpansionTrackLevelChecker(), "hiroshima") { c ->
                val levels = c.levels.toMutableList()
                levels[0] = levels[0].copy(tier = STANDARD_VIADUCT)
                c.copy(levels = levels)
            },
            "sanyoshinkansen:SYK|広島",
        ) { it.copy(tier = STANDARD_VIADUCT) }
        assertEquals(
            listOf(Problem.InsufficientClearance("hiroshima", STANDARD_VIADUCT, LOW_VIADUCT, 300, 550)),
            tightChecker.problems(),
        )

        val traction = editCrossing(JapanExpansionTrackLevelChecker(), "tokyo-station") { c ->
            val levels = c.levels.toMutableList()
            val lines = levels[2].lines.toMutableList()
            lines[0] = lines[0].copy(traction = Clearance.OVERHEAD)
            levels[2] = levels[2].copy(lines = lines)
            c.copy(levels = levels)
        }.problems()
        assertTrue(Problem.TractionMismatch("metro:M", Clearance.OVERHEAD, Clearance.THIRD_RAIL) in traction)

        val disagree = editSegment(JapanExpansionTrackLevelChecker(), "jreast:JC|JC01") {
            it.copy(tier = STANDARD_VIADUCT)
        }.problems()
        assertTrue(Problem.CrossingTierMismatch("tokyo-station", "jreast:JC", "JC01") in disagree)

        val step = JapanExpansionTrackLevelChecker().let { c ->
            c.copy(portalAnchors = c.portalAnchors.toMutableList().apply { this[0] = this[0].copy(toSideTier = AT_GRADE) })
        }.problems()
        assertTrue(Problem.PortalStep("portal-tokaido-east") in step)
        assertTrue(Problem.PortalTunnel("portal-tokaido-east") in step)

        val missing = JapanExpansionTrackLevelChecker().let { c ->
            c.copy(portalAnchors = c.portalAnchors.dropLast(1))
        }.problems()
        assertTrue(Problem.PortalMissing("portal-kanmon") in missing)

        val catalog = JapanExpansionTrackLevelChecker().let { c ->
            c.copy(portalAnchors = c.portalAnchors.toMutableList().apply { this[2] = this[2].copy(tunnelSectionID = "sanyo-rokko-tunnel") })
        }.problems()
        assertTrue(Problem.PortalMismatch("portal-sanyo-kansai") in catalog)

        val unpending = JapanExpansionTrackLevelChecker().let { c ->
            c.copy(pendingItems = c.pendingItems.filterNot { it.id == "toei:A|A01..A20" })
        }.problems()
        assertEquals(listOf(Problem.PendingMissing("toei:A|A01..A20")), unpending)

        val few = JapanExpansionTrackLevelChecker().let { c ->
            val keptCrossings = c.crossings.take(11)
            val keptIds = keptCrossings.map { it.id }.toSet()
            c.copy(
                crossings = keptCrossings,
                pendingItems = c.pendingItems.filterNot { it.scope == PendingScope.CROSSING && it.id !in keptIds },
            )
        }.problems()
        assertEquals(listOf(Problem.TooFewCrossings(11)), few)
    }

    /** Additional checker edge cases covering all 21 problem variants. */
    @Test
    fun checkerCoversEveryRemainingProblemVariant() {
        val base = JapanExpansionTrackLevelChecker()

        // DuplicateID (external colliding with wiring spec, and duplicate segment ID)
        val dupExternal = base.copy(
            externalLines = base.externalLines + ExternalTrackLine("jreast:JY", Clearance.OVERHEAD, provisional = true),
        ).problems()
        assertTrue(Problem.DuplicateID("jreast:JY") in dupExternal)

        // ExternalNotProvisional
        val settledUnknown = base.copy(
            externalLines = base.externalLines + ExternalTrackLine("unknownsys:X", Clearance.OVERHEAD, provisional = false),
        ).problems()
        assertTrue(Problem.ExternalNotProvisional("unknownsys:X") in settledUnknown)

        // WrongRegion on segment and crossing
        val wrongRegionSeg = base.copy(
            segments = base.segments.map {
                if (it.id == "jreast:JC|JC01") it.copy(region = Map3DCorridorRegion.JP_NAGOYA) else it
            },
        ).problems()
        assertTrue(Problem.WrongRegion("jreast:JC|JC01") in wrongRegionSeg)

        val wrongRegionCrossing = base.copy(
            crossings = base.crossings.map {
                if (it.id == "tokyo-station") it.copy(region = Map3DCorridorRegion.JP_NAGOYA) else it
            },
        ).problems()
        assertTrue(Problem.WrongRegion("tokyo-station") in wrongRegionCrossing)

        // SegmentRange (backwards range on wiring spec line and empty endpoint on external line)
        val reversedRange = base.copy(
            segments = base.segments.map {
                if (it.id == "jreast:JT|JT01..JT02") it.copy(from = "JT02", to = "JT01") else it
            },
        ).problems()
        assertTrue(Problem.SegmentRange("jreast:JT|JT01..JT02") in reversedRange)
        assertTrue(Problem.Coverage("jreast:JT", branch = false) in reversedRange)

        val emptyExternalEndpoint = base.copy(
            segments = base.segments.map {
                if (it.id == "twr:R|大井町") it.copy(from = "") else it
            },
        ).problems()
        assertTrue(Problem.SegmentRange("twr:R|大井町") in emptyExternalEndpoint)

        // Branch coverage broken
        val branchMissing = base.copy(
            segments = base.segments.filterNot { it.id == "metro:M|m03..m06" },
        ).problems()
        assertTrue(Problem.Coverage("metro:M", branch = true) in branchMissing)

        // Unknown line in crossing
        val unknownLineCrossing = base.copy(
            crossings = base.crossings.map { c ->
                if (c.id != "oimachi") c else c.copy(
                    levels = c.levels.mapIndexed { idx, lvl ->
                        if (idx != 1) lvl else lvl.copy(lines = listOf(TrackLineReference("mystery:X", "大井町", "both", Clearance.OVERHEAD)))
                    },
                )
            },
        ).problems()
        assertTrue(Problem.UnknownLine("mystery:X") in unknownLineCrossing)

        // Portal not in catalog & open portal placed on enclosed tier
        val unknownPortal = base.copy(
            portalAnchors = base.portalAnchors + PortalElevationAnchor(
                portalID = "portal-nowhere",
                fromRegion = Map3DCorridorRegion.JP_TOKYO,
                toRegion = Map3DCorridorRegion.JP_NAGOYA,
                systemID = "tokaidoshinkansen",
                lineID = "tokaidoshinkansen:TK",
                tunnelSectionID = null,
                fromSideTier = AT_GRADE,
                toSideTier = AT_GRADE,
                surveyStatus = SurveyStatus.TIER_CONFIRMED,
            ),
        ).problems()
        assertTrue(Problem.PortalMissing("portal-nowhere") in unknownPortal)

        val openPortalEnclosed = base.copy(
            portalAnchors = base.portalAnchors.map {
                if (it.portalID == "portal-tokaido-central") it.copy(fromSideTier = SHALLOW_UNDERGROUND, toSideTier = SHALLOW_UNDERGROUND) else it
            },
        ).problems()
        assertTrue(Problem.PortalTunnel("portal-tokaido-central") in openPortalEnclosed)

        // PendingDangling
        val dangling = base.copy(
            pendingItems = base.pendingItems + TrackElevationPending("jreast:JC|JC01", PendingScope.SEGMENT),
        ).problems()
        assertEquals(listOf(Problem.PendingDangling("jreast:JC|JC01")), dangling)
    }

    // Whole centimetres and value round trip

    @Test
    fun wholeCentimetresAndCodableRoundTrip() {
        assertEquals(3_800, Spec.verticalClearanceCm(UPPER_VIADUCT, DEEP_UNDERGROUND))
        assertEquals(350, Spec.verticalClearanceCm(SEA_BRIDGE, STANDARD_VIADUCT))
        assertEquals(650, Spec.verticalClearanceCm(LOW_VIADUCT, STREET_TRAM))
        assertEquals(1_100, Spec.verticalClearanceCm(AT_GRADE, SHALLOW_UNDERGROUND))
        for (tier in ExpansionTrackElevationTier.entries) {
            assertEquals(tier.rawValue, 0, tier.elevationCm % 50)
        }

        // Strict integer check: fractional centimetres are rejected.
        val fractional = obj(StyleJson.parse("""{"elevationCm": 950.5}"""))["elevationCm"]
        assertThrows(IllegalArgumentException::class.java) { wholeInt(fractional) }
        val integer = obj(StyleJson.parse("""{"elevationCm": 950}"""))["elevationCm"]
        assertEquals(950, wholeInt(integer))

        // Value equality round trip across all five tables.
        assertEquals(Spec.segments, Spec.segments.map { it.copy() })
        assertEquals(Spec.crossings, Spec.crossings.map { it.copy() })
        assertEquals(Spec.portalAnchors, Spec.portalAnchors.map { it.copy() })
        assertEquals(Spec.externalLines, Spec.externalLines.map { it.copy() })
        assertEquals(Spec.pendingItems, Spec.pendingItems.map { it.copy() })
    }

    // Cross-platform zero-drift checks against Swift sources

    private fun swift(path: String): String =
        StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private fun body(source: String, kind: String, name: String): String {
        val regex = Regex("""^$kind $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return regex.findAll(source).single().groupValues[1]
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) {
            hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        }
        return hash.toString(16)
    }

    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift(swiftTestsPath))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(9, swiftTests.size)
        val here = javaClass.declaredMethods
            .filter { it.isAnnotationPresent(Test::class.java) }
            .map { it.name }
            .toSet()
        assertEquals(emptySet<String>(), swiftTests - here)
    }

    @Test
    fun swiftEnumsAndStructsMatch() {
        val spec = swift(specPath)
        val kotlinEnums = mapOf(
            "ExpansionTrackElevationTier" to ExpansionTrackElevationTier.entries.map { it.rawValue },
            "TractionClearanceClass" to Clearance.entries.map { it.rawValue },
            "TrackSurveyStatus" to SurveyStatus.entries.map { it.rawValue },
            "TrackElevationPendingScope" to PendingScope.entries.map { it.rawValue },
        )
        val swiftStringEnums = Regex("""(?m)^enum (\w+): String""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(swiftStringEnums, kotlinEnums.keys.toList())
        for ((name, values) in kotlinEnums) {
            val cases = Regex("""(?m)^ {4}case (\w+)$""").findAll(body(spec, "enum", name)).map { it.groupValues[1] }.toList()
            assertEquals(name, cases, values)
        }

        // Check elevationCm, isEnclosed and minimumClearanceCm against Swift.
        val tierBody = body(spec, "enum", "ExpansionTrackElevationTier")
        val swiftElevations = Regex("""case \.(\w+): (-?[\d_]+)""")
            .findAll(tierBody)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toInt() }
        assertEquals(
            swiftElevations,
            ExpansionTrackElevationTier.entries.associate { it.rawValue to it.elevationCm },
        )
        val enclosedCases = Regex("""case ([^:]+): true""")
            .find(tierBody)!!.groupValues[1]
            .let { Regex("""\.(\w+)""").findAll(it).map { m -> m.groupValues[1] }.toSet() }
        assertEquals(
            enclosedCases,
            ExpansionTrackElevationTier.entries.filter { it.isEnclosed }.map { it.rawValue }.toSet(),
        )

        val clearanceBody = body(spec, "enum", "TractionClearanceClass")
        val swiftClearances = Regex("""case \.(\w+): ([\d_]+)""")
            .findAll(clearanceBody)
            .associate { it.groupValues[1] to it.groupValues[2].replace("_", "").toInt() }
        assertEquals(
            swiftClearances,
            Clearance.entries.associate { it.rawValue to it.minimumClearanceCm },
        )

        // Problem cases count and names.
        val swiftProblems = Regex("""(?m)^ {4}case (\w+)""")
            .findAll(body(spec, "enum", "JapanExpansionTrackLevelProblem"))
            .map { it.groupValues[1] }
            .toList()
        val kotlinProblems = Problem::class.java.declaredClasses
            .filter { !it.isSynthetic && Problem::class.java.isAssignableFrom(it) }
            .map { it.simpleName.replaceFirstChar(Char::lowercase) }
            .toSet()
        assertEquals(21, swiftProblems.size)
        assertEquals(swiftProblems.toSet(), kotlinProblems)

        // Struct stored fields in exact order.
        val structTypes = listOf(
            TrackElevationSegment::class.java,
            TrackLineReference::class.java,
            GradeSeparatedLevel::class.java,
            GradeSeparatedCrossing::class.java,
            PortalElevationAnchor::class.java,
            ExternalTrackLine::class.java,
            TrackElevationPending::class.java,
            JapanExpansionTrackLevelChecker::class.java,
        )
        val swiftStructs = Regex("""(?m)^struct (\w+)""").findAll(spec).map { it.groupValues[1] }.toList()
        assertEquals(swiftStructs, structTypes.map { it.simpleName })
        for (type in structTypes) {
            val swiftFields = Regex("""(?m)^ {4}(?:let|var) (\w+)(?:: [^{\n]+| = .+)$""")
                .findAll(body(spec, "struct", type.simpleName))
                .map { it.groupValues[1] }
                .toList()
            val kotlinFields = type.declaredFields
                .filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name }
            assertEquals(type.simpleName, swiftFields, kotlinFields)
        }
    }

    @Test
    fun swiftConstantsAndTablesMatchRowByRow() {
        val spec = swift(specPath)
        val swiftRequiredPortals = Regex("""static let requiredPortals = \[([^\]]+)]""")
            .find(spec)!!.groupValues[1]
            .let { Regex(""""([^"]+)"""").findAll(it).map { m -> m.groupValues[1] }.toList() }
        assertEquals(swiftRequiredPortals, Spec.REQUIRED_PORTALS)
        val swiftMinCrossings = Regex("""static let minimumCrossings = (\d+)""").find(spec)!!.groupValues[1].toInt()
        assertEquals(swiftMinCrossings, Spec.MINIMUM_CROSSINGS)

        val regionsByCase = parseSwiftRegionCases(swift(portalSwiftPath))
        fun swiftRegion(caseName: String) = region(regionsByCase.getValue(caseName))

        val swiftExternal = Regex("""external\("([^"]+)", \.(\w+), provisional: (true|false)\)""")
            .findAll(spec)
            .map { ExternalTrackLine(it.groupValues[1], traction(it.groupValues[2]), it.groupValues[3] == "true") }
            .toList()
        assertEquals(swiftExternal, Spec.externalLines)

        val swiftSegments = Regex(
            """seg\("([^"]+)", \.(\w+), "([^"]+)", "([^"]+)", "([^"]+)", \.(\w+), \.(\w+)(?:, branch: (true|false))?(?:, decks: \[([^\]]*)])?\),""",
        ).findAll(spec).map { m ->
            TrackElevationSegment(
                id = m.groupValues[1],
                region = swiftRegion(m.groupValues[2]),
                lineID = m.groupValues[3],
                from = m.groupValues[4],
                to = m.groupValues[5],
                branch = m.groupValues[8] == "true",
                tier = tier(m.groupValues[6]),
                deckTiers = Regex("""\.(\w+)""").findAll(m.groupValues[9]).map { tier(it.groupValues[1]) }.toList(),
                surveyStatus = status(m.groupValues[7]),
            )
        }.toList()
        assertEquals(swiftSegments, Spec.segments)

        val swiftCrossings = Regex(
            """crossing\("([^"]+)", \.(\w+), \.(\w+), \[\n(.*?)\n {8}]\),""",
            RegexOption.DOT_MATCHES_ALL,
        ).findAll(spec).map { m ->
            val levels = Regex("""level\(\.(\w+), \[(.*?)]\),""").findAll(m.groupValues[4]).map { lm ->
                val refs = Regex("""ref\("([^"]+)", "([^"]+)", \.(\w+)(?:, track: "(\w+)")?\)""")
                    .findAll(lm.groupValues[2])
                    .map { rm ->
                        TrackLineReference(
                            lineID = rm.groupValues[1],
                            station = rm.groupValues[2],
                            track = rm.groupValues[4].ifEmpty { "both" },
                            traction = traction(rm.groupValues[3]),
                        )
                    }.toList()
                GradeSeparatedLevel(tier = tier(lm.groupValues[1]), lines = refs)
            }.toList()
            GradeSeparatedCrossing(
                id = m.groupValues[1],
                region = swiftRegion(m.groupValues[2]),
                surveyStatus = status(m.groupValues[3]),
                levels = levels,
            )
        }.toList()
        assertEquals(swiftCrossings, Spec.crossings)

        val swiftAnchors = Regex(
            """anchor\("([^"]+)", \.(\w+), \.(\w+), "([^"]+)", "([^"]+)", tunnel: (nil|"[^"]+"), \.(\w+), \.(\w+), \.(\w+)\),""",
        ).findAll(spec).map { m ->
            PortalElevationAnchor(
                portalID = m.groupValues[1],
                fromRegion = swiftRegion(m.groupValues[2]),
                toRegion = swiftRegion(m.groupValues[3]),
                systemID = m.groupValues[4],
                lineID = m.groupValues[5],
                tunnelSectionID = m.groupValues[6].takeIf { it != "nil" }?.trim('"'),
                fromSideTier = tier(m.groupValues[7]),
                toSideTier = tier(m.groupValues[8]),
                surveyStatus = status(m.groupValues[9]),
            )
        }.toList()
        assertEquals(swiftAnchors, Spec.portalAnchors)

        val swiftPending = Regex("""pending\("([^"]+)", \.(\w+)\),""")
            .findAll(spec)
            .map { TrackElevationPending(it.groupValues[1], scope(it.groupValues[2])) }
            .toList()
        assertEquals(swiftPending, Spec.pendingItems)
    }

    @Test
    fun wiringSpecsAndPortalCatalogMatchSwiftSources() {
        val portalSwift = swift(portalSwiftPath)
        val regionsByCase = parseSwiftRegionCases(portalSwift)
        assertEquals(regionsByCase.values.toList(), Map3DCorridorRegion.entries.map { it.rawValue })

        // BorderPortalCatalog.japan
        val portalBody = portalSwift.substringAfter("public enum BorderPortalCatalog")
        val swiftPortals = Regex(
            """portal\("([^"]+)", \.(\w+), \.(\w+), [\d_]+, [\d_]+, heading: \d+,\s*\[([^\]]*)], tunnel: (nil|"[^"]+"), kmh: \d+\)""",
        ).findAll(portalBody).map { m ->
            ExpansionBorderPortalRef(
                id = m.groupValues[1],
                fromRegion = region(regionsByCase.getValue(m.groupValues[2])),
                toRegion = region(regionsByCase.getValue(m.groupValues[3])),
                systemIDs = Regex(""""([^"]+)"""").findAll(m.groupValues[4]).map { it.groupValues[1] }.toList(),
                tunnelSectionID = m.groupValues[5].takeIf { it != "nil" }?.trim('"'),
            )
        }.toList()
        assertEquals(swiftPortals, Spec.japanBorderPortals)

        // NagoyaWave1WiringSpec.lines
        val nagoyaSwift = swift(nagoyaSwiftPath)
        val nagoyaExpectedRows = Regex("""static let expectedRows = (\d+)""").find(nagoyaSwift)!!.groupValues[1].toInt()
        assertEquals(nagoyaExpectedRows, Spec.NAGOYA_EXPECTED_ROWS)
        val swiftNagoya = nagoyaSwift.split("\n    static let ")
            .filter { Regex("""^\w+ = NagoyaWave1Line\(""").containsMatchIn(it) }
            .map { block ->
                val id = Regex("""id: "([^"]+)"""").find(block)!!.groupValues[1]
                val tractionRaw = Regex("""traction: \.(\w+)""").find(block)!!.groupValues[1]
                val codes = Regex("""\.init\("([A-Za-z]{1,2}\d{2})",""")
                    .findAll(block.substringAfter("stations: ["))
                    .map { it.groupValues[1] }
                    .toList()
                ExpansionWiringLineSpec(
                    id = id,
                    region = Map3DCorridorRegion.JP_NAGOYA,
                    main = codes,
                    traction = if (tractionRaw.endsWith("ThirdRail")) Clearance.THIRD_RAIL else Clearance.OVERHEAD,
                )
            }
        assertEquals(swiftNagoya, Spec.nagoyaWiringLines)

        // TokyoWave12WiringSpec.lines
        val tokyoSwift = swift(tokyoSwiftPath)
        val tokyoExpectedRows = Regex("""static let expectedRows = (\d+)""").find(tokyoSwift)!!.groupValues[1].toInt()
        assertEquals(tokyoExpectedRows, Spec.TOKYO_EXPECTED_ROWS)
        val tractionTable = Regex("""static let lines: \[String: TokyoWave12TractionClass] = \[(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL)
            .find(tokyoSwift)!!.groupValues[1]
        val tokyoTractions = Regex(""""([^"]+)": \.(\w+)""").findAll(tractionTable)
            .associate { it.groupValues[1] to it.groupValues[2] }
        val swiftTokyo = tokyoSwift.split("\n    static let ")
            .filter { Regex("""^\w+ = TokyoWave12Line\(""").containsMatchIn(it) }
            .map { block ->
                val id = Regex("""id: "([^"]+)"""").find(block)!!.groupValues[1]
                val stationsPart = block.substringAfter("stations: [")
                val cut = stationsPart.indexOf("branch: [")
                val mainPart = if (cut < 0) stationsPart else stationsPart.substring(0, cut)
                val branchPart = if (cut < 0) "" else stationsPart.substring(cut)
                val codeRegex = Regex("""\.init\("([A-Za-z]{1,2}\d{2})",""")
                val extra = Regex("""(?:joins|branchJoins): "([^"]+)"""").findAll(block).map { it.groupValues[1] }.toList()
                val cls = tokyoTractions[id]
                val clearance = when {
                    cls == null -> null
                    cls.startsWith("standardThirdRail") -> Clearance.THIRD_RAIL
                    else -> Clearance.OVERHEAD
                }
                ExpansionWiringLineSpec(
                    id = id,
                    region = Map3DCorridorRegion.JP_TOKYO,
                    main = codeRegex.findAll(mainPart).map { it.groupValues[1] }.toList(),
                    branch = codeRegex.findAll(branchPart).map { it.groupValues[1] }.toList(),
                    extra = extra,
                    traction = clearance,
                )
            }
        assertEquals(swiftTokyo, Spec.tokyoWiringLines)
    }

    @Test
    fun swiftSourceHashLockMatches() {
        val compact = swift(specPath).replace(Regex("\\s+"), "")
        assertEquals(
            "JapanExpansionTrackLevelSpec.swift changed: port changes to Kotlin, then update this lock",
            "9463dc02230e3119",
            fnv1a64(compact),
        )
    }

    private fun parseSwiftRegionCases(portalSwift: String): Map<String, String> {
        val enumBody = Regex("""public enum RegionID: String[^{]*\{(.*?)\n\}""", RegexOption.DOT_MATCHES_ALL)
            .find(portalSwift)!!.groupValues[1]
        val result = LinkedHashMap<String, String>()
        for (m in Regex("""(?m)^\s*case (\w+)(?: = "([^"]+)")?\s*$""").findAll(enumBody)) {
            val caseName = m.groupValues[1]
            result[caseName] = m.groupValues[2].ifEmpty { caseName }
        }
        return result
    }
}
