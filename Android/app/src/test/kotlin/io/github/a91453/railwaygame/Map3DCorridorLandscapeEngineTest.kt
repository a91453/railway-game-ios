package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.lang.reflect.Modifier
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.roundToLong
import kotlin.math.sin
import io.github.a91453.railwaygame.Map3DCorridorBiome as Biome
import io.github.a91453.railwaygame.Map3DCorridorBiomeProfile as Profile
import io.github.a91453.railwaygame.Map3DCorridorClearanceVerdict as Verdict
import io.github.a91453.railwaygame.Map3DCorridorCropCalendar as Calendar
import io.github.a91453.railwaygame.Map3DCorridorGroundKind as Ground
import io.github.a91453.railwaygame.Map3DCorridorLandscapeChecker as Checker
import io.github.a91453.railwaygame.Map3DCorridorLandscapeEngine as Engine
import io.github.a91453.railwaygame.Map3DCorridorLandscapeSpec as Spec
import io.github.a91453.railwaygame.Map3DCorridorLayer as Layer
import io.github.a91453.railwaygame.Map3DCorridorNoiseBarrier as Barrier
import io.github.a91453.railwaygame.Map3DCorridorOrchardCrop as Crop
import io.github.a91453.railwaygame.Map3DCorridorParcelOutcome as Outcome
import io.github.a91453.railwaygame.Map3DCorridorParcelTone as Tone
import io.github.a91453.railwaygame.Map3DCorridorPlanting as Planting
import io.github.a91453.railwaygame.Map3DCorridorPoint as Point
import io.github.a91453.railwaygame.Map3DCorridorRegion as Region
import io.github.a91453.railwaygame.Map3DCorridorSeason as Season
import io.github.a91453.railwaygame.Map3DCorridorTrackForm as Form
import io.github.a91453.railwaygame.Map3DCorridorTreeKind as TreeKind

/**
 * Decision 2052: the Android copy of iOS's decision 1493. First iOS's own cases
 * (`Tests/GamePresentationTests/Map3DCorridorLandscapeTests.swift`) by the same
 * names with the same numbers, then Android's: the Swift files read as text and
 * held to the Kotlin ones, and checksums of what the Swift engine answers to
 * 100,000 random questions.
 */
class Map3DCorridorLandscapeEngineTest {
    private val spec = Spec.STANDARD
    private val rules = spec.parcels
    private val budget = spec.budget
    private val clearance = spec.clearance

    private fun rectangle(width: Long, depth: Long) = listOf(Point(0, 0), Point(width, 0), Point(width, depth), Point(0, depth))

    private val ell = listOf(Point(0, 0), Point(6000, 0), Point(6000, 2000), Point(2000, 2000), Point(2000, 6000), Point(0, 6000))

    private fun kept(points: List<Point>, seed: ULong): Map3DCorridorParcel = Engine.quantize(points, seed, rules).parcel!!

    private fun profile(biome: Biome): Profile = spec.profile(biome)!!

    // The whole specification

    @Test
    fun standardSpecificationHasNoProblems() {
        assertEquals(emptyList<String>(), Checker.problems(spec))
    }

    /** Nothing is saved on Android: what is left of iOS's case is the names it saves under, and equal values. */
    @Test
    fun codableRoundTrip() {
        assertEquals("jp-nagoya", profile(Biome.TOKAIDO_FUJI_TEA_HILLS).regions[0].rawValue)
        assertEquals("taiwanDoubleRice", profile(Biome.TAIWAN_WESTERN_PLAIN).calendar.rawValue)
        assertEquals(kept(rectangle(3000, 2000), 42uL), kept(rectangle(3000, 2000), 42uL))
    }

    // Biomes

    @Test
    fun sixBiomesEachOnce() {
        assertEquals(6, Biome.entries.size)
        assertEquals(6, spec.biomes.size)
        assertEquals(Biome.entries.toSet(), spec.biomes.map { it.biome }.toSet())
    }

    @Test
    fun biomeSharesSumToOneHundred() {
        for (profile in spec.biomes) {
            assertEquals(profile.biome.rawValue, 100, profile.cover.total)
            assertEquals(profile.biome.rawValue, 100, profile.trees.total)
            assertEquals(100, TreeKind.entries.sumOf { profile.trees.share(it) })
        }
    }

    @Test
    fun biomesLieInTheirCountries() {
        for (profile in spec.biomes) {
            assertTrue(profile.regions.isNotEmpty())
            if (profile.biome.isTaiwan) {
                assertEquals(profile.biome.rawValue, listOf(Region.TAIWAN), profile.regions)
                assertEquals(Calendar.TAIWAN_DOUBLE_RICE, profile.calendar)
                assertEquals("the high-speed line's full-span girders", 3000, profile.pierSpacingCentimetres)
            } else {
                assertTrue(profile.biome.rawValue, profile.regions.all { it.isJapanRegion })
                assertEquals(Calendar.JAPAN_SINGLE_RICE, profile.calendar)
                assertEquals("the Shinkansen's rigid-frame viaducts", 1000, profile.pierSpacingCentimetres)
            }
        }
        assertEquals(2, spec.biomes.count { it.biome.isTaiwan })
    }

    @Test
    fun eachBiomeLeadsInItsOwnCharacter() {
        fun leader(value: (Profile) -> Long): Biome = spec.biomes.maxBy(value).biome
        assertEquals(Biome.TAIWAN_WESTERN_PLAIN, leader { it.cover.field })
        assertEquals(Biome.TAIWAN_WESTERN_PLAIN, leader { it.viaductPercent })
        assertEquals(Biome.TAIWAN_EAST_RIFT_VALLEY, leader { it.riverSandbarPercent })
        assertEquals(Biome.TAIWAN_EAST_RIFT_VALLEY, leader { it.hillReliefMetres })
        assertEquals(Biome.TOKAIDO_FUJI_TEA_HILLS, leader { it.trees.teaRow })
        assertEquals(Biome.TOKAIDO_NOBI_KANSAI_URBAN, leader { it.cover.urban })
        assertEquals(Biome.SANYO_SETO_INLAND_TUNNEL, leader { it.tunnelPercent })
        assertEquals(Biome.KYUSHU_VOLCANIC_VALLEY, leader { it.terracedFieldPercent })

        assertTrue(profile(Biome.TAIWAN_WESTERN_PLAIN).windbreakSpacingMetres > 0)
        assertEquals(0, profile(Biome.TAIWAN_WESTERN_PLAIN).terracedFieldPercent)
        assertEquals(Barrier.NO_BARRIER, profile(Biome.TAIWAN_EAST_RIFT_VALLEY).noiseBarrier)
        assertEquals(Crop.TEA, profile(Biome.TOKAIDO_FUJI_TEA_HILLS).orchardCrop)
        assertEquals(Crop.CITRUS, profile(Biome.SANYO_SETO_INLAND_TUNNEL).orchardCrop)
        assertEquals(Crop.TEA, profile(Biome.KYUSHU_VOLCANIC_VALLEY).orchardCrop)
        assertEquals(Barrier.TRANSPARENT_PANEL, profile(Biome.TOKAIDO_NOBI_KANSAI_URBAN).noiseBarrier)
        assertEquals(listOf(Region.FUKUOKA), profile(Biome.KYUSHU_VOLCANIC_VALLEY).regions)
    }

    // Seasons and tones

    @Test
    fun calendarsHaveTwelveMonthsOfEightTones() {
        for (calendar in Calendar.entries) {
            assertEquals(12, calendar.monthWeights.size)
            for (row in calendar.monthWeights) {
                assertEquals(Tone.entries.size, row.size)
                assertEquals(100, row.sum())
            }
            assertEquals(emptyList<String>(), Checker.calendarProblems(calendar.rawValue, calendar.monthWeights))
        }
        assertEquals((0..7).toList(), Tone.entries.map { it.ordinal })
    }

