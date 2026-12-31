package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.ShinkansenCorridorOperator.JR_CENTRAL_TOKAIDO
import io.github.a91453.railwaygame.ShinkansenCorridorOperator.JR_WEST_SANYO
import io.github.a91453.railwaygame.ShinkansenStationTopology.MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_ISLAND_FOUR_TRACK_ALL_STOP
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP
import io.github.a91453.railwaygame.ShinkansenStationTopology.TWO_SIDE_TWO_PASS_THROUGH
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.abs
import kotlin.math.round
import io.github.a91453.railwaygame.Map3DShinkansenStationGeometryBuilder as Builder
import io.github.a91453.railwaygame.Map3DShinkansenStationTemplateSpec as Spec
import io.github.a91453.railwaygame.ShinkansenStationDimensions as Dimensions
import io.github.a91453.railwaygame.ShinkansenStationTemplateEntry as Entry

/**
 * Decision 2078: the Android copy of iOS's decision 1482. First iOS's own cases
 * (`Tests/GamePresentationStandaloneTests/Map3DShinkansenStationTemplateTests.swift`)
 * with the same numbers, then Android's: the Swift files read as text and held to
 * the Kotlin tables, every box of the 23 stations bit for bit as Swift builds it,
 * and checksums of what the Swift code answers to 120,000 random questions.
 */
class Map3DShinkansenStationTemplateEngineTest {
    private val tokaidoIDs = listOf(
        "tokaido-odawara", "tokaido-atami", "tokaido-mishima", "tokaido-shin-fuji", "tokaido-shizuoka",
        "tokaido-kakegawa", "tokaido-hamamatsu", "tokaido-toyohashi", "tokaido-mikawa-anjo",
        "tokaido-gifu-hashima", "tokaido-maibara",
    )
    private val sanyoIDs = listOf(
        "sanyo-shin-kobe", "sanyo-nishi-akashi", "sanyo-himeji", "sanyo-aioi", "sanyo-okayama",
        "sanyo-shin-kurashiki", "sanyo-fukuyama", "sanyo-shin-onomichi", "sanyo-mihara",
        "sanyo-higashi-hiroshima", "sanyo-hiroshima", "sanyo-shin-iwakuni",
    )

    private fun template(id: String): Entry = checkNotNull(Spec.entry(id)) { "no template $id" }

    private val none = emptyList<String>()

    private fun near(entry: Entry) = Builder.build(entry, ShinkansenLOD.NEAR)

    private fun far(entry: Entry) = Builder.build(entry, ShinkansenLOD.FAR)

    // The catalogue

    @Test
    fun theCatalogueHasTwentyThreeUniqueStationsInOrder() {
        assertEquals(23, Spec.ALL.size)
        assertEquals(23, Spec.ALL.map { it.id }.toSet().size)
        assertEquals(tokaidoIDs, Spec.entries(on = JR_CENTRAL_TOKAIDO).map { it.id })
        assertEquals(sanyoIDs, Spec.entries(on = JR_WEST_SANYO).map { it.id })
        assertEquals((1..11).toList(), Spec.entries(on = JR_CENTRAL_TOKAIDO).map { it.sequence })
        assertEquals((1..12).toList(), Spec.entries(on = JR_WEST_SANYO).map { it.sequence })
        for (entry in Spec.ALL) {
            val prefix = if (entry.corridorOperator == JR_CENTRAL_TOKAIDO) "tokaido-" else "sanyo-"
            assertTrue(entry.id, entry.id.startsWith(prefix))
            assertFalse(entry.id, entry.zhName.isEmpty() || entry.jaName.isEmpty() || entry.enName.isEmpty() || entry.landmarkTag.isEmpty())
            assertEquals(entry.id, 410.0, entry.platformLengthMeters, 0.0)
            assertTrue(entry.id, entry.platformLengthMeters > Dimensions.SIXTEEN_CAR_TRAIN_LENGTH)
            assertTrue(entry.id, entry.viaductHeightMeters in Dimensions.VIADUCT_DECK_HEIGHT_RANGE)
            assertEquals(entry.id, none, entry.problems())
        }
        assertEquals(none, Spec.problems())
        assertNull(Spec.entry("tokaido-nagoya"))
    }

    @Test
    fun theTopologiesAreAssignedAsSpecified() {
        fun ids(topology: ShinkansenStationTopology) = Spec.entries(with = topology).map { it.id }.toSet()
        assertEquals(setOf("tokaido-atami", "sanyo-shin-kobe"), ids(TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP))
        assertEquals(setOf("sanyo-himeji", "sanyo-shin-iwakuni"), ids(MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH))
        assertEquals(setOf("sanyo-okayama", "sanyo-hiroshima"), ids(TWO_ISLAND_FOUR_TRACK_ALL_STOP))
        assertEquals(17, ids(TWO_SIDE_TWO_PASS_THROUGH).size)
        assertEquals(10, Spec.entries(on = JR_CENTRAL_TOKAIDO).count { it.topology == TWO_SIDE_TWO_PASS_THROUGH })
        assertEquals(7, Spec.entries(on = JR_WEST_SANYO).count { it.topology == TWO_SIDE_TWO_PASS_THROUGH })
        assertEquals(
            listOf("tokaido-mishima"),
            Spec.ALL.filter { it.topologyVariant == ShinkansenTopologyVariant.THREE_TRACK_REFUGE_VARIANT }.map { it.id },
        )
    }

    @Test
    fun aBrokenCatalogueIsReported() {
        assertTrue("a repeated id", Spec.problems(of = Spec.ALL + template("tokaido-odawara")).isNotEmpty())
        assertTrue("a missing San'yō station", Spec.problems(of = Spec.ALL.dropLast(1)).isNotEmpty())
        val dimensions = Dimensions(pierSpacing = 35.0, structureGaugeHalfWidth = 1.80, soundBarrierHeight = 3.0, trackGauge = 1.067)
        assertEquals(4, dimensions.problems().size)
        assertEquals(none, Dimensions().problems())
    }

    // Budgets

    @Test
    fun everyStationIsWithinTheNearAndFarTriangleBudgets() {
        assertEquals(4_500, Builder.NEAR_TRIANGLE_BUDGET)
        assertEquals(650, Builder.FAR_TRIANGLE_BUDGET)
        for (entry in Spec.ALL) {
            val near = near(entry).summary
            val far = far(entry).summary
            assertTrue(entry.id, near.triangleCount <= 4_500)
            assertTrue(entry.id, far.triangleCount <= 650)
            assertTrue("${entry.id}: far must be under 25 % of near", far.triangleCount * 4 < near.triangleCount)
            assertEquals(entry.id, near.boxCount * 12, near.triangleCount)
            assertEquals(entry.id, near.boxCount * 24, near.vertexCount)
            assertEquals(entry.id, near.boxCount, near.partCounts.sumOf { it.count })
        }
    }

    @Test
    fun theFarVersionDropsTheDetail() {
        for (entry in Spec.ALL) {
            val far = far(entry)
            for (tag in listOf(
                ShinkansenPartTag.PLATFORM_FENCE, ShinkansenPartTag.CATENARY_MAST, ShinkansenPartTag.CATENARY_BEAM,
                ShinkansenPartTag.CONTACT_WIRE, ShinkansenPartTag.RAIL, ShinkansenPartTag.TRACK_SLAB, ShinkansenPartTag.WARNING_STRIP,
                ShinkansenPartTag.CANOPY_COLUMN, ShinkansenPartTag.CANOPY_LIGHT, ShinkansenPartTag.NAME_BOARD,
                ShinkansenPartTag.CONCOURSE_WINDOW, ShinkansenPartTag.TICKET_GATE, ShinkansenPartTag.TUNNEL_PORTAL_PILLAR,
                ShinkansenPartTag.TUNNEL_PORTAL_LINTEL,
            )) {
                assertEquals("${entry.id} far $tag", 0, far.summary.count(of = tag))
            }
            for (tag in listOf(
                ShinkansenPartTag.VIADUCT_DECK, ShinkansenPartTag.SOUND_BARRIER, ShinkansenPartTag.CANOPY_ROOF, ShinkansenPartTag.CONCOURSE,
            )) {
                assertTrue("${entry.id} far $tag", far.summary.count(of = tag) > 0)
            }
            assertEquals(entry.id, 2, far.summary.count(of = ShinkansenPartTag.SOUND_BARRIER))
            assertTrue(entry.id, far.primitives.all { it.lod == ShinkansenLOD.FAR })
            assertEquals(entry.id, 0, far.summary.nightEmissiveCount)
        }
        val near = near(template("sanyo-okayama"))
        assertTrue(near.primitives.all { it.lod == ShinkansenLOD.NEAR })
        assertEquals("four platform edges, a panel a car", 4 * 16, near.summary.count(of = ShinkansenPartTag.PLATFORM_FENCE))
    }

    // Tracks and clearances

    @Test
    fun theTopologiesTrackAndThroughTrackCounts() {
        /** Tracks, through tracks, platforms. */
        val expected = mapOf(
            TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP to Triple(2, 0, 2),
            TWO_SIDE_TWO_PASS_THROUGH to Triple(4, 2, 2),
            MIXED_ISLAND_SIDE_THREE_TRACK_TWO_PASS_THROUGH to Triple(5, 2, 2),
            TWO_ISLAND_FOUR_TRACK_ALL_STOP to Triple(4, 0, 2),
        )
        for (topology in ShinkansenStationTopology.entries) {
            val want = expected.getValue(topology)
            assertEquals("$topology", want, Triple(topology.trackCount, topology.passThroughTrackCount, topology.platformCount))
            val layout = ShinkansenTrackLayout.make(topology, Dimensions())
            assertEquals("$topology", want, Triple(layout.tracks.size, layout.passThroughTrackCount, layout.platforms.size))
            assertEquals("$topology", topology.islandPlatformCount, layout.platforms.count { it.kind == ShinkansenPlatformKind.ISLAND })
        }
        for (entry in Spec.ALL) {
            val summary = near(entry).summary
            assertEquals(entry.id, entry.topology.trackCount, summary.trackCenterYs.size)
            assertEquals(entry.id, entry.topology.passThroughTrackCount, summary.passThroughTrackCount)
            assertEquals(entry.id, entry.topology.trackCount, summary.count(of = ShinkansenPartTag.TRACK_SLAB))
            assertEquals(entry.id, 2 * entry.topology.trackCount, summary.count(of = ShinkansenPartTag.RAIL))
            assertEquals(entry.id, entry.topology.platformCount, summary.count(of = ShinkansenPartTag.PLATFORM_SLAB))
        }
    }

    @Test
    fun everyStoppingTrackMeetsItsPlatformEdgeAtTheStructureGauge() {
        for (entry in Spec.ALL) {
            val geometry = near(entry)
            val layout = geometry.layout
            assertTrue("${entry.id}: ${geometry.summary.clearanceProblems}", geometry.summary.clearanceOK)
            assertEquals(entry.id, entry.topology.stoppingTrackCount, geometry.summary.platformEdgeClearances.size)
            for (clearance in geometry.summary.platformEdgeClearances) {
                assertEquals(entry.id, entry.dimensions.structureGaugeHalfWidth, clearance, 1e-9)
                assertTrue(entry.id, clearance in Dimensions.STRUCTURE_GAUGE_HALF_WIDTH_RANGE)
            }
            for (track in layout.tracks) {
                for (platform in layout.platforms) {
                    assertTrue("${entry.id} track ${track.index}", platform.distance(toTrackAt = track.centerY) >= 1.70 - 1e-9)
                }
                if (track.role == ShinkansenTrackRole.PASS_THROUGH) {
                    assertTrue("${entry.id} through ${track.index}", layout.platforms.all { it.distance(toTrackAt = track.centerY) > 1.75 })
                }
            }
            val ys = layout.trackCenterYs
            assertEquals(entry.id, ys.sorted(), ys)
            for ((first, second) in ys.zipWithNext()) assertTrue(entry.id, second - first >= 4.30 - 1e-9)
            val through = layout.tracks.filter { it.role == ShinkansenTrackRole.PASS_THROUGH }.map { it.centerY }
            if (through.size == 2) assertEquals("${entry.id}: the through tracks are the main lines", 4.30, through[1] - through[0], 1e-9)
            assertEquals(1.435, entry.dimensions.trackGauge, 0.0)
        }
    }

    @Test
    fun aClearanceProblemIsReported() {
        val narrow = Dimensions(structureGaugeHalfWidth = 1.2)
        assertTrue(ShinkansenTrackLayout.make(TWO_SIDE_TWO_PASS_THROUGH, narrow).clearanceProblems(narrow).isNotEmpty())
        val tight = Dimensions(trackCenterSpacing = 3.8)
        assertTrue(ShinkansenTrackLayout.make(TWO_ISLAND_FOUR_TRACK_ALL_STOP, tight).clearanceProblems(tight).isNotEmpty())
    }

    // Tunnel portals and the large stations

    @Test
    fun atamiAndShinKobeHavePortalsAtBothEndsClearOfThePlatforms() {
        for (id in listOf("tokaido-atami", "sanyo-shin-kobe")) {
            val entry = template(id)
            assertEquals(id, ShinkansenTunnelPortalArrangement.BOTH_ENDS, entry.tunnelPortals)
            for (lod in ShinkansenLOD.entries) {
                val geometry = Builder.build(entry, lod)
                val portals = geometry.primitives.filter { it.partTag.isTunnelPortal }
                assertTrue("$id $lod: east portal", portals.any { it.centerX > 0 })
                assertTrue("$id $lod: west portal", portals.any { it.centerX < 0 })
                val halfPlatform = entry.platformLengthMeters / 2
                for (portal in portals) {
                    assertTrue(id, minOf(abs(portal.minX), abs(portal.maxX)) > halfPlatform)
                    for (other in geometry.primitives) {
                        if (other.partTag != ShinkansenPartTag.PLATFORM_SLAB && other.partTag != ShinkansenPartTag.CANOPY_ROOF) continue
                        assertFalse("$id: a portal reaches the ${other.partTag}", portal.intersects(other))
                    }
                }
                assertEquals(id, halfPlatform + entry.dimensions.portalOffset, geometry.frame.portalCenterX, 1e-9)
            }
            val near = near(entry).summary
            assertEquals(id, 4, near.count(of = ShinkansenPartTag.TUNNEL_PORTAL_PILLAR))
            assertEquals(id, 2, near.count(of = ShinkansenPartTag.TUNNEL_PORTAL_LINTEL))
            assertEquals(id, 2, near.count(of = ShinkansenPartTag.TUNNEL_HILLSIDE))
        }
        for (entry in Spec.ALL.filter { it.topology != TWO_SIDE_TUNNEL_BRACKETED_ALL_STOP }) {
            assertFalse(entry.id, entry.tunnelPortals.hasPortals)
            val geometry = near(entry)
            assertFalse(entry.id, geometry.primitives.any { it.partTag.isTunnelPortal })
            assertEquals(entry.id, 0.0, geometry.frame.portalCenterX, 0.0)
        }
    }

    @Test
    fun miharaIsPendingAndOkayamaAndHiroshimaStopEveryTrain() {
        assertEquals(listOf("sanyo-mihara"), Spec.ALL.filter { it.passingTrackVerificationPending }.map { it.id })
        assertEquals(TWO_SIDE_TWO_PASS_THROUGH, template("sanyo-mihara").topology)
        for (id in listOf("sanyo-okayama", "sanyo-hiroshima")) {
            val entry = template(id)
            assertTrue(id, entry.isLargeReferencePrototype)
            val layout = near(entry).layout
            assertEquals(id, 4, layout.tracks.size)
            assertEquals(id, 0, layout.passThroughTrackCount)
            assertTrue(id, layout.tracks.all { it.role == ShinkansenTrackRole.STOPPING })
            assertTrue(id, layout.platforms.all { it.kind == ShinkansenPlatformKind.ISLAND && it.servedTrackIndices.size == 2 })
        }
        val hiroshima = template("sanyo-hiroshima")
        assertTrue(hiroshima.elevatedTramLinkReserved)
        assertTrue("minamoa" in hiroshima.landmarkTag)
        assertEquals(listOf("sanyo-hiroshima"), Spec.ALL.filter { it.elevatedTramLinkReserved }.map { it.id })
        assertEquals("fukuyama-castle", template("sanyo-fukuyama").landmarkTag)
        assertEquals("atami-onsen-hillside", template("tokaido-atami").landmarkTag)
        assertTrue("rokko" in template("sanyo-shin-kobe").landmarkTag)
    }