    @Test
    fun seasonOfMonth() {
        val expected = mapOf(
            1 to Season.WINTER, 2 to Season.WINTER, 3 to Season.SPRING, 5 to Season.SPRING, 6 to Season.SUMMER, 8 to Season.SUMMER,
            9 to Season.AUTUMN, 11 to Season.AUTUMN, 12 to Season.WINTER, 13 to Season.WINTER, 0 to Season.WINTER, -1 to Season.AUTUMN,
        )
        for ((month, season) in expected) assertEquals("month $month", season, Season.of(month.toLong()))
        assertEquals(Calendar.JAPAN_SINGLE_RICE.weights(5), Calendar.JAPAN_SINGLE_RICE.weights(17))
    }

    @Test
    fun tonesAreDeterministic() {
        for (index in 0L until 200) {
            val seed = Engine.parcelSeed(-4, 9, index)
            assertEquals(seed, Engine.parcelSeed(-4, 9, index))
            for (month in 1L..12) {
                for (calendar in Calendar.entries) {
                    assertEquals(Engine.tone(seed, month, calendar), Engine.tone(seed, month, calendar))
                    assertEquals(Engine.tone(seed, month, calendar), Engine.tone(seed, month + 12, calendar))
                }
            }
        }
    }

    @Test
    fun parcelSeedsDoNotRepeat() {
        val seeds = HashSet<ULong>()
        for (column in -3L..3) for (row in -3L..3) for (index in 0L until 50) seeds.add(Engine.parcelSeed(column, row, index))
        assertEquals(7 * 7 * 50, seeds.size)
    }

    @Test
    fun toneSharesFollowTheMonthsWeights() {
        val seeds = List(20_000) { Engine.parcelSeed(3, -7, it.toLong()) }
        for (calendar in Calendar.entries) {
            for (month in 1L..12) {
                val counts = Engine.toneCounts(seeds, month, calendar)
                assertEquals(seeds.size, counts.sum())
                for ((tone, weight) in calendar.weights(month).withIndex()) {
                    // 1.5 percentage points of 20,000 parcels.
                    val tolerance = if (weight == 0L) 0 else 300
                    assertTrue("$calendar month $month tone $tone", abs(counts[tone] - weight * 200) <= tolerance)
                }
            }
        }
    }

    @Test
    fun fourSeasonsOfJapansSingleCrop() {
        fun share(month: Long, vararg tones: Tone) = tones.sumOf { Calendar.JAPAN_SINGLE_RICE.weights(month)[it.ordinal] }
        // Spring: flooded and planted in May.
        assertTrue(share(5, Tone.FLOODED_MIRROR, Tone.SEEDLING_GREEN) >= 80)
        // Summer: green.
        for (month in 6L..8) assertTrue("month $month", share(month, Tone.SEEDLING_GREEN, Tone.LUSH_GREEN, Tone.DEEP_GREEN) >= 75)
        // Autumn: gold, then the harvest.
        for (month in 9L..10) assertTrue("month $month", share(month, Tone.RIPENING_GOLD, Tone.HARVEST_GOLD) >= 65)
        // Winter: stubble and ploughed fields, a little rape.
        for (month in listOf(12L, 1L, 2L)) {
            assertTrue("month $month", share(month, Tone.PLOUGHED_SOIL, Tone.RAPESEED_YELLOW, Tone.HARVEST_GOLD) >= 95)
        }
        assertTrue(share(3, Tone.RAPESEED_YELLOW) > 0)
    }

    @Test
    fun fourSeasonsOfTaiwansDoubleCrop() {
        val taiwan = Calendar.TAIWAN_DOUBLE_RICE
        fun dominant(month: Long): Tone = Tone.entries.maxBy { taiwan.weights(month)[it.ordinal] }
        assertEquals("the first crop planted", Tone.FLOODED_MIRROR, dominant(2))
        assertEquals(Tone.LUSH_GREEN, dominant(4))
        assertEquals("the second crop planted", Tone.SEEDLING_GREEN, dominant(8))
        assertEquals(Tone.RIPENING_GOLD, dominant(10))
        assertEquals(Tone.HARVEST_GOLD, dominant(11))
        assertEquals(Tone.PLOUGHED_SOIL, dominant(12))
        // July: the first crop cut while the second goes in beside it.
        assertTrue(taiwan.weights(7)[Tone.FLOODED_MIRROR.ordinal] >= 25)
        assertTrue(taiwan.weights(7)[Tone.HARVEST_GOLD.ordinal] >= 25)
        // Winter: rape or green manure flowers in January.
        assertTrue(taiwan.weights(1)[Tone.RAPESEED_YELLOW.ordinal] >= 30)
    }

    @Test
    fun neighbouringParcelsMakeAPatchwork() {
        val seeds = List(64) { Engine.parcelSeed(12, 34, it.toLong()) }
        for (calendar in Calendar.entries) {
            for (month in 1L..12) {
                val counts = Engine.toneCounts(seeds, month, calendar)
                assertTrue("$calendar month $month", counts.count { it > 0 } >= 3)
                if (calendar == Calendar.TAIWAN_DOUBLE_RICE || month in 4..10) {
                    assertTrue("$calendar month $month: one tone over five eighths", counts.max() <= 40)
                }
            }
        }
    }

    @Test
    fun tonesUseThePalettesGround() {
        for (tone in Tone.entries) assertTrue("$tone", tone.shadeStep in -2..2)
        assertEquals("no two tones look the same", 8, Tone.entries.map { it.groundKind to it.shadeStep }.toSet().size)
        assertEquals(Ground.MARSH, Tone.FLOODED_MIRROR.groundKind)
        assertEquals(Ground.BARE_GROUND, Tone.PLOUGHED_SOIL.groundKind)
        assertEquals(Ground.FIELD, Tone.LUSH_GREEN.groundKind)
    }

    // Parcels

    @Test
    fun noiseUnderFourHundredSquareMetresIsDropped() {
        assertEquals(Outcome.TooSmall(380), Engine.quantize(rectangle(1900, 2000), 1uL, rules))
        assertEquals(Outcome.TooSmall(25), Engine.quantize(rectangle(500, 500), 1uL, rules))
        assertEquals(400L, Engine.quantize(rectangle(2000, 2000), 1uL, rules).parcel?.areaSquareMetres)
    }

    @Test
    fun degenerateOutlinesAreDropped() {
        assertEquals(Outcome.Degenerate, Engine.quantize(listOf(Point(0, 0), Point(3000, 0)), 1uL, rules))
        assertEquals(Outcome.Degenerate, Engine.quantize(listOf(Point(0, 0), Point(3000, 0), Point(6000, 0)), 1uL, rules))
        assertEquals(Outcome.Degenerate, Engine.quantize(List(3) { Point(0, 0) }, 1uL, rules))
        assertNull(Outcome.Degenerate.parcel)
    }

    @Test
    fun clockwiseAndClosedOutlinesGiveTheSameParcel() {
        val square = rectangle(3000, 3000)
        val expected = kept(square, 7uL)
        assertEquals(expected.outline, kept(square.reversed(), 7uL).outline)
        assertEquals(expected, kept(square + square[0], 7uL))
        assertTrue(Engine.doubledArea(expected.outline) > 0)
    }

    @Test
    fun straightCornersAreRemoved() {
        val outline = listOf(Point(0, 0), Point(1000, 0), Point(2000, 0), Point(2000, 2000), Point(0, 2000), Point(0, 1000))
        assertEquals(rectangle(2000, 2000), kept(outline, 3uL).outline)
    }

    @Test
    fun cornersAreCappedAtSixteen() {
        val circle = List(40) {
            val angle = 2 * PI * it / 40
            Point((5000 * cos(angle)).roundToLong(), (5000 * sin(angle)).roundToLong())
        }
        val parcel = kept(circle, Engine.parcelSeed(1, 2, 3))
        assertEquals(rules.maximumVertices, parcel.outline.size.toLong())
        assertTrue(parcel.outline.size <= 16)
        assertEquals(parcel.outline.size, parcel.inset.size)
        assertTrue("the outline keeps its shape", Engine.doubledArea(parcel.outline) > 0.95 * Engine.doubledArea(circle))
        repeat(3) { assertEquals(parcel, kept(circle, parcel.seed)) }
    }

    @Test
    fun bundInsetsBetweenOnePointTwoAndTwoMetres() {
        val widths = List(1000) { Engine.insetCentimetres(Engine.parcelSeed(5, 5, it.toLong()), rules) }
        assertTrue(widths.all { it in 120..200 })
        assertTrue("the bunds vary", widths.toSet().size > 60)

        val parcel = kept(rectangle(2000, 2000), 11uL)
        val d = parcel.insetCentimetres
        assertEquals(listOf(Point(d, d), Point(2000 - d, d), Point(2000 - d, 2000 - d), Point(d, 2000 - d)), parcel.inset)
    }

    @Test
    fun concaveParcelInsetsAtItsInnerCorner() {
        val parcel = kept(ell, 99uL)
        val d = parcel.insetCentimetres
        assertEquals(2000, parcel.areaSquareMetres)
        assertEquals(Point(2000 - d, 2000 - d), parcel.inset[3])
        assertTrue(Engine.doubledArea(parcel.inset) < Engine.doubledArea(parcel.outline))
    }

    @Test
    fun thinSliverCollapsesUnderItsBund() {
        // 2 m by 300 m: 600 m², but two bunds of at least 1.2 m are wider.
        assertEquals(Outcome.CollapsedByInset, Engine.quantize(rectangle(30_000, 200), 5uL, rules))
    }

    // Chunk budget

    @Test
    fun chunkEstimateIsExact() {
        val typical = Engine.estimateAverage(300, 8, budget)
        assertEquals(Map3DCorridorChunkEstimate(300, 2400, 10_816, 6600, 1800, Map3DCorridorChunkMode.MESH_PARCELS), typical)
        assertEquals(16L + 300 * 4 + 2400 * 4, typical.encodedBytes)

        val empty = Engine.estimateAverage(0, 8, budget)
        assertEquals(16, empty.encodedBytes)
        assertEquals(0, empty.nearTriangles)
        assertEquals(Map3DCorridorChunkMode.MESH_PARCELS, empty.mode)
        assertEquals("at most 16 corners", 160, Engine.estimateAverage(10, 40, budget).vertexCount)
        assertEquals("at least 3 corners", 30, Engine.estimateAverage(10, 1, budget).vertexCount)
    }

    @Test
    fun overBudgetChunksDegrade() {
        val farOver = Engine.estimateAverage(800, 10, budget)
        assertEquals(22_400, farOver.nearTriangles)
        assertEquals(6400, farOver.farTriangles)
        assertEquals(Map3DCorridorChunkMode.MESH_NEAR_DRAPE_FAR, farOver.mode)

        val nearOver = Engine.estimateAverage(900, 10, budget)
        assertEquals(39_616, nearOver.encodedBytes)
        assertEquals(25_200, nearOver.nearTriangles)
        assertEquals(Map3DCorridorChunkMode.DRAPE_ONLY, nearOver.mode)

        val bytesOver = Engine.estimateAverage(1000, 16, budget)
        assertEquals(68_016, bytesOver.encodedBytes)
        assertEquals(Map3DCorridorChunkMode.DRAPE_ONLY, bytesOver.mode)
    }

    @Test
    fun estimatesGrowWithParcelsAndCorners() {
        for (corners in 3L..16) {
            var previous = Engine.estimateAverage(0, corners, budget)
            for (parcels in 50L..1200 step 50) {
                val next = Engine.estimateAverage(parcels, corners, budget)
                assertTrue(next.encodedBytes > previous.encodedBytes)
                assertTrue(next.nearTriangles > previous.nearTriangles)
                assertTrue(next.farTriangles > previous.farTriangles)
                previous = next
            }
        }
        for (parcels in listOf(1L, 300L, 1000L)) {
            for (corners in 3L until 16) {
                val fewer = Engine.estimateAverage(parcels, corners, budget)
                val more = Engine.estimateAverage(parcels, corners + 1, budget)
                assertTrue(more.encodedBytes > fewer.encodedBytes)
                assertTrue(more.nearTriangles > fewer.nearTriangles)
            }
        }
    }

    @Test
    fun estimateOfParcelsCountsTheirCorners() {
        val estimate = Engine.estimate(listOf(kept(rectangle(3000, 3000), 1uL), kept(ell, 2uL)), budget)
        assertEquals(Engine.estimate(2, 10, budget), estimate)
        assertEquals(3L * 10 - 2 * 2, estimate.nearTriangles)
        assertEquals((4L - 2) + (6 - 2), estimate.farTriangles)
    }

    // Clearances

    @Test
    fun setbacksMeetTheirFloors() {
        assertTrue(clearance.viaductTallTreeSetbackCentimetres >= 600)
        assertTrue(clearance.atGradeSetbackCentimetres >= 800)
    }

    private val tea = Planting.Tree(TreeKind.TEA_ROW, 100, 60)

    @Test
    fun lineOnTheGroundKeepsEverythingEightMetresOff() {
        val tree = Planting.Tree(TreeKind.BROADLEAF, 900, 300)
        for (form in listOf(Form.AT_GRADE, Form.EMBANKMENT, Form.CUTTING)) {
            assertEquals(Verdict.TOO_CLOSE_TO_LINE, Engine.verdict(Planting.Parcel, 799, form, clearance))
            assertEquals(Verdict.ALLOWED, Engine.verdict(Planting.Parcel, 800, form, clearance))
            assertEquals(Verdict.ALLOWED, Engine.verdict(Planting.Parcel, -800, form, clearance))
            assertEquals(Verdict.TOO_CLOSE_TO_LINE, Engine.verdict(tree, 1099, form, clearance))
            assertEquals(Verdict.ALLOWED, Engine.verdict(tree, 1100, form, clearance))
            assertEquals(Verdict.TOO_CLOSE_TO_LINE, Engine.verdict(tea, 500, form, clearance))
        }
    }

    @Test
    fun tallTreesStayClearOfTheDeck() {
        val tall = Planting.Tree(TreeKind.CONIFER, 1500, 300)
        for (form in listOf(Form.VIADUCT, Form.BRIDGE)) {
            assertEquals(Verdict.ALLOWED, Engine.verdict(tall, 1050, form, clearance, deckSoffitCentimetres = 900))
            assertEquals(Verdict.WOULD_PIERCE_DECK, Engine.verdict(tall, 1000, form, clearance, deckSoffitCentimetres = 900))
            assertEquals(Verdict.WOULD_PIERCE_DECK, Engine.verdict(tall, 0, form, clearance, deckSoffitCentimetres = 900))
            // Under a high deck the same tree fits with its headroom.
            assertEquals(Verdict.ALLOWED, Engine.verdict(tall, 0, form, clearance, deckSoffitCentimetres = 1600))
            assertEquals(Verdict.WOULD_PIERCE_DECK, Engine.verdict(tall, 0, form, clearance, deckSoffitCentimetres = 1599))
        }
        // The viaduct's floor of 6 m holds for every tree beside it.
        val atFloor = Planting.Tree(TreeKind.BAMBOO, 2000, 0)
        assertEquals(Verdict.WOULD_PIERCE_DECK, Engine.verdict(atFloor, 599, Form.VIADUCT, clearance, deckSoffitCentimetres = 900))
    }