    // Structure

    @Test
    fun piersAndPortalFramesAreSpacedAndClearOfTheConcourse() {
        for (entry in Spec.ALL) {
            val geometry = near(entry)
            val spacing = entry.dimensions.pierSpacing
            val piers = Builder.pierPositions(entry, geometry.frame)
            assertTrue(entry.id, piers.isNotEmpty())
            for (x in piers) {
                assertEquals(entry.id, round(x / spacing), x / spacing, 1e-9)
                assertTrue(entry.id, abs(x) + Builder.PIER_THICKNESS / 2 <= geometry.frame.deckHalfLength)
            }
            val concourse = geometry.boxes(tagged = ShinkansenPartTag.CONCOURSE)
            assertEquals(entry.id, 1, concourse.size)
            for (pier in geometry.boxes(tagged = ShinkansenPartTag.VIADUCT_PIER)) {
                assertFalse(entry.id, concourse.any { it.intersects(pier) })
                assertTrue(entry.id, abs(pier.centerX) - Builder.PIER_THICKNESS / 2 >= entry.dimensions.concourseLength / 2 + 1 - 1e-9)
            }
            val masts = Builder.catenaryPortalPositions(entry, geometry.frame)
            for ((first, second) in masts.zipWithNext()) {
                assertEquals(entry.id, entry.dimensions.catenaryPortalSpacing, second - first, 1e-9)
            }
            assertEquals(entry.id, 2 * masts.size, geometry.summary.count(of = ShinkansenPartTag.CATENARY_MAST))
            assertEquals(entry.id, masts.size, geometry.summary.count(of = ShinkansenPartTag.CATENARY_BEAM))
            for (wire in geometry.boxes(tagged = ShinkansenPartTag.CONTACT_WIRE)) {
                assertEquals(entry.id, 5.0, wire.centerZ - geometry.frame.railTopZ, 1e-9)
            }
            assertEquals(entry.id, 1.25, geometry.frame.platformTopZ - geometry.frame.railTopZ, 1e-9)
            assertEquals(entry.id, entry.viaductHeightMeters, geometry.frame.deckTopZ, 0.0)
            for (barrier in geometry.boxes(tagged = ShinkansenPartTag.SOUND_BARRIER)) {
                assertTrue(entry.id, barrier.sizeZ in Dimensions.SOUND_BARRIER_HEIGHT_RANGE)
            }
            assertTrue(entry.id, geometry.frame.concourseTopZ < geometry.frame.girderBottomZ)
            assertEquals(entry.id, none, Builder.problems(geometry, entry))
            assertEquals(entry.id, none, Builder.problems(far(entry), entry))
        }
    }

    // Z-fighting

    @Test
    fun noStationHasCoplanarOverlaps() {
        for (entry in Spec.ALL) for (lod in ShinkansenLOD.entries) {
            assertEquals("${entry.id} $lod", emptyList<ShinkansenCoplanarConflict>(), Builder.build(entry, lod).validateNoCoplanarOverlap())
        }
    }

    private fun box(z0: Double, z1: Double, x: Double = 0.0, size: Double = 10.0) = ShinkansenBoxPrimitive(
        ShinkansenPartTag.PLATFORM_SLAB, x, 0.0, (z0 + z1) / 2, size, size * 0.4, z1 - z0, 0xFFDCD6C8u, false, ShinkansenLOD.NEAR,
    )

    @Test
    fun theCoplanarCheckCatchesFlickeringFaces() {
        // Two tops 0.005 m apart, overlapping: flicker (their sides are 0.4 m and more apart).
        assertEquals(1, Builder.validateNoCoplanarOverlap(listOf(box(0.0, 1.0), box(0.5, 1.005, size = 8.0))).size)
        // A strip lifted 0.02 m: fine.
        assertEquals(0, Builder.validateNoCoplanarOverlap(listOf(box(0.0, 1.0), box(1.0, 1.02))).size)
        // Side by side, touching along an edge: fine.
        assertEquals(0, Builder.validateNoCoplanarOverlap(listOf(box(0.0, 1.0), box(0.0, 1.0, x = 10.0))).size)
        // The same box twice: every face.
        assertEquals(6, Builder.validateNoCoplanarOverlap(listOf(box(0.0, 1.0), box(0.0, 1.0))).size)
    }

    @Test
    fun warningStripsAreLiftedOffThePlatform() {
        for (entry in Spec.ALL) {
            val geometry = near(entry)
            val strips = geometry.boxes(tagged = ShinkansenPartTag.WARNING_STRIP)
            assertEquals(entry.id, geometry.layout.platforms.sumOf { it.servedTrackIndices.size }, strips.size)
            for (strip in strips) {
                assertEquals(entry.id, geometry.frame.platformTopZ, strip.minZ, 1e-9)
                assertTrue(entry.id, strip.maxZ - geometry.frame.platformTopZ >= 0.02 - 1e-9)
                assertEquals(entry.id, 0xFFF2C94Cu, strip.colorHex)
            }
        }
    }

    // Night, colours

    @Test
    fun nightLightsAreThere() {
        val lights = setOf(ShinkansenPartTag.CANOPY_LIGHT, ShinkansenPartTag.CONCOURSE_WINDOW)
        for (entry in Spec.ALL) {
            val geometry = near(entry)
            val lit = geometry.primitives.filter { it.emissiveNight }
            assertTrue(entry.id, geometry.summary.nightEmissiveCount > 0)
            assertEquals(entry.id, geometry.summary.nightEmissiveCount, lit.size)
            assertEquals(entry.id, lights, lit.map { it.partTag }.toSet())
        }
    }

    @Test
    fun theCorridorsColours() {
        assertEquals(0xFFFF7F00u, JR_CENTRAL_TOKAIDO.livery.corridorBand)
        assertEquals(0xFF0072BCu, JR_WEST_SANYO.livery.corridorBand)
        assertEquals(0x0072BCu, ShinkansenStationLiveryPalette.rgb(0xFF0072BCu))
        for (palette in listOf(ShinkansenStationLiveryPalette.JR_CENTRAL, ShinkansenStationLiveryPalette.JR_WEST)) {
            assertTrue(palette.allColors.all { it shr 24 == 0xFFu })
            assertEquals(18, palette.allColors.size)
        }
        for (entry in Spec.ALL) {
            val geometry = near(entry)
            val band = entry.livery.corridorBand
            assertTrue(entry.id, geometry.boxes(tagged = ShinkansenPartTag.NAME_BOARD_BAND).all { it.colorHex == band })
            assertTrue(entry.id, geometry.boxes(tagged = ShinkansenPartTag.CONCOURSE_BAND).all { it.colorHex == band })
            assertEquals(entry.id, 2 * entry.topology.platformCount, geometry.summary.count(of = ShinkansenPartTag.NAME_BOARD))
        }
    }

    // Determinism

    @Test
    fun theBuilderIsDeterministic() {
        for (entry in Spec.ALL) for (lod in ShinkansenLOD.entries) {
            val first = Builder.build(entry, lod)
            val second = Builder.build(entry, lod)
            assertEquals("${entry.id} $lod", first, second)
            assertEquals("${entry.id} $lod", digest(first, entry), digest(second, entry))
        }
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. Neither file has `//` in a string. */
    private fun swift(path: String): String = StringsAndWiringTestSources.repositoryFile(path).readText().replace(Regex("//.*"), "")

    private val spec = swift("Sources/GamePresentation/Map3DShinkansenStationTemplateSpec.swift")
    private val builder = swift("Sources/GamePresentation/Map3DShinkansenStationGeometryBuilder.swift")

    /** `sixteenCarPlatformLength` is `SIXTEEN_CAR_PLATFORM_LENGTH`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** What stands between `struct Name…{` (or `enum`) and its closing brace at the line's start. */
    private fun body(name: String): String {
        val declaration = Regex("""^(?:enum|struct) $name\b[^{]*\{\n(.*?)^\}""", setOf(RegexOption.DOT_MATCHES_ALL, RegexOption.MULTILINE))
        return declaration.findAll(spec + "\n" + builder).single().groupValues[1]
    }

    /** iOS's tests, each here under its own name but the one of `Codable`, which Android does not have. */
    @Test
    fun everySwiftTestIsHere() {
        val swiftTests = Regex("""func test(\w+)\(\)""")
            .findAll(swift("Tests/GamePresentationStandaloneTests/Map3DShinkansenStationTemplateTests.swift"))
            .map { it.groupValues[1].replaceFirstChar(Char::lowercase) }.toSet()
        assertEquals(18, swiftTests.size)
        val here = javaClass.declaredMethods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }.toSet()
        assertEquals(setOf("theCatalogueAndAGeometryRoundTripThroughCodable"), swiftTests - here)
    }