    @Test
    fun fieldsAndLowPlantsGoUnderTheViaductButOffItsPiers() {
        assertEquals(Verdict.ALLOWED, Engine.verdict(Planting.Parcel, 0, Form.VIADUCT, clearance))
        assertEquals(Verdict.ON_PIER_FOOTPRINT, Engine.verdict(Planting.Parcel, 0, Form.VIADUCT, clearance, pierDistanceCentimetres = 299))
        assertEquals(Verdict.ALLOWED, Engine.verdict(Planting.Parcel, 0, Form.VIADUCT, clearance, pierDistanceCentimetres = 300))
        assertEquals(Verdict.ALLOWED, Engine.verdict(tea, 0, Form.VIADUCT, clearance, deckSoffitCentimetres = 900))
        assertEquals(Verdict.ON_PIER_FOOTPRINT, Engine.verdict(tea, 0, Form.VIADUCT, clearance, 900, pierDistanceCentimetres = 100))
    }

    @Test
    fun tunnelLeavesTheSurfaceAlone() {
        val tall = Planting.Tree(TreeKind.CONIFER, 2500, 400)
        assertEquals(Verdict.ALLOWED, Engine.verdict(tall, 0, Form.TUNNEL, clearance))
        assertEquals(Verdict.ALLOWED, Engine.verdict(Planting.Parcel, 0, Form.TUNNEL, clearance))
        assertFalse(Form.TUNNEL.isElevated)
        assertTrue(Form.BRIDGE.isElevated)
    }

    @Test
    fun riverPiersStandOnlyInTheBedsAllowedBand() {
        val river = Map3DCorridorRiverSection(120_000, 40_000, 55_000, Map3DCorridorBankStyle.CONCRETE_REVETMENT)
        val expected = mapOf(
            999L to false, 1000L to true, // the revetment's berm
            39_499L to true, 39_500L to false, 47_000L to false, 55_500L to false, 55_501L to true, // the channel and its margin
            119_000L to true, 119_001L to false,
        )
        for ((at, allowed) in expected) assertEquals("$at", allowed, Engine.pierAllowed(at, river, clearance))

        val piers = Engine.piers(river, 3000, clearance)
        assertEquals(35, piers.size)
        assertEquals(1000L, piers.first())
        assertEquals(118_501L, piers.last())
        assertTrue(piers.all { Engine.pierAllowed(it, river, clearance) })
        assertEquals("the channel is spanned", 18_501, Engine.longestSpan(piers, river))
        assertEquals(emptyList<Long>(), Engine.piers(river, 0, clearance))
    }

    // Layers

    @Test
    fun layersStackFromRiverBedToBarrier() {
        assertEquals(emptyList<String>(), Checker.layerProblems())
        val flat = Layer.entries.filter { it.isFlat }
        assertEquals(listOf(Layer.RIVER_BED, Layer.GROUND_PLAIN, Layer.FIELD_PARCEL, Layer.BUND_AND_CANAL), flat)
        assertTrue(Layer.RIVER_BED.liftCentimetres < 0)
        assertEquals(0, Layer.GROUND_PLAIN.liftCentimetres)
        assertEquals(Layer.BARRIER, Layer.entries.last())
        assertTrue(Layer.PIER_SHAFT < Layer.DECK)
    }

    // The checker catches what breaks

    private fun Spec.biome(index: Int, change: (Profile) -> Profile) =
        copy(biomes = biomes.mapIndexed { i, profile -> if (i == index) change(profile) else profile })

    @Test
    fun checkerCatchesBrokenRules() {
        fun assertCaught(needle: String, change: (Spec) -> Spec) {
            val found = Checker.problems(change(spec))
            assertTrue("$needle not in $found", found.any { needle in it })
        }
        assertCaught("viaduct setback") { it.copy(clearance = clearance.copy(viaductTallTreeSetbackCentimetres = 599)) }
        assertCaught("at-grade setback") { it.copy(clearance = clearance.copy(atGradeSetbackCentimetres = 799)) }
        assertCaught("least area") { it.copy(parcels = rules.copy(minimumAreaSquareMetres = 399)) }
        assertCaught("corners outside") { it.copy(parcels = rules.copy(maximumVertices = 17)) }
        assertCaught("inset") { it.copy(parcels = rules.copy(minimumInsetCentimetres = 100)) }
        assertCaught("inset") { it.copy(parcels = rules.copy(maximumInsetCentimetres = 250)) }
        assertCaught("near") { it.copy(budget = budget.copy(farTriangleBudget = 30_000)) }
        assertCaught("Int16") { it.copy(budget = budget.copy(chunkSideMetres = 4000)) }
        assertCaught("2 profiles") { it.copy(biomes = it.biomes + it.biomes[0]) }
        assertCaught("0 profiles") { it.copy(biomes = it.biomes.dropLast(1)) }
        assertCaught("cover sums to 101") { s -> s.biome(0) { it.copy(cover = it.cover.copy(field = it.cover.field + 1)) } }
        assertCaught("trees sum to 99") { s -> s.biome(1) { it.copy(trees = it.trees.copy(bamboo = it.trees.bamboo - 1)) } }
        assertCaught("outside Taiwan") { s -> s.biome(0) { it.copy(regions = listOf(Region.TAIWAN, Region.FUKUOKA)) } }
        assertCaught("outside Japan") { s -> s.biome(2) { it.copy(regions = listOf(Region.TAIWAN)) } }
        assertCaught("two crops") { s -> s.biome(1) { it.copy(calendar = Calendar.JAPAN_SINGLE_RICE) } }
        assertCaught("one crop") { s -> s.biome(3) { it.copy(calendar = Calendar.TAIWAN_DOUBLE_RICE) } }
        assertCaught("barrier") { s -> s.biome(1) { it.copy(barrierHeightCentimetres = 200) } }
        assertCaught("barrier") { s -> s.biome(2) { it.copy(barrierHeightCentimetres = 0) } }
        assertCaught("pier spacing") { s -> s.biome(0) { it.copy(pierSpacingCentimetres = 100) } }
        assertCaught("viaduct and tunnel") { s -> s.biome(4) { it.copy(viaductPercent = 60) } }
        assertCaught("tea rows") { s ->
            s.biome(2) { it.copy(trees = it.trees.copy(teaRow = 0, broadleaf = it.trees.broadleaf + 25)) }
        }
    }

    @Test
    fun checkerCatchesBrokenCalendars() {
        val good = Calendar.JAPAN_SINGLE_RICE.monthWeights
        fun month(index: Int, vararg row: Long) = good.mapIndexed { i, usual -> if (i == index) row.toList() else usual }
        fun caught(table: List<List<Long>>, needle: String) {
            val found = Checker.calendarProblems("test", table)
            assertTrue("$needle not in $found", found.any { needle in it })
        }
        caught(good.dropLast(1), "11 months")
        caught(month(4, 55, 25, 5, 0, 0, 0, 15), "7 tones")
        caught(month(6, 0, 10, 49, 40, 0, 0, 0, 0), "sums to 99")
        caught(month(0, 0, 0, 0, 0, 0, 0, 100, 0), "one tone only")
        caught(month(0, 0, 0, 0, 0, 0, 5, 95, 0), "over 90")
        caught(good.map { it.take(6) + (it[6] + it[7]) + 0L }, "never used")
    }

    // Android: what iOS's cases do not reach

    @Test
    fun halfACentimetreIsRoundedAwayFromZeroAsSwiftDoes() {
        // Edges of 3-4-5 triangles put a corner half the distance to the side.
        val leaning = listOf(Point(0, 0), Point(5000, 0), Point(8000, 4000), Point(3000, 4000))
        assertEquals(listOf(Point(6, 3), Point(4998, 3), Point(7994, 3997), Point(3002, 3997)), Engine.inset(leaning, 3, 3))
        assertEquals(listOf(Point(2, 1), Point(4999, 1), Point(7998, 3999), Point(3001, 3999)), Engine.inset(leaning, 1, 3))
    }

    @Test
    fun onlyAStraightCornerGoesUnderTheCap() {
        // The second corner stands half a square centimetre off the edge.
        val outline = listOf(Point(0, 0), Point(1, 0), Point(2, 1), Point(2, 2000), Point(-2000, 2000))
        assertEquals(outline, Engine.simplify(outline, 16))
        assertEquals(outline - Point(1, 0), Engine.simplify(outline, 4))
    }

    /** What the Swift engine answers too: the corner that goes leaves a bow tie of no area. */
    @Test
    fun anOutlineSimplifiedToNoAreaIsDegenerate() {
        val outline = listOf(Point(1000, 0), Point(3000, 0), Point(0, 3000), Point(2000, 3000), Point(1000, 1000))
        assertTrue(Engine.doubledArea(outline) > 0)
        val loose = rules.copy(minimumAreaSquareMetres = 0, maximumVertices = 4)
        assertEquals(Outcome.Degenerate, Engine.quantize(outline, 1uL, loose))
    }

    @Test
    fun aDrawOutsideTheWeightsTakesTheLastToneInUse() {
        assertEquals(Tone.LUSH_GREEN, Engine.tone(99, listOf(10, 20, 30, 0)))
        assertEquals(Tone.PLOUGHED_SOIL, Engine.tone(0, listOf(0, 0, 0)))
        assertEquals("a ninth column has no tone", Tone.PLOUGHED_SOIL, Engine.tone(50, List(8) { 0L } + 100L))
        assertEquals(Tone.FLOODED_MIRROR, Engine.tone(9, listOf(10, 20, 30, 0)))
        assertEquals(Tone.SEEDLING_GREEN, Engine.tone(10, listOf(10, 20, 30, 0)))
    }

    @Test
    fun layersOutOfOrderAreCaught() {
        assertEquals(
            listOf("layers: riverBed not above groundPlain"),
            Checker.layerProblems(listOf(Layer.GROUND_PLAIN, Layer.RIVER_BED, Layer.BARRIER)),
        )
        assertEquals(listOf("layers: fieldParcel not above fieldParcel"), Checker.layerProblems(listOf(Layer.FIELD_PARCEL, Layer.FIELD_PARCEL)))
        assertEquals(emptyList<String>(), Checker.layerProblems(listOf(Layer.BARRIER)))
    }

    // Android: the Swift files say the same

    private fun repository(path: String) = StringsAndWiringTestSources.repositoryFile(path).readText()

    private fun swift(path: String) = repository(path).replace(Regex("//.*"), "")

    private val specSwift = swift("Sources/GamePresentation/Map3DCorridorLandscapeSpec.swift")
    private val engineSwift = swift("Sources/GamePresentation/Map3DCorridorLandscapeEngine.swift")
    private val regionSwift = Regex("""(?ms)^public enum RegionID\b.*?^}""")
        .find(swift("Sources/GameCore/World/MultiRegionContracts.swift"))!!.value
    private val groundSwift = Regex("""(?ms)^ {4}public enum GroundKind\b.*?^$""")
        .find(swift("Sources/GamePresentation/Map3DKit/Map3DPalette.swift"))!!.value + "    }\n"

    /** `bareGround` or `jp-kansai` as Kotlin writes an enum's entry: `BARE_GROUND`, `JP_KANSAI`. */
    private fun kotlinName(swift: String) = swift.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").replace('-', '_').uppercase()

    /** The enum's name in Swift: its saved name, or its case's. */
    private fun swiftName(value: Enum<*>): String = when (value) {
        is Tone -> value.caseName
        is Layer -> value.caseName
        else -> value.javaClass.getMethod("getRawValue").invoke(value) as String
    }

    @Test
    fun everyIosCaseIsHereByItsName() {
        val ios = Regex("""func test(\w+)\(""").findAll(repository("Tests/GamePresentationTests/Map3DCorridorLandscapeTests.swift"))
            .map { found -> found.groupValues[1].replaceFirstChar { it.lowercase() } }.toList()
        val here = javaClass.methods.filter { it.isAnnotationPresent(Test::class.java) }.map { it.name }
        assertEquals(36, ios.size)
        assertEquals(emptyList<String>(), ios - here.toSet())
    }