    /** Every constant of the four types that have any: the same names, no more and no fewer, and the same values. */
    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val holders = mapOf(
            "ShinkansenStationDimensions" to Dimensions::class.java,
            "Map3DShinkansenStationGeometryBuilder" to Builder::class.java,
            "ShinkansenBoxPrimitive" to ShinkansenBoxPrimitive::class.java,
        )
        for ((name, holder) in holders) {
            val body = body(name)
            val constants = Regex("""static let (\w+)(?:: [\w<>]+)? = (.+)""").findAll(body)
                .associate { it.groupValues[1] to it.groupValues[2].trim().replace("_", "") }
            assertEquals("$name has a constant this test cannot read", Regex("""\bstatic (let|var)\b""").findAll(body).count(), constants.size)
            val fields = holder.declaredFields
                .filter { Modifier.isStatic(it.modifiers) && !it.isSynthetic && it.name !in setOf("INSTANCE", "Companion") && !it.name.startsWith("$") }
                .associateBy { it.name }
            assertEquals(name, constants.keys.map(::kotlinName).toSet(), fields.keys)
            for ((constant, literal) in constants) {
                val value = when (val value = fields.getValue(kotlinName(constant)).apply { isAccessible = true }.get(null)) {
                    is ClosedFloatingPointRange<*> -> listOf(value.start, value.endInclusive)
                    else -> listOf(value)
                }
                val number = if (value.first() is Int) literal.split("...").map { it.toInt() } else literal.split("...").map { it.toDouble() }
                assertEquals("$name.$constant", number, value)
            }
        }
        assertEquals("two static lets in the catalogue", 2, Regex("""\bstatic (let|var)\b""").findAll(body("Map3DShinkansenStationTemplateSpec")).count())
        assertEquals(2, Regex("""\bstatic (let|var)\b""").findAll(body("ShinkansenStationLiveryPalette")).count())
        val counts = Spec.EXPECTED_COUNTS.entries.joinToString(", ") { ".${it.key.rawValue}: ${it.value}" }
        assertTrue(counts, "expectedCounts: [ShinkansenCorridorOperator: Int] = [$counts]" in spec)
    }

    /** The defaults of a station's 19 numbers, in Swift's order. */
    @Test
    fun everyDefaultDimensionIsSwifts() {
        val declared = Regex("""(?m)^ {4}var (\w+): Double = ([\d.]+)$""").findAll(body("ShinkansenStationDimensions"))
            .map { it.groupValues[1] to it.groupValues[2].toDouble() }.toList()
        assertEquals(19, declared.size)
        val dimensions = Dimensions()
        val here = Dimensions::class.java.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
            .map { it.name to it.apply { isAccessible = true }.get(dimensions) }
        assertEquals(declared, here)
        for (concourse in ShinkansenConcourseClass.entries) {
            assertEquals(Dimensions().copy(concourseLength = concourse.length, concourseDepth = concourse.depth), Dimensions.standard(concourse))
            val cases = Regex("""case \.${concourse.rawValue}: (\d+)""").findAll(body("ShinkansenConcourseClass")).map { it.groupValues[1].toDouble() }
            assertEquals(listOf(concourse.length, concourse.depth), cases.toList())
        }
    }

    /** Every row of the catalogue, written out as Swift and compared with the file. */
    @Test
    fun everySwiftRowIsTheSame() {
        val rows = Spec.ALL.map {
            val variant = if (it.topologyVariant == ShinkansenTopologyVariant.STANDARD) "" else "variant: .${it.topologyVariant.rawValue}, "
            val tram = if (it.elevatedTramLinkReserved) "tram: true, " else ""
            "row(\"${it.id}\", ${it.sequence}, \"${it.zhName}\", \"${it.jaName}\", \"${it.enName}\", .${it.corridorOperator.rawValue}, " +
                ".${it.topology.rawValue}, height: ${it.viaductHeightMeters}, canopy: .${it.canopyStyle.rawValue}, " +
                "portals: .${it.tunnelPortals.rawValue}, ${variant}pending: ${it.passingTrackVerificationPending}, $tram" +
                "concourse: .${it.concourseClass.rawValue}, landmark: \"${it.landmarkTag}\"),"
        }
        val table = Regex("""static let all: \[\w+] = \[\n(.*?)\n {4}]""", RegexOption.DOT_MATCHES_ALL).find(spec)
        assertNotNull(table)
        assertEquals(table!!.groupValues[1].lines().map { it.trim() }.filter { it.isNotEmpty() }.joinToString("\n"), rows.joinToString("\n"))
        for (entry in Spec.ALL) {
            assertEquals(entry.id, Dimensions.SIXTEEN_CAR_PLATFORM_LENGTH, entry.platformLengthMeters, 0.0)
            assertEquals(entry.id, Dimensions.standard(entry.concourseClass), entry.dimensions)
        }
    }

    @Test
    fun everySwiftColourIsTheSame() {
        for ((name, palette) in mapOf("jrCentral" to ShinkansenStationLiveryPalette.JR_CENTRAL, "jrWest" to ShinkansenStationLiveryPalette.JR_WEST)) {
            val block = spec.substringAfter("static let $name = ShinkansenStationLiveryPalette(").substringBefore("\n    )")
            val declared = Regex("""(\w+): 0x([0-9A-F]{8})""").findAll(block).map { it.groupValues[1] to it.groupValues[2].toUInt(16) }.toList()
            assertEquals(18, declared.size)
            assertEquals(name, declared.map { it.second }, palette.allColors)
            val here = ShinkansenStationLiveryPalette::class.java.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }
                .map { it.name to (it.apply { isAccessible = true }.get(palette) as Int).toUInt() }
            assertEquals(name, declared, here)
        }
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val kotlin = mapOf(
            "ShinkansenCorridorOperator" to ShinkansenCorridorOperator.entries.map { it.name to it.rawValue },
            "ShinkansenStationTopology" to ShinkansenStationTopology.entries.map { it.name to it.rawValue },
            "ShinkansenTopologyVariant" to ShinkansenTopologyVariant.entries.map { it.name to it.rawValue },
            "ShinkansenCanopyStyle" to ShinkansenCanopyStyle.entries.map { it.name to it.rawValue },
            "ShinkansenTunnelPortalArrangement" to ShinkansenTunnelPortalArrangement.entries.map { it.name to it.rawValue },
            "ShinkansenConcourseClass" to ShinkansenConcourseClass.entries.map { it.name to it.rawValue },
            "ShinkansenLOD" to ShinkansenLOD.entries.map { it.name to it.rawValue },
            "ShinkansenPartTag" to ShinkansenPartTag.entries.map { it.name to it.rawValue },
            "ShinkansenTrackRole" to ShinkansenTrackRole.entries.map { it.name to it.rawValue },
            "ShinkansenPlatformKind" to ShinkansenPlatformKind.entries.map { it.name to it.rawValue },
        )
        val declared = Regex("""(?m)^enum (\w+): String""").findAll(spec + "\n" + builder).map { it.groupValues[1] }.toList()
        assertEquals(declared, kotlin.keys.toList())
        for ((name, cases) in kotlin) {
            val swift = Regex("""(?m)^ {4}case ([\w, ]+)$""").findAll(body(name)).flatMap { it.groupValues[1].split(", ") }.toList()
            assertEquals(name, swift, cases.map { it.second })
            for ((kotlinCase, rawValue) in cases) assertEquals(kotlinName(rawValue), kotlinCase)
        }
    }

    /** The stored fields of every type, in Swift's order. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val types = listOf(
            Dimensions::class, ShinkansenStationLiveryPalette::class, Entry::class, ShinkansenBoxPrimitive::class, ShinkansenPartCount::class,
            ShinkansenCoplanarConflict::class, ShinkansenTrackLayout::class, ShinkansenStationFrame::class, ShinkansenStationGeometry::class,
            ShinkansenStationGeometrySummary::class,
        )
        fun fields(type: Class<*>) = type.declaredFields.filter { !Modifier.isStatic(it.modifiers) && !it.isSynthetic }.map { it.name }
        fun stored(text: String, indent: Int) = Regex("""(?m)^ {$indent}(?:let|var) (\w+): [^{\n]+$""").findAll(text).map { it.groupValues[1] }.toList()
        val declared = Regex("""(?m)^struct (\w+)""").findAll(spec + "\n" + builder).map { it.groupValues[1] }.toList()
        assertEquals(declared, types.map { it.java.simpleName })
        for (type in types) assertEquals(type.java.simpleName, stored(body(type.java.simpleName), 4), fields(type.java))
        for (type in listOf(ShinkansenTrackLayout.Track::class.java, ShinkansenTrackLayout.Platform::class.java)) {
            val nested = body("ShinkansenTrackLayout").substringAfter("struct ${type.simpleName}:").substringBefore("\n    }")
            assertEquals(type.simpleName, stored(nested, 8), fields(type))
        }
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        return hash.toString(16)
    }

    /**
     * What no table shows: the layouts, the boxes and the checks. Without comments
     * and white space the two files have these FNV-1a: when they do not, iOS has
     * changed. Carry the change over, work out [swiftStations] and [swiftAnswers]
     * again (decision 2078 §4) and only then write the new numbers here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals("Map3DShinkansenStationTemplateSpec.swift changed: port it, then update this lock", "6e2d19023810a43a", lock(spec))
        assertEquals("Map3DShinkansenStationGeometryBuilder.swift changed: port it, then update this lock", "63ad1b456713cf1c", lock(builder))
    }

    /** The offline audit of the Swift files knows the same stations, topologies, bands and budgets. */
    @Test
    fun theAuditToolHasTheSameTables() {
        val audit = StringsAndWiringTestSources.repositoryFile("tools/shinkansen-templates/shinkansen_station_templates_audit.py").readText()
        fun quoted(text: String) = Regex("\"([^\"]+)\"").findAll(text).map { it.groupValues[1] }.toList()
        assertEquals(quoted(audit.substringAfter("\nTOKAIDO = [").substringBefore("\n]")), Spec.entries(on = JR_CENTRAL_TOKAIDO).map { it.id })
        assertEquals(quoted(audit.substringAfter("\nSANYO = [").substringBefore("\n]")), Spec.entries(on = JR_WEST_SANYO).map { it.id })
        val topologies = audit.substringAfter("\nTOPOLOGIES = {").substringBefore("\n}\n")
        for (topology in ShinkansenStationTopology.entries) {
            val stations = quoted(topologies.substringAfter("\"${topology.rawValue}\": {").substringBefore("}")).toSet()
            assertEquals(topology.rawValue, stations, Spec.entries(with = topology).map { it.id }.toSet())
            assertTrue(topology.rawValue, "\"${topology.rawValue}\": (${topology.trackCount}, ${topology.passThroughTrackCount})," in audit)
        }
        fun hex(color: UInt) = "0x" + color.toString(16).uppercase()
        val bands = "BANDS = {\"jrCentral\": \"${hex(JR_CENTRAL_TOKAIDO.livery.corridorBand)}\", \"jrWest\": \"${hex(JR_WEST_SANYO.livery.corridorBand)}\"}"
        val heights = Dimensions.VIADUCT_DECK_HEIGHT_RANGE
        for (line in listOf(
            bands, "VIADUCT_RANGE = (${heights.start}, ${heights.endInclusive})", "PLATFORM_LENGTH = ${Dimensions.SIXTEEN_CAR_PLATFORM_LENGTH}",
            "NEAR_BUDGET = ${Builder.NEAR_TRIANGLE_BUDGET}", "FAR_BUDGET = ${Builder.FAR_TRIANGLE_BUDGET}",
        )) {
            assertTrue(line, "\n$line\n" in audit)
        }
    }

    // Android: the answers of the Swift code itself

    /** The generator of the Swift program that worked out [swiftAnswers]; the draws come in its order. */
    private class Draw(private var state: ULong) {
        fun below(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> one(of: List<T>): T = of[below(of.size)]

        fun flag(): Boolean = below(2) == 0

        /** [usual], or one time in [odds] something on, beside or far off one of [edges]. */
        fun vary(usual: Double, edges: List<Double>, odds: Int, wild: Boolean): Double {
            if (below(odds) != 0) return usual
            val edge = one(listOf(usual) + edges)
            return when (below(5)) {
                0 -> edge
                1 -> edge + (below(5) - 2).toDouble() * 1e-9
                2 -> edge + (below(2_001) - 1_000).toDouble() * 0.001
                3 -> edge + (below(21) - 10).toDouble() * 0.1
                else -> if (wild) {
                    one(listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, 0.0, -0.0, 1e-5, 1e16, -3.25))
                } else {
                    edge
                }
            }
        }

        fun dimensions(odds: Int, wild: Boolean): Dimensions {
            fun vary(usual: Double, vararg edges: Double) = vary(usual, edges.toList(), odds, wild)
            return Dimensions(
                trackGauge = vary(1.435),
                trackCenterSpacing = vary(4.30),
                passToStopTrackSpacing = vary(4.60, 4.30),
                structureGaugeHalfWidth = vary(1.725, 1.70, 1.75),
                trackSlabHalfWidth = vary(1.5, 1.725, 0.0),
                trackSlabThickness = vary(0.20, 0.0),
                railHeight = vary(0.15, 0.0),
                platformHeightAboveRail = vary(1.25),
                sidePlatformWidth = vary(6.5, 5.5, 7.5),
                islandPlatformWidth = vary(10.5, 9.0, 12.0),
                soundBarrierHeight = vary(2.3, 2.0, 2.6),
                pierSpacing = vary(27.0, 24.0, 30.0),
                catenaryPortalSpacing = vary(45.0, 40.0, 50.0),
                contactWireHeight = vary(5.0),
                concourseLength = vary(64.0, 48.0, 120.0, 0.0),
                concourseDepth = vary(20.0, 16.0, 28.0, 0.0),
                warningStripLift = vary(0.02),
                portalOffset = vary(20.0, 2.0),
                approachLength = vary(20.0, 2.0),
            )
        }

        /** One of the 23 with some of its fields changed. */
        fun entry(odds: Int, wild: Boolean): Entry {
            val e = one(Spec.ALL)
            return Entry(
                id = if (below(odds) == 0) one(listOf("", "\u00E9", "e\u0301", "tokaido-atami", "x")) else e.id,
                sequence = if (below(odds) == 0) below(16) - 2 else e.sequence,
                zhName = if (below(odds * 3) == 0) "" else e.zhName,
                jaName = if (below(odds * 3) == 0) "" else e.jaName,
                enName = if (below(odds * 3) == 0) "" else e.enName,
                corridorOperator = if (below(odds) == 0) one(ShinkansenCorridorOperator.entries) else e.corridorOperator,
                topology = if (below(odds) == 0) one(ShinkansenStationTopology.entries) else e.topology,
                topologyVariant = e.topologyVariant,
                viaductHeightMeters = vary(e.viaductHeightMeters, listOf(7.5, 14.0), odds, wild),
                platformLengthMeters = vary(410.0, listOf(100.0, 233.0, 600.0), odds, wild),
                canopyStyle = if (below(odds) == 0) one(ShinkansenCanopyStyle.entries) else e.canopyStyle,
                tunnelPortals = if (below(odds) == 0) one(ShinkansenTunnelPortalArrangement.entries) else e.tunnelPortals,
                passingTrackVerificationPending = if (below(odds) == 0) flag() else e.passingTrackVerificationPending,
                elevatedTramLinkReserved = if (below(odds) == 0) flag() else e.elevatedTramLinkReserved,
                concourseClass = if (below(odds) == 0) one(ShinkansenConcourseClass.entries) else e.concourseClass,
                landmarkTag = if (below(odds * 3) == 0) "" else e.landmarkTag,
                dimensions = if (flag()) e.dimensions else dimensions(odds, wild),
            )
        }

        fun box(): ShinkansenBoxPrimitive {
            fun step(n: Int) = n.toDouble() * 0.005
            val tag = one(ShinkansenPartTag.entries)
            val far = flag()
            val c = List(3) { if (far) (below(5) - 2).toDouble() else step(below(9) - 4) }
            val s = List(3) { below(4).toDouble() + step(below(7)) }
            return ShinkansenBoxPrimitive(tag, c[0], c[1], c[2], s[0], s[1], s[2], below(1 shl 24).toUInt(), flag(), one(ShinkansenLOD.entries))
        }
    }

    /** A checksum of numbers to the last bit (every NaN the same) and of texts. */
    private class Digest {
        private var hash = 0xcbf29ce484222325uL

        fun add(word: ULong) {
            hash = (hash xor word) * 0x100000001b3uL
            hash = hash xor (hash shr 32)
        }

        fun add(vararg values: Double) = values.forEach { add(it.toBits().toULong()) }

        fun add(vararg values: Int) = values.forEach { add(it.toLong().toULong()) }

        fun add(text: String) {
            for (byte in text.encodeToByteArray()) add(byte.toUByte().toULong())
            add(256uL)
        }

        fun add(layout: ShinkansenTrackLayout) {
            for (track in layout.tracks) {
                add(track.index)
                add(track.centerY)
                add(track.role.rawValue)
            }
            for (platform in layout.platforms) {
                add(platform.index)
                add(platform.kind.rawValue)
                add(platform.minY, platform.maxY, platform.width, platform.centerY)
                for (index in platform.servedTrackIndices) add(index)
                for (y in listOf(platform.centerY, platform.minY, platform.maxY, 0.0)) add(platform.distance(toTrackAt = y), platform.edgeY(facing = y))
            }
            for (y in layout.trackCenterYs + layout.stoppingEdgeClearances()) add(y)
            add(layout.stoppingTrackCount, layout.passThroughTrackCount)
        }

        override fun toString() = hash.toString(16)
    }

    /** Everything a built station holds. */
    private fun digest(geometry: ShinkansenStationGeometry, entry: Entry): String {
        val d = Digest()
        d.add(geometry.entryID)
        d.add(geometry.lod.rawValue)
        with(geometry.frame) {
            d.add(
                deckTopZ, deckSlabBottomZ, girderBottomZ, railTopZ, platformTopZ, canopyBaseZ, concourseTopZ, deckHalfLength,
                deckMinY, deckMaxY, portalCenterX, deckWidth, deckCenterY,
            )
        }
        d.add(geometry.layout)
        for (box in geometry.primitives) {
            d.add(box.partTag.rawValue)
            with(box) { d.add(centerX, centerY, centerZ, sizeX, sizeY, sizeZ, minX, maxX, minY, maxY, minZ, maxZ) }
            d.add(box.colorHex.toULong())
            d.add(if (box.emissiveNight) 1 else 0)
            d.add(box.lod.rawValue)
        }
        with(geometry.summary) {
            d.add(boxCount, triangleCount, vertexCount, stoppingTrackCount, passThroughTrackCount, nightEmissiveCount)
            d.add(boundsMinX, boundsMinY, boundsMinZ, boundsMaxX, boundsMaxY, boundsMaxZ)
            for (value in trackCenterYs + platformEdgeClearances) d.add(value)
            for (part in partCounts) {
                d.add(part.tag.rawValue)
                d.add(part.count)
            }
            for (problem in clearanceProblems) d.add(problem)
        }
        for (x in Builder.pierPositions(entry, geometry.frame) + Builder.catenaryPortalPositions(entry, geometry.frame)) d.add(x)
        return "$d"
    }

    /** One random question of a kind and what the code says to it. */
    private fun line(kind: String, r: Draw): String = when (kind) {
        "dimensions" -> r.dimensions(3, wild = true).problems().joinToString("|")
        "entry" -> {
            val e = r.entry(5, wild = true)
            "${e.isLargeReferencePrototype} ${e.livery.corridorBand.toString(16)} ${e.topology.trackCount} ${e.topology.platformCount} " +
                e.problems().joinToString("|")
        }
        "catalogue" -> {
            val list = Spec.ALL.toMutableList()
            repeat(r.below(4)) {
                when (r.below(4)) {
                    0 -> list.removeAt(r.below(list.size))
                    1 -> list += r.one(list)
                    2 -> list += r.entry(4, wild = false)
                    else -> {
                        val index = r.below(list.size)
                        list[index] = r.entry(4, wild = false)
                    }
                }
            }
            val i = r.below(list.size)
            val j = r.below(list.size)
            list[i] = list[j].also { list[j] = list[i] }
            Spec.problems(of = list).joinToString("|")
        }
        "layout" -> layoutLine(r)
        "geometry" -> {
            val e = r.entry(6, wild = false)
            digest(Builder.build(e, r.one(ShinkansenLOD.entries)), e)
        }
        "checks" -> checksLine(r)
        "problems" -> problemsLine(r)
        "number" -> {
            val any = Double.fromBits(r.below(1 shl 30).toLong() shl 34 or (r.below(1 shl 30).toLong() shl 4) or r.below(16).toLong())
            val sign = if (r.flag()) 1.0 else -1.0
            val power = sign * Math.scalb(1.0, r.below(2_098) - 1_074)
            val decimal = (r.below(2_000_001) - 1_000_000).toDouble() * r.one(listOf(1.0, 0.1, 0.01, 0.001, 1e-6, 1e-9, 1e10, 1e12))
            val sum = r.below(1_000).toDouble() * 0.1 + r.below(1_000).toDouble() * 0.005
            listOf(any, power, decimal, sum, -Math.nextUp(decimal)).joinToString(" ") { swiftDescription(it) }
        }
        else -> error(kind)
    }

    private fun layoutLine(r: Draw): String {
        val topology = r.one(ShinkansenStationTopology.entries)
        val size = r.dimensions(4, wild = true)
        var made = ShinkansenTrackLayout.make(topology, size)
        if (r.below(3) == 0) {
            val tracks = made.tracks.toMutableList()
            val platforms = made.platforms.toMutableList()
            val t = r.below(tracks.size)
            val p = r.below(platforms.size)
            val y = r.vary(tracks[t].centerY, listOf(0.0, 2.15, 3.875), 2, wild = false)
            tracks[t] = ShinkansenTrackLayout.Track(tracks[t].index, y, r.one(ShinkansenTrackRole.entries))
            val kind = r.one(ShinkansenPlatformKind.entries)
            platforms[p] = platforms[p].copy(kind = kind, servedTrackIndices = List(r.below(4)) { r.below(6) })
            made = ShinkansenTrackLayout(tracks, platforms)
        }
        return "${Digest().apply { add(made) }} ${made.clearanceProblems(size).joinToString("|")}"
    }

    private fun checksLine(r: Draw): String {
        val boxes = List(r.below(8)) { r.box() }
        val offset = r.one(listOf(0.0, 0.005, 0.02, 0.5, -1.0))
        val a = r.box()
        val b = r.box()
        val margin = r.one(listOf(-0.01, 0.0, 0.5, 1.0))
        val spacing = r.one(listOf(27.0, 2.0, 0.3, -5.0))
        val places = List(6) { (r.below(41) - 20).toDouble() * 0.5 * spacing }
        val strange = a.copy(centerX = r.one(listOf(Double.NaN, Double.POSITIVE_INFINITY, -0.0)))
        val piers = Builder.farPierPositions(places, spacing).joinToString(", ", "[", "]") { swiftDescription(it) }
        return "${Builder.validateNoCoplanarOverlap(boxes)} ${Builder.validateNoCoplanarOverlap(boxes, minimumOffset = offset).size} " +
            "${a.intersects(b)} ${a.intersects(b, margin = margin)} ${strange.intersects(b)} ${b.intersects(strange)} " +
            "${Builder.validateNoCoplanarOverlap(listOf(strange, b)).size} $piers"
    }

    /** A station built and then broken: boxes moved, resized or renamed, and checked against another entry. */
    private fun problemsLine(r: Draw): String {
        val e = r.entry(8, wild = false)
        val g = Builder.build(e, if (r.below(4) == 0) ShinkansenLOD.NEAR else ShinkansenLOD.FAR)
        val boxes = g.primitives.toMutableList()
        repeat(r.below(4)) {
            val i = r.below(boxes.size)
            val b = boxes[i]
            val tag = if (r.flag()) {
                b.partTag
            } else {
                r.one(
                    listOf(
                        ShinkansenPartTag.PLATFORM_SLAB, ShinkansenPartTag.WARNING_STRIP, ShinkansenPartTag.TUNNEL_HILLSIDE,
                        ShinkansenPartTag.VIADUCT_PIER, ShinkansenPartTag.CONCOURSE,
                    ),
                )
            }
            boxes[i] = b.copy(
                partTag = tag,
                centerX = b.centerX + r.one(listOf(0.0, 0.01, -30.0, 200.0)),
                centerZ = b.centerZ + r.one(listOf(0.0, 0.005, -1.0)),
                sizeX = b.sizeX * r.one(listOf(1.0, 0.5, 2.0)),
                sizeZ = b.sizeZ * r.one(listOf(1.0, 0.5)),
            )
        }
        if (r.below(6) == 0) {
            val first = boxes[0]
            repeat(40) { boxes += first }
        }
        val triangles = g.summary.triangleCount
        val summary = g.summary.copy(triangleCount = r.one(listOf(triangles, triangles, 650, 651, 4_500, 4_501)))
        val broken = g.copy(primitives = boxes, summary = summary)
        return Builder.problems(broken, if (r.flag()) e else r.entry(3, wild = false)).joinToString("|")
    }

    /** Every box, height and sum of the 23 stations as Swift builds them, near and far. */
    private val swiftStations = mapOf(
        "tokaido-odawara" to listOf("248be6ba79011880", "309b17f296e9a5a8"),
        "tokaido-atami" to listOf("c6d5eabfac45aa5c", "9ed7fe54274a7347"),
        "tokaido-mishima" to listOf("82f5c7af8b550888", "9b866bcde5287010"),
        "tokaido-shin-fuji" to listOf("b48914071530428f", "76a382794865a7b2"),
        "tokaido-shizuoka" to listOf("276076c175a79b39", "65e6398e31e09d3d"),
        "tokaido-kakegawa" to listOf("214d12ee200c0b20", "8006a728f423391b"),
        "tokaido-hamamatsu" to listOf("48319c31b0315fb", "40972a5029e9feba"),
        "tokaido-toyohashi" to listOf("c404b1f81ba319d0", "22229f097bc909da"),
        "tokaido-mikawa-anjo" to listOf("3acd33b771485ebf", "736069342c2556f6"),
        "tokaido-gifu-hashima" to listOf("b7791a5c5b18ee3c", "638ae29362551e22"),
        "tokaido-maibara" to listOf("c1f6384f62ec24ca", "5697e015a1d85b4e"),
        "sanyo-shin-kobe" to listOf("a2b461589a69c32a", "c5e72e0430346bdd"),
        "sanyo-nishi-akashi" to listOf("843bb3ba1dfe29b6", "7753204bdeaaeac9"),
        "sanyo-himeji" to listOf("4f6390e5782aed98", "b6ba4c3bb68de007"),
        "sanyo-aioi" to listOf("92950121f23a8fd3", "7072910223df550e"),
        "sanyo-okayama" to listOf("501f7c027ff2e13d", "3df6f19002c34099"),
        "sanyo-shin-kurashiki" to listOf("761ebb3f01469ed", "b2a38858ed573b82"),
        "sanyo-fukuyama" to listOf("40ef55819f037a5e", "f810960de5d47ba6"),
        "sanyo-shin-onomichi" to listOf("f5a0930360947c43", "9211317649f3956e"),
        "sanyo-mihara" to listOf("b828673df784c44b", "aec801a38c0360f0"),
        "sanyo-higashi-hiroshima" to listOf("c4354ba67ea15d2b", "3067b2070d5fc8ca"),
        "sanyo-hiroshima" to listOf("b2743da14730cf1f", "146dfb3403eafd91"),
        "sanyo-shin-iwakuni" to listOf("bc89220165851e11", "c3db9a5dc982a74c"),
    )

    /** How many questions of each kind [swiftAnswers] holds, in ten blocks. */
    private val questions = mapOf(
        "dimensions" to 20_000, "entry" to 20_000, "catalogue" to 5_000, "layout" to 20_000,
        "geometry" to 10_000, "checks" to 20_000, "problems" to 5_000, "number" to 20_000,
    )

    /**
     * What the Swift code answered to 120,000 questions, out-of-range ones among
     * them, the generator started at 2078 for each kind: the FNV-1a of every tenth
     * of the lines. Worked out by running the Swift files, not by this code.
     */
    private val swiftAnswers = mapOf(
        "dimensions" to listOf(
            "8b3ede2a549199f1", "ad89151c4571685e", "b1482e20a43d526", "b565ebeb3897320b", "826c53b2cf0e8cfb",
            "c8a6d28c80625ca9", "502c8ef6fe896950", "e06e975c16d9967d", "ff4ce3c36be59d5b", "44f05694fc0466a3",
        ),
        "entry" to listOf(
            "5025701dbe324d97", "d627139f2867f094", "59a63816ac8ecd18", "ca497109dd157a13", "aa885c53b1d1c604",
            "8c7c69fc59fb7955", "fd740bdf2edcae", "fa0769a94b4d2e38", "576a6b07ffd7776c", "9a5df0c3cf883983",
        ),
        "catalogue" to listOf(
            "4ac0e8f6db7e83ae", "ff50bf8609c0230c", "629f572f58d23362", "6092e92d42b7dbec", "1eb7999fd8937ed4",
            "3a44147ac2bbfdf6", "974e129ab6e89e7f", "8f7c338c5d6b8081", "c29e985d8ebcaa01", "ced9a801bc0373ef",
        ),
        "layout" to listOf(
            "2cb6bca5333fc360", "610580df81e88750", "753e1012a8d51356", "9b1f316019382715", "71c282d8fc098a30",
            "b993c94e6e753ba2", "11a8eb7c0e22447f", "e09440f6b313f54d", "511a2d82fbdf1fe0", "3dc2ee8e40b8a49a",
        ),
        "geometry" to listOf(
            "525ac20630999735", "bb6a746d82b12338", "f0b56bf8662e34f", "3648e4d6d96308e4", "aed243b4fa0f37fe",
            "d96576c4b7fd5a81", "567f61939bcfe92f", "85808c1821663e29", "403373111dad55e9", "9da636fdc3d40e2e",
        ),
        "checks" to listOf(
            "8dcfe13346493a77", "d58da7606cdefdca", "bb17b8fe0df7d3ca", "3dd8ff2d353cfc15", "59d137cd0a64b912",
            "a0d3c13e93558f3b", "cc8bc3e9e2f1cc80", "48dd672b9f76060d", "8a1f82dceb19768c", "3f4840be3b3e9936",
        ),
        "problems" to listOf(
            "3a9aa3707b3632ec", "174f2f76aa683428", "b809cf20f1ca5c2c", "c20d390a3d02caa4", "bec0c408911a4d32",
            "af6c3734a47ac668", "25f4e7069b6cbd6e", "f3efd39949f94b77", "1c30ae7f3425ae0b", "79a22025fe510f5c",
        ),
        "number" to listOf(
            "5e19a440faca82a5", "676a410b1d4ea722", "60a0874f0a3a6b41", "4cff28c66272b5d1", "16a57eba361e06f5",
            "a1cfccf16fba4265", "47d1ab3b06fb8078", "872997f625bdd310", "cb6075dfca801802", "4e9cd17b2bffb58a",
        ),
    )

    @Test
    fun everyBoxOfEveryStationIsSwifts() {
        assertEquals(Spec.ALL.map { it.id }, swiftStations.keys.toList())
        for (entry in Spec.ALL) assertEquals(entry.id, swiftStations[entry.id], listOf(digest(near(entry), entry), digest(far(entry), entry)))
    }

    @Test
    fun answersAHundredAndTwentyThousandRandomQuestionsAsSwiftDoes() {
        assertEquals(120_000, questions.values.sum())
        assertEquals(questions.keys, swiftAnswers.keys)
        for ((kind, sums) in swiftAnswers) {
            val draw = Draw(2078uL)
            val size = questions.getValue(kind) / 10
            assertEquals(10, sums.size)
            for ((block, sum) in sums.withIndex()) {
                val lines = buildString { repeat(size) { append(line(kind, draw)).append('\n') } }
                assertEquals("$kind, questions ${block * size} on", sum, fnv1a64(lines))
            }
        }
    }

    // Android: what the ported cases and the random questions do not reach

    /** An argument left out is iOS's default, not a number of our own. */
    @Test
    fun anArgumentLeftOutIsSwiftsDefault() {
        val entry = template("sanyo-himeji")
        val boxes = near(entry).primitives + near(entry).primitives.take(9)
        assertEquals(Spec.problems(of = Spec.ALL), Spec.problems())
        assertEquals(Builder.validateNoCoplanarOverlap(boxes, minimumOffset = 0.015), Builder.validateNoCoplanarOverlap(boxes))
        assertTrue(Builder.validateNoCoplanarOverlap(boxes).isNotEmpty())
        // Two boxes that share 0.5 and 2 millionths of a metre: the margin is one.
        val box = box(0.0, 1.0)
        assertFalse(box.intersects(box(0.9999995, 2.0)))
        assertTrue(box.intersects(box(0.999998, 2.0)))
        assertTrue("margin: Double = 1e-6" in builder)
        assertTrue("minimumOffset: Double = ShinkansenStationDimensions.minimumCoplanarOffset" in builder)
        assertTrue("problems(of entries: [ShinkansenStationTemplateEntry] = Map3DShinkansenStationTemplateSpec.all)" in spec)
    }

    /** The last place each limit still holds, which random numbers seldom land on. */
    @Test
    fun theLimitsAreWhereSwiftHasThem() {
        fun conflicts(vararg boxes: ShinkansenBoxPrimitive) = Builder.validateNoCoplanarOverlap(boxes.toList()).size
        // Tops 0.015 m apart, less 0.5 and 2 billionths: the minimum gives way by one.
        assertEquals(0, conflicts(box(0.0, 1.0), box(0.5, 1.0149999995, size = 8.0)))
        assertEquals(1, conflicts(box(0.0, 1.0), box(0.5, 1.014999998, size = 8.0)))
        // Tops at one height that share a strip 0.5 and 2 millionths of a metre wide.
        assertEquals(0, conflicts(box(0.0, 1.0), box(0.5, 1.0, x = 8.9999995, size = 8.0)))
        assertEquals(1, conflicts(box(0.0, 1.0), box(0.5, 1.0, x = 8.999998, size = 8.0)))
        // A row of columns reaches to 5 m inside the roof's end, a portal frame to 40 m inside the deck's.
        fun count(length: Double, tag: ShinkansenPartTag) = near(template("tokaido-odawara").copy(platformLengthMeters = length)).summary.count(of = tag)
        assertEquals(listOf(22, 18), listOf(230.0, 229.9).map { count(it, ShinkansenPartTag.CANOPY_COLUMN) })
        assertEquals(listOf(5, 3), listOf(220.0, 219.9).map { count(it, ShinkansenPartTag.CATENARY_BEAM) })
        assertEquals(0xFFFFFFu, ShinkansenStationLiveryPalette.rgb(0xFFFFFFFFu))
        // Exactly on a limit: an overlap of a millionth is none, nor is an offset of the minimum less its billionth.
        val thin = box(0.0, 1.0).copy(sizeY = 1e-6)
        assertEquals("the two sides, not the tops or the ends", 2, conflicts(thin, thin))
        assertEquals(0, Builder.validateNoCoplanarOverlap(listOf(box(0.0, 1.0), box(0.0, 1.0)), minimumOffset = 1e-9).size)
    }

    /** What [Builder.problems] and the piers do exactly on their limits. */
    @Test
    fun aStationExactlyOnALimitIsTakenAsSwiftTakesIt() {
        fun problems(entry: Entry) = Builder.problems(far(entry), entry)
        val atami = template("tokaido-atami")
        val touching = atami.copy(dimensions = atami.dimensions.copy(portalOffset = 1.0))
        assertEquals(List(2) { "tokaido-atami: a tunnel portal reaches a platform" }, problems(touching))

        val odawara = template("tokaido-odawara")
        val room = near(odawara).frame.deckWidth - 2
        assertEquals(none, problems(odawara.copy(dimensions = odawara.dimensions.copy(concourseDepth = room))))
        assertEquals(
            listOf("tokaido-odawara: the concourse is wider than the deck"),
            problems(odawara.copy(dimensions = odawara.dimensions.copy(concourseDepth = Math.nextUp(room)))),
        )

        // A concourse of 50 m ends 2 m short of the first pier's middle.
        fun piers(length: Double) = odawara.copy(dimensions = odawara.dimensions.copy(concourseLength = length)).let { Builder.pierPositions(it, far(it).frame) }
        assertTrue(27.0 in piers(50.0))
        assertFalse(27.0 in piers(50.1))

        val lift = Dimensions.MINIMUM_WARNING_STRIP_LIFT - 1e-9
        fun lifted(by: Double): List<String> {
            val station = far(odawara)
            val strip = box(0.0, by, x = 1_000.0).copy(partTag = ShinkansenPartTag.WARNING_STRIP)
            return Builder.problems(station.copy(primitives = listOf(strip), frame = station.frame.copy(platformTopZ = 0.0)), odawara)
        }
        assertEquals(none, lifted(by = lift))
        assertEquals(listOf("tokaido-odawara: a warning strip 0.01 m over the platform"), lifted(by = 0.01))
    }

    /** Swift stops the program on these: a range that runs backwards, or a number no `Int` holds. */
    @Test
    fun aStationNothingFitsOnIsRefused() {
        val entry = template("tokaido-odawara")
        fun refused(broken: Entry) = assertThrows(IllegalArgumentException::class.java) { near(broken) }
        refused(entry.copy(platformLengthMeters = 29.9, dimensions = entry.dimensions.copy(approachLength = 60.0)))
        refused(entry.copy(platformLengthMeters = 39.9))
        refused(entry.copy(dimensions = entry.dimensions.copy(pierSpacing = 0.0)))
        refused(entry.copy(dimensions = entry.dimensions.copy(pierSpacing = -27.0)))
        refused(entry.copy(dimensions = entry.dimensions.copy(catenaryPortalSpacing = Double.NaN)))
        // Just long enough: one row of columns, one portal frame.
        val shortest = near(entry.copy(platformLengthMeters = 40.0))
        assertEquals(1, shortest.summary.count(of = ShinkansenPartTag.CATENARY_BEAM))
        assertEquals(2, shortest.summary.count(of = ShinkansenPartTag.CANOPY_COLUMN))
    }

    @Test
    fun numbersPrintAsSwiftPrintsThem() {
        val swift = mapOf(
            0.0 to "0.0", -0.0 to "-0.0", 9.5 to "9.5", 410.0 to "410.0", -0.05 to "-0.05", 0.1 + 0.2 to "0.30000000000000004",
            0.0001 to "0.0001", 0.00001 to "1e-05", 0.000123 to "0.000123", 1.5e-7 to "1.5e-07", 1e15 to "1000000000000000.0",
            9_007_199_254_740_992.0 to "9007199254740992.0", 9_007_199_254_740_994.0 to "9.007199254740994e+15", 1e16 to "1e+16",
            1e100 to "1e+100", 2.0E-3 to "0.002", 2.0E22 to "2e+22", Double.MIN_VALUE to "5e-324", Double.MAX_VALUE to "1.7976931348623157e+308",
            Math.scalb(1.0, -44) to "5.684341886080802e-14", 1_975_019_999_999_999.75 to "1975019999999999.8", Double.NaN to "nan",
            Double.POSITIVE_INFINITY to "inf", Double.NEGATIVE_INFINITY to "-inf",
        )
        for ((value, text) in swift) assertEquals(text, swiftDescription(value))
    }

    @Test
    fun bothFilesArePlainKotlin() {
        for (name in listOf("Map3DShinkansenStationTemplateSpec.kt", "Map3DShinkansenStationTemplateEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name).replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "")
                .replace(Regex("//.*"), "").replace(Regex("0x[0-9A-F]+u"), "").replace(Regex("\"[^\"\n]*\""), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            val allowed = listOf("io.github.a91453.railwaygame.Shinkansen", "java.math.", "java.text.Normalizer", "kotlin.math.")
            assertTrue("$name imports $imports", imports.all { import -> allowed.any { import.startsWith(it) } })
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|com\.google)\.""").containsMatchIn(code))
            assertFalse("$name has a 32-bit fraction", Regex("""\b(Float|toFloat)\b|\d[fF]\b""").containsMatchIn(code))
        }
    }
}