    private val enums: Map<String, List<Enum<*>>> = mapOf(
        "Map3DCorridorBiome" to Biome.entries, "Map3DCorridorTreeKind" to TreeKind.entries, "Map3DCorridorNoiseBarrier" to Barrier.entries,
        "Map3DCorridorBankStyle" to Map3DCorridorBankStyle.entries, "Map3DCorridorOrchardCrop" to Crop.entries,
        "Map3DCorridorSeason" to Season.entries, "Map3DCorridorParcelTone" to Tone.entries, "Map3DCorridorCropCalendar" to Calendar.entries,
        "Map3DCorridorChunkMode" to Map3DCorridorChunkMode.entries, "Map3DCorridorTrackForm" to Form.entries,
        "Map3DCorridorLayer" to Layer.entries, "Map3DCorridorClearanceVerdict" to Verdict.entries,
        "RegionID" to Region.entries, "GroundKind" to Ground.entries,
    )

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        val declared = Regex("""(?ms)^( *)public enum (\w+): [^{\n]*\bCaseIterable\b[^{\n]*\{\n.*?^\1}""")
            .findAll(listOf(specSwift, engineSwift, regionSwift, groundSwift).joinToString("\n")).associate { found ->
                // One step in from the enum: the `case .x` of a switch lies deeper.
                val cases = Regex("(?m)^${found.groupValues[1]} {4}case (\\w.*)$").findAll(found.value).map { it.groupValues[1] }.toList()
                found.groupValues[2] to cases.flatMap { it.trim().split(", ") }
                    .map { Regex("\"(.+)\"").find(it)?.groupValues?.get(1) ?: it.substringBefore(" =") }
            }
        assertEquals(
            declared.mapValues { (_, cases) -> cases.map { it to kotlinName(it) } },
            enums.mapValues { (_, entries) -> entries.map { swiftName(it) to it.name } },
        )
    }

    /** What the Swift property [name] of [type] says for each case, from its `switch`. */
    private fun swiftSwitch(source: String, type: String, name: String): Map<String, String> {
        val owner = Regex("""(?ms)^(?:public enum|extension) $type\b.*?^}""").findAll(source).map { it.value }.first { "var $name:" in it }
        val body = Regex("""(?s)var $name: [^{]+\{\n\s*switch self \{\n(.*?)\n {8}}""").find(owner)!!.groupValues[1]
        val rows = Regex("""(?m)^ *(?:case (.+)|(default)): (.+)$""").findAll(body).flatMap { row ->
            row.groupValues[1].split(", ").map { (it.removePrefix(".").ifEmpty { "default" }) to row.groupValues[3].removePrefix(".") }
        }.toMap()
        return enums.getValue(type).associate {
            val case = if (it is Region) it.rawValue.replace(Regex("-(.)")) { dash -> dash.groupValues[1].uppercase() } else swiftName(it)
            swiftName(it) to (rows[case] ?: rows.getValue("default"))
        }
    }

    @Test
    fun everySwiftSwitchGivesTheSameValue() {
        fun tones(name: String) = swiftSwitch(specSwift, "Map3DCorridorParcelTone", name)
        fun layers(name: String) = swiftSwitch(specSwift, "Map3DCorridorLayer", name)
        assertEquals(tones("groundKind"), Tone.entries.associate { it.caseName to it.groundKind.rawValue })
        assertEquals(tones("shadeStep"), Tone.entries.associate { it.caseName to "${it.shadeStep}" })
        assertEquals(layers("isFlat"), Layer.entries.associate { it.caseName to "${it.isFlat}" })
        assertEquals(layers("liftCentimetres"), Layer.entries.associate { it.caseName to "${it.liftCentimetres}" })
        assertEquals(swiftSwitch(engineSwift, "Map3DCorridorBiome", "isTaiwan"), Biome.entries.associate { it.rawValue to "${it.isTaiwan}" })
        assertEquals(swiftSwitch(regionSwift, "RegionID", "isJapanRegion"), Region.entries.associate { it.rawValue to "${it.isJapanRegion}" })
        val elevated = Regex("""var isElevated: Bool \{ self == \.(\w+) \|\| self == \.(\w+) }""").find(specSwift)!!.groupValues.drop(1)
        assertEquals(elevated, Form.entries.filter { it.isElevated }.map { it.rawValue })
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        val declared = Regex("""static let (\w+)(?:: UInt64)? = (\d[\w.]*)\n""").findAll(specSwift + engineSwift)
            .associate { it.groupValues[1] to it.groupValues[2] }
        val here = mapOf(
            "floorAreaSquareMetres" to "${Map3DCorridorParcelRules.FLOOR_AREA_SQUARE_METRES}",
            "ceilingVertices" to "${Map3DCorridorParcelRules.CEILING_VERTICES}",
            "insetRangeCentimetres" to Map3DCorridorParcelRules.INSET_RANGE_CENTIMETRES.let { "${it.first}...${it.last}" },
            "floorViaductTallTreeSetbackCentimetres" to "${Map3DCorridorClearance.FLOOR_VIADUCT_TALL_TREE_SETBACK_CENTIMETRES}",
            "floorAtGradeSetbackCentimetres" to "${Map3DCorridorClearance.FLOOR_AT_GRADE_SETBACK_CENTIMETRES}",
            "minimumFlatGapCentimetres" to "${Layer.MINIMUM_FLAT_GAP_CENTIMETRES}",
            "toneSalt" to "0x${Engine.TONE_SALT.toString(16)}",
            "insetSalt" to "0x${Engine.INSET_SALT.toString(16)}",
        )
        assertEquals(here, declared.mapValues { it.value.replace("_", "").lowercase() })
        val tables = listOf("taiwanDoubleRiceWeights", "japanSingleRiceWeights", "standard")
        val count = Regex("""\bstatic let\b""").findAll(specSwift + engineSwift).count()
        assertEquals("a declaration this test cannot read", count, declared.size + tables.size)
    }

    @Test
    fun bothSwiftCalendarsAreTheSameMonthByMonth() {
        for (calendar in Calendar.entries) {
            val table = Regex("""(?s)static let ${calendar.rawValue}Weights: \[\[Int]] = \[\n(.*?)\n {4}]""").find(specSwift)!!.groupValues[1]
            assertEquals(table.trimIndent().lines().map { it.removeSuffix(",") }, calendar.monthWeights.map { "$it" })
        }
    }

    /** A Kotlin value written out as Swift, field by field in order. */
    private fun swiftLiteral(value: Any): String = when (value) {
        is Long -> "$value"
        is List<*> -> value.joinToString(",", "[", "]") { swiftLiteral(it!!) }
        is Region -> "." + value.rawValue.replace(Regex("-(.)")) { it.groupValues[1].uppercase() }
        is Enum<*> -> "." + swiftName(value)
        else -> fields(value.javaClass).joinToString(",", value.javaClass.simpleName + "(", ")") { "${it.name}:${swiftLiteral(it.get(value)!!)}" }
    }

    private fun fields(type: Class<*>) = type.declaredFields
        .filter { !it.isSynthetic && !Modifier.isStatic(it.modifiers) }.onEach { it.isAccessible = true }

    @Test
    fun theStandardSpecificationIsTheSameFieldByField() {
        val standard = Regex("""(?s)static let standard = (.*?\n {4}\))""").find(specSwift)!!.groupValues[1]
            .replace(Regex("\\s+"), "").replace(Regex("""(?<=\d)_(?=\d)"""), "").replace(",]", "]")
        assertEquals(standard.replace("Map3DCorridorBiomeProfile", "\n"), swiftLiteral(spec).replace("Map3DCorridorBiomeProfile", "\n"))
    }

    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val declared = Regex("""(?ms)^public struct (\w+)[^{]*\{(.*?)^}""").findAll(specSwift + engineSwift).associate { found ->
            found.groupValues[1] to Regex("""(?m)^ {4}public var (\w+): ([^{\n]+)$""").findAll(found.groupValues[2]).map {
                val type = it.groupValues[2].trim()
                it.groupValues[1] to if (type.startsWith("[")) "List" else type.replace(Regex("^U?Int(64)?$"), "long")
            }.toList()
        }
        val here = listOf(
            Map3DCorridorTreeMix::class, Map3DCorridorCoverMix::class, Profile::class, Map3DCorridorParcelRules::class,
            Map3DCorridorChunkBudget::class, Map3DCorridorClearance::class, Map3DCorridorRiverSection::class, Spec::class,
            Point::class, Map3DCorridorParcel::class, Map3DCorridorChunkEstimate::class,
        ).associate { type -> type.java.simpleName to fields(type.java).map { it.name to it.type.simpleName } }
        assertEquals(declared, here)
    }

    /**
     * The rules are in Swift's functions, which no table shows. Each one's FNV-1a
     * without comments and white space, in the files' order: when one differs, iOS
     * changed it. Carry the change over to Kotlin, work out [swiftAnswers] again
     * (decision 2052 §4) and only then write the new number here.
     */
    private val swiftFunctions = """
        share 12ed6a4705fe4880
        total e48f41c77d06d141
        total c88edf96774b6bd0
        init 5e8dc81ac8f65689
        groundKind 7f2a4244096ee70
        shadeStep 1949c7b371c2d1ec
        monthWeights 76be0eb96d0d3acd
        monthIndex 322cc02b41db7ef1
        weights a9da62744b05b0c5
        isElevated ce7764f8be0393dc
        isFlat a19762cafed4b478
        liftCentimetres cafd5b815eeff30e
        profile 7b43b27d949b3a95
        parcel 7ef6ca1d5b10a55c
        isTaiwan f474a6a61bba9380
        mix efd6b40be0928908
        parcelSeed ec36cf9a9cef968
        tone 329754ed52ac1b8d
        toneCounts 27f7942cd507fb82
        doubledArea cb091d8679d5f8cd
        cornerWeight 86b216f7533a856b
        distinctCorners 18ec36e78279412d
        simplify cdae85107fe66947
        insetCentimetres 4f0c44fc2e7ff5c3
        inset e52055566bbf64ba
        quantize b51c788a4af2f0b4
        estimate 2a0bcda15cc0924a
        estimate fe60ff8be5ea5e83
        estimate 3f392b448610957d
        verdict 2b39ad63f0ff271f
        pierAllowed 971c82cea5b229e0
        piers 4f3d64ec45f6de55
        longestSpan f473144320f9c4c6
        problems b65dbe7960c98756
        calendarProblems b92a7558ab19e271
        layerProblems f947161a8da96b11
        profileProblems a19c14e0a79749fb
    """.trimIndent()

    @Test
    fun everySwiftFunctionIsTheOneThisWasPortedFrom() {
        val source = specSwift + engineSwift
        val header = """(?:func (\w+)\([^{]*|var (\w+): [^{\n]*|(init)\(month[^{]*)"""
        val functions = Regex("""(?ms)^ {4}(?:public )?(?:static )?$header\{(?:[^\n]*}|\n.*?\n {4}})$""").findAll(source)
            .map { found -> found.groupValues.drop(1).first { it.isNotEmpty() } to fnv(found.value.replace(Regex("\\s+"), "")) }.toList()
        val counted = Regex("""\bfunc \w+\(|\bvar \w+: [^{\n]*\{|\binit\(month""").findAll(source).count()
        assertEquals("a function this test cannot read", counted, functions.size)
        assertEquals(
            "iOS changed a rule: port it, then update this lock (decision 2052 §4)",
            swiftFunctions, functions.joinToString("\n") { "${it.first} ${it.second}" },
        )
    }

    private fun fnv(text: String): String = Map3DNightTunnelFacadeEngine.fnv1a64(text).toString(16)

    // Android: the Swift engine's own answers

    /**
     * What the Swift engine answered: how many questions of each kind, asked from
     * a generator started at 2052, and the FNV-1a of the answers' lines. Worked out
     * by running the Swift files with the program in decision 2052 §4, not by this
     * code. The questions below are that program's, draw for draw.
     */
    private val swiftAnswers = listOf(
        Triple("parcels", 20_000, "c3ebf9027e67c2eb"),
        Triple("tones", 20_000, "65dfc123d255bd3b"),
        Triple("chunks", 15_000, "26aadd237b7f7d49"),
        Triple("verdicts", 20_000, "15a67155aaafa64f"),
        Triple("rivers", 15_000, "438206049dbaa7cc"),
        Triple("checks", 10_000, "16966d1e0198db09"),
    )

    @Test
    fun answersAHundredThousandRandomQuestionsAsSwiftDoes() {
        val questions = mapOf<String, (Random) -> String>(
            "parcels" to ::parcels, "tones" to ::tones, "chunks" to ::chunks, "verdicts" to ::verdicts, "rivers" to ::rivers, "checks" to ::checks,
        )
        val answers = swiftAnswers.map { (name, count, _) ->
            val random = Random()
            Triple(name, count, fnv(buildString { repeat(count) { append(questions.getValue(name)(random)).append('\n') } }))
        }
        assertEquals(swiftAnswers, answers)
    }

    private class Random {
        private var state = 2052uL

        fun next(bound: Long): Long {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toLong()
        }

        fun <T> one(of: List<T>): T = of[next(of.size.toLong()).toInt()]

        /** [usual], or once in twelve one of [odd]. */
        fun <T> pick(usual: T, odd: List<T>): T = if (next(12) == 0L) one(odd) else usual

        fun pick(usual: Long, vararg odd: Long): Long = pick(usual, odd.toList())
    }

    private fun text(points: List<Point>?) = points?.joinToString(" ") { "${it.x},${it.z}" } ?: "none"

    private fun outline(r: Random): List<Point> {
        val shape = when (r.next(6)) {
            0L -> {
                val w = 100 * r.next(80) + r.next(3)
                rectangle(w, 100 * r.next(80) + r.next(3))
            }
            1L -> {
                // 3-4-5 edges: the inset falls on half a centimetre.
                val a = 500 + r.next(6_000)
                val k = 100 + r.next(1_500)
                listOf(Point(0, 0), Point(a, 0), Point(a + 3 * k, 4 * k), Point(3 * k, 4 * k))
            }
            2L -> {
                val w = 5_000 + r.next(40_000)
                rectangle(w, 200 + r.next(600))
            }
            else -> {
                val w = 1_000 + r.next(9_000)
                val d = 1_000 + r.next(9_000)
                val n = 3 + r.next(38)
                val jitter = r.one(listOf(0L, 50L, 800L))
                val step = 2 * (w + d) / n
                (0 until n).map { i ->
                    val at = i * step + r.next(step)
                    val x = if (at < w) at else if (at < w + d) w else if (at < 2 * w + d) 2 * w + d - at else 0
                    val z = if (at < w) 0 else if (at < w + d) at - w else if (at < 2 * w + d) d else 2 * (w + d) - at
                    val jitterX = r.next(2 * jitter + 1) - jitter
                    Point(x + jitterX, z + r.next(2 * jitter + 1) - jitter)
                }
            }
        }
        val dx = (r.next(3) - 1) * r.next(100_000_000)
        val dz = (r.next(3) - 1) * r.next(100_000_000)
        var points = shape.map { Point(it.x + dx, it.z + dz) }
        if (r.next(3) == 0L) points = points.reversed()
        if (r.next(4) == 0L) {
            val i = r.next(points.size.toLong()).toInt()
            points = points.take(i + 1) + points.drop(i)
            points = points + points[0]
        }
        if (r.next(40) == 0L) points = points.take(r.next(4).toInt())
        return points
    }

    private fun parcels(r: Random): String {
        val points = outline(r)
        val seed = Engine.mix(r.next(1_000_000).toULong())
        val rules = if (r.next(2) == 0L) {
            Map3DCorridorParcelRules(200 * r.next(5), r.next(20), r.next(400), r.next(400), r.next(6))
        } else {
            rules
        }
        val distance = r.next(500) - 20
        val miter = r.next(6) - 1
        val corners = r.next(24)
        val outcome = when (val outcome = Engine.quantize(points, seed, rules)) {
            is Outcome.Kept -> outcome.parcel.let {
                "kept ${it.seed} ${it.insetCentimetres} ${it.areaSquareMetres} ${text(it.outline)} / ${text(it.inset)}"
            }
            is Outcome.TooSmall -> "tooSmall ${outcome.areaSquareMetres}"
            Outcome.Degenerate -> "degenerate"
            Outcome.CollapsedByInset -> "collapsedByInset"
        }
        return "$outcome | ${Engine.doubledArea(points)} | ${text(Engine.simplify(points, corners))}" +
            " | ${text(Engine.inset(points, distance, miter))}"
    }

    private fun tones(r: Random): String {
        val column = r.next(2_001) - 1_000
        val row = r.next(2_001) - 1_000
        val index = r.next(1_000_000)
        val month = if (r.next(4) == 0L) r.next(2_000_000_001) - 1_000_000_000 else r.next(49) - 18
        val calendar = r.one(Calendar.entries)
        val seeds = List(1 + r.next(6).toInt()) { Engine.parcelSeed(column, row, index + it) }
        val bund = Engine.insetCentimetres(seeds[0], rules)
        return "${seeds[0]} $bund ${Engine.tone(seeds[0], month, calendar).caseName}" +
            " ${Engine.toneCounts(seeds, month, calendar)} ${Season.of(month).rawValue}"
    }

    private fun chunks(r: Random): String {
        val count = r.next(1_400) - 100
        val vertices = r.next(16_000) - 100
        val average = r.next(24) - 3
        var limits = budget
        if (r.next(2) == 0L) {
            // The limits a step from the answer.
            val e = Engine.estimate(count, vertices, limits)
            limits = limits.copy(
                byteBudget = e.encodedBytes + r.next(4) - 1,
                nearTriangleBudget = e.nearTriangles + r.next(4) - 1,
                farTriangleBudget = e.farTriangles + r.next(3) - 1,
            )
        }
        if (r.next(4) == 0L) limits = limits.copy(chunkHeaderBytes = r.next(64), parcelHeaderBytes = r.next(16), vertexBytes = r.next(8))
        val list = List(r.next(5).toInt()) { Map3DCorridorParcel(0uL, List(r.next(17).toInt()) { Point(0, 0) }, emptyList(), 0, 0) }
        return listOf(Engine.estimate(count, vertices, limits), Engine.estimateAverage(count, average, limits), Engine.estimate(list, limits))
            .joinToString(" | ") {
                "${it.parcelCount} ${it.vertexCount} ${it.encodedBytes} ${it.nearTriangles} ${it.farTriangles} ${it.mode.rawValue}"
            }
    }

    private fun clearance(r: Random): Map3DCorridorClearance =
        if (r.next(2) == 0L) {
            clearance
        } else {
            Map3DCorridorClearance(r.next(1_500), r.next(1_500), r.next(300), r.next(600), r.next(2_000) - 100, r.next(1_000) - 100)
        }

    private fun verdicts(r: Random): String {
        val c = clearance(r)
        val form = r.one(Form.entries)
        val crown = r.next(500) - 60
        val soffit = r.next(2_500)
        val height = if (r.next(2) == 0L) soffit - c.underDeckHeadroomCentimetres + r.next(5) - 2 else r.next(3_000)
        val kind = r.one(TreeKind.entries)
        val planting = if (r.next(3) == 0L) Planting.Parcel else Planting.Tree(kind, height, crown)
        val lateral = when (r.next(4)) {
            0L -> c.atGradeSetbackCentimetres + r.next(5) - 2
            1L -> c.atGradeSetbackCentimetres + max(0, crown) + r.next(5) - 2
            2L -> c.viaductTallTreeSetbackCentimetres + max(0, crown) + r.next(5) - 2
            else -> r.next(2_500)
        }
        val pier = if (r.next(3) == 0L) null else if (r.next(2) == 0L) c.pierClearRadiusCentimetres + r.next(5) - 2 else r.next(3_000)
        val left = r.next(2) == 0L
        val behind = r.next(2) == 0L
        val verdict = Engine.verdict(planting, if (left) -lateral else lateral, form, c, soffit, pier?.let { if (behind) -it else it })
        return "${verdict.rawValue} ${Engine.verdict(planting, lateral, form, c).rawValue}"
    }

    private fun rivers(r: Random): String {
        val c = clearance(r)
        val width = r.next(150_000)
        val from = r.next(width + 1)
        val to = from + r.next(30_000) - 500
        val river = Map3DCorridorRiverSection(width, from, to, r.one(Map3DCorridorBankStyle.entries))
        val near = r.one(
            listOf(
                c.revetmentBermCentimetres, width - c.revetmentBermCentimetres,
                from - c.channelMarginCentimetres, to + c.channelMarginCentimetres, r.next(width + 1),
            ),
        )
        val at = near + r.next(5) - 2
        val spacing = if (r.next(20) == 0L) -r.next(3) else 800 + r.next(6_000)
        val piers = Engine.piers(river, spacing, c)
        return "${Engine.pierAllowed(at, river, c)} $piers ${Engine.longestSpan(piers.reversed(), river)}"
    }

    private fun profile(usual: Profile, r: Random): Profile {
        val biome = r.pick(usual.biome, Biome.entries)
        val regions = r.pick(
            usual.regions, listOf(emptyList<Region>()) + Region.entries.map { listOf(it) } + listOf(listOf(Region.TAIWAN, Region.FUKUOKA)),
        )
        val calendar = r.pick(usual.calendar, Calendar.entries)
        val cover = usual.cover.run {
            Map3DCorridorCoverMix(
                r.pick(field, -1, 0, field + 1), r.pick(orchard, -1, orchard + 1), r.pick(forest, -1, forest - 1),
                r.pick(urban, -1, urban - 1), r.pick(river, -1, river + 1),
            )
        }
        val trees = usual.trees.run {
            Map3DCorridorTreeMix(
                r.pick(conifer, -1, conifer + 1), r.pick(broadleaf, -1, broadleaf - 1), r.pick(bamboo, -1, bamboo + 1), r.pick(teaRow, -1, 0, 4, 5),
            )
        }
        val crop = r.pick(usual.orchardCrop, Crop.entries)
        val terraced = r.pick(usual.terracedFieldPercent, -1, 0, 100, 101)
        val spacing = r.pick(usual.pierSpacingCentimetres, 499, 500, 6_000, 6_001)
        val viaduct = r.pick(usual.viaductPercent, -1, 0, 100 - usual.tunnelPercent, 101 - usual.tunnelPercent)
        val tunnel = r.pick(usual.tunnelPercent, -1, 0, 100 - viaduct, 101 - viaduct)
        return Profile(
            biome, regions, calendar, cover, trees, crop, terraced, spacing, viaduct, tunnel,
            noiseBarrier = r.pick(usual.noiseBarrier, Barrier.entries),
            barrierHeightCentimetres = r.pick(usual.barrierHeightCentimetres, -1, 0, 1, 99, 100, 400, 401),
            riverSandbarPercent = r.pick(usual.riverSandbarPercent, -1, 0, 100, 101),
            bankStyle = usual.bankStyle,
            hillReliefMetres = r.pick(usual.hillReliefMetres, -1, 0),
            windbreakSpacingMetres = r.pick(usual.windbreakSpacingMetres, -1, 0),
        )
    }

    private fun table(r: Random): List<List<Long>> {
        val table = r.one(Calendar.entries).monthWeights.map { it.toMutableList() }.toMutableList()
        repeat(r.next(4).toInt()) {
            val month = r.next(table.size.toLong()).toInt()
            val tone = r.next(8).toInt()
            when (r.next(7)) {
                0L -> table.removeAt(month)
                1L -> table.add(table[month].toMutableList())
                2L -> table[month].removeAt(table[month].size - 1)
                3L -> table[month] = MutableList(8) { if (it == tone) 100 else 0 }
                4L -> table[month] = MutableList(8) { if (it == tone) 90 + r.next(2) else if (it == (tone + 1) % 8) 10 else 0 }
                5L -> table.forEach { row -> if (tone < row.size) row[tone] = 0 }
                else -> if (tone < table[month].size) table[month][tone] = r.one(listOf(-1L, 0L, 1L, 100L, 101L))
            }
        }
        return table
    }

    private fun checks(r: Random): String {
        val parcels = rules.run {
            Map3DCorridorParcelRules(
                r.pick(minimumAreaSquareMetres, 399, 401), r.pick(maximumVertices, 2, 3, 17), r.pick(minimumInsetCentimetres, 119, 200, 201),
                r.pick(maximumInsetCentimetres, 119, 120, 201), r.pick(miterLimit, 0, 1, 4, 5),
            )
        }
        val budget = budget.run {
            Map3DCorridorChunkBudget(
                r.pick(chunkSideMetres, -1, 0, 1, 3_276, 3_277), r.pick(nearTriangleBudget, 6_000, 6_001),
                r.pick(farTriangleBudget, 0, 1, 24_000), r.pick(byteBudget, 16, 17), r.pick(chunkHeaderBytes, 49_151, 49_152),
                r.pick(parcelHeaderBytes, 0, 1), r.pick(vertexBytes, 3, 5),
            )
        }
        val clearance = clearance.run {
            Map3DCorridorClearance(
                r.pick(viaductTallTreeSetbackCentimetres, 599, 600), r.pick(atGradeSetbackCentimetres, 799, 801),
                r.pick(underDeckHeadroomCentimetres, 0, 1), r.pick(pierClearRadiusCentimetres, 0, 1),
                r.pick(revetmentBermCentimetres, 0, 1), r.pick(channelMarginCentimetres, -1, 0),
            )
        }
        val biomes = spec.biomes.toMutableList()
        val i = r.next(6).toInt()
        biomes[i] = profile(biomes[i], r)
        if (r.next(12) == 0L) biomes.removeAt(r.next(6).toInt())
        val changed = Spec(parcels, budget, clearance, biomes)
        val found = r.one(Biome.entries)
        return "${Checker.problems(changed).joinToString("; ")} | ${Checker.calendarProblems("T", table(r)).joinToString("; ")}" +
            " | ${changed.profile(found)?.pierSpacingCentimetres ?: -1}"
    }

    @Test
    fun bothFilesArePlainKotlin() {
        for (name in listOf("Map3DCorridorLandscapeSpec.kt", "Map3DCorridorLandscapeEngine.kt")) {
            val code = StringsAndWiringTestSources.source(name)
                .replace(Regex("""/\*.*?\*/""", RegexOption.DOT_MATCHES_ALL), "").replace(Regex("//.*"), "")
            val imports = Regex("""(?m)^import (.+)$""").findAll(code).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it.startsWith("kotlin.math.") })
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java|javax)\.""").containsMatchIn(code))
            assertFalse("$name writes a colour", Regex("""0x[0-9A-Fa-f]{6}\b|\brgb\b""").containsMatchIn(code))
        }
    }
}
