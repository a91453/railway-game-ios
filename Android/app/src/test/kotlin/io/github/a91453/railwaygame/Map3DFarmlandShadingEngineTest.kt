package io.github.a91453.railwaygame

import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.EVERGREEN_TEA
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.FLOODED_TRANSPLANT
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.FLOWER_BLOOM
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.GOLDEN_HARVEST
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.GROWING_GREEN
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.ORCHARD_CANOPY
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.STORED_WATER_FALLOW
import io.github.a91453.railwaygame.TaiwanFarmlandSeasonStage.TILLED_FALLOW
import io.github.a91453.railwaygame.TaiwanFarmlandZone.EAST_RIFT_AND_FOOTHILL_TERRACE
import io.github.a91453.railwaygame.TaiwanFarmlandZone.LANYANG_SINGLE_CROP_PLAIN
import io.github.a91453.railwaygame.TaiwanFarmlandZone.WESTERN_DOUBLE_CROP_PLAIN
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import io.github.a91453.railwaygame.FarmlandExclusionRules as Rules
import io.github.a91453.railwaygame.Map3DFarmlandShadingEngine as Engine
import io.github.a91453.railwaygame.Map3DFarmlandShadingSpec as Spec

/**
 * Decision 2055: the Android copy of iOS's decision 1498. First iOS's own cases
 * (`Tests/GamePresentationTests/Map3DFarmlandShadingTests.swift`) with the same
 * numbers, then Android's: the Swift files read as text and held to the Kotlin
 * ones, and checksums of what the Swift engine answers to every parcel there can
 * be and to 80,000 random questions.
 */
class Map3DFarmlandShadingEngineTest {
    private fun parcel(seed: Int = 1, band: Int = 3, crop: Int = 0, month: Int, area: Int = 3_000): FTWFieldParcel =
        FTWFieldParcel.of(seed, band, crop, month, area)!!

    private fun chunkParcel(
        id: Long, band: Int = 3, vertices: Int = 8, footprint: Rules.Footprint = Rules.Footprint.OPEN,
        rightOfWay: Rules.RightOfWay? = null, edge: Double = Double.POSITIVE_INFINITY,
    ) = FarmlandChunkParcel(id, band, vertices, footprint, rightOfWay, edge)

    /** Every combination of region, seed, band, crop hint and month. */
    private fun everyAppearance(): List<FarmlandMaterialAppearance> = buildList {
        for (zone in TaiwanFarmlandZone.entries) for (seed in Spec.COLOR_SEED_RANGE) for (band in Spec.CONFIDENCE_BAND_RANGE) {
            for (crop in 0..4) for (month in Spec.MONTH_RANGE) add(Engine.appearance(zone, parcel(seed, band, crop, month)))
        }
    }

    // iOS's cases: the record

    @Test
    fun fieldsRecordRangesAreChecked() {
        assertNotNull(FTWFieldParcel.of(15, 3, 15, 12, 1))
        assertNotNull(FTWFieldParcel.of(0, 0, 0, 1, 1))
        assertNull(FTWFieldParcel.of(16, 0, 0, 1, 1))
        assertNull(FTWFieldParcel.of(-1, 0, 0, 1, 1))
        assertNull(FTWFieldParcel.of(0, 4, 0, 1, 1))
        assertNull(FTWFieldParcel.of(0, 0, 16, 1, 1))
        assertNull(FTWFieldParcel.of(0, 0, 0, 0, 1))
        assertNull(FTWFieldParcel.of(0, 0, 0, 13, 1))
        assertNull(FTWFieldParcel.of(0, 0, 0, 1, 0))
    }

    @Test
    fun cropHints() {
        assertEquals(TaiwanFarmlandCrop.PADDY, TaiwanFarmlandCrop.fromCropHint(0))
        assertEquals(TaiwanFarmlandCrop.TEA, TaiwanFarmlandCrop.fromCropHint(1))
        assertEquals(TaiwanFarmlandCrop.ORCHARD, TaiwanFarmlandCrop.fromCropHint(2))
        assertEquals(TaiwanFarmlandCrop.TERRACE, TaiwanFarmlandCrop.fromCropHint(3))
        for (hint in 4..15) assertEquals("$hint", TaiwanFarmlandCrop.PADDY, TaiwanFarmlandCrop.fromCropHint(hint))
    }

    @Test
    fun zonesByPlace() {
        // Yilan city, on the Lanyang plain.
        assertEquals(LANYANG_SINGLE_CROP_PLAIN, TaiwanFarmlandZone.classify(24.75, 121.75, 8.0))
        // Chishang, in the Huatung valley.
        assertEquals(EAST_RIFT_AND_FOOTHILL_TERRACE, TaiwanFarmlandZone.classify(23.10, 121.22, 270.0))
        // Changhua's plain and Chiayi's.
        assertEquals(WESTERN_DOUBLE_CROP_PLAIN, TaiwanFarmlandZone.classify(24.00, 120.50, 20.0))
        assertEquals(WESTERN_DOUBLE_CROP_PLAIN, TaiwanFarmlandZone.classify(23.45, 120.30, 15.0))
        // Lugu's tea hills.
        assertEquals(EAST_RIFT_AND_FOOTHILL_TERRACE, TaiwanFarmlandZone.classify(23.75, 120.75, 700.0))
    }

    // iOS's cases: seasons

    @Test
    fun westernPlainTwoCrops() {
        // A seed that is not a flower field.
        val table = Engine.seasonTable(WESTERN_DOUBLE_CROP_PLAIN, TaiwanFarmlandCrop.PADDY, 1)
        assertEquals(
            listOf(
                TILLED_FALLOW, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT, GROWING_GREEN,
                GROWING_GREEN, GOLDEN_HARVEST, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT,
                GROWING_GREEN, GROWING_GREEN, GOLDEN_HARVEST, TILLED_FALLOW,
            ),
            table,
        )
        assertEquals("two harvests, June and November", 2, table.count { it == GOLDEN_HARVEST })
    }

    @Test
    fun westernWinterFlowersAreLocal() {
        for (month in listOf(12, 1)) {
            val flowers = Spec.COLOR_SEED_RANGE.filter {
                Engine.stage(WESTERN_DOUBLE_CROP_PLAIN, TaiwanFarmlandCrop.PADDY, month, it) == FLOWER_BLOOM
            }
            assertEquals("one ploughed field in four in flower in month $month", listOf(0, 4, 8, 12), flowers)
        }
        for (month in 2..11) {
            assertNotEquals(FLOWER_BLOOM, Engine.stage(WESTERN_DOUBLE_CROP_PLAIN, TaiwanFarmlandCrop.PADDY, month, 0))
        }
    }

    @Test
    fun lanyangOneCropThenStoredWater() {
        for (seed in Spec.COLOR_SEED_RANGE) {
            assertEquals(
                listOf(
                    STORED_WATER_FALLOW, FLOODED_TRANSPLANT, FLOODED_TRANSPLANT, GROWING_GREEN,
                    GROWING_GREEN, GROWING_GREEN, GOLDEN_HARVEST, STORED_WATER_FALLOW,
                    STORED_WATER_FALLOW, STORED_WATER_FALLOW, STORED_WATER_FALLOW, STORED_WATER_FALLOW,
                ),
                Engine.seasonTable(LANYANG_SINGLE_CROP_PLAIN, TaiwanFarmlandCrop.PADDY, seed),
            )
        }
    }

    @Test
    fun eastTerracesFlowerInJanuary() {
        for (crop in listOf(TaiwanFarmlandCrop.PADDY, TaiwanFarmlandCrop.TERRACE)) {
            val table = Engine.seasonTable(EAST_RIFT_AND_FOOTHILL_TERRACE, crop, 5)
            assertEquals(Spec.EAST_TERRACE_CALENDAR, table)
            assertEquals(FLOWER_BLOOM, table[0])
            assertEquals(2, table.count { it == GOLDEN_HARVEST })
        }
    }

    @Test
    fun teaAndOrchardsStayEvergreenEverywhere() {
        for (zone in TaiwanFarmlandZone.entries) {
            for (seed in Spec.COLOR_SEED_RANGE) {
                assertEquals(setOf(EVERGREEN_TEA), Engine.seasonTable(zone, TaiwanFarmlandCrop.TEA, seed).toSet())
                assertEquals(setOf(ORCHARD_CANOPY), Engine.seasonTable(zone, TaiwanFarmlandCrop.ORCHARD, seed).toSet())
            }
        }
        // The spring flush is a step brighter than the winter.
        val spring = Engine.fill(EVERGREEN_TEA, 6, 4)
        val winter = Engine.fill(EVERGREEN_TEA, 6, 1)
        assertTrue(spring.lumaPermille > winter.lumaPermille)
    }

    @Test
    fun everyMonthHasAStage() {
        for (zone in TaiwanFarmlandZone.entries) {
            for (crop in TaiwanFarmlandCrop.entries) assertEquals(12, Engine.calendar(zone, crop).size)
        }
    }

    // iOS's cases: colours

    @Test
    fun sixteenSeedsDifferAndNeighboursNeverShareATone() {
        for (stage in TaiwanFarmlandSeasonStage.entries) {
            assertEquals(stage.rawValue, 4, Spec.tones(stage).size)
            assertEquals(stage.rawValue, 4, Spec.tones(stage).toSet().size)
            for (month in Spec.MONTH_RANGE) {
                val fills = Spec.COLOR_SEED_RANGE.map { Engine.fill(stage, it, month) }
                assertEquals("${stage.rawValue} month $month", 16, fills.toSet().size)
                for (seed in 0 until 15) assertNotEquals("${stage.rawValue} seeds $seed, ${seed + 1}", fills[seed], fills[seed + 1])
            }
        }
    }

    @Test
    fun fourSeasonsByFourTonesAndCropSlots() {
        val main = Spec.FLOODED_TONES + Spec.GROWING_TONES + Spec.GOLDEN_TONES + Spec.TILLED_TONES
        assertEquals(16, main.size)
        assertEquals(16, main.toSet().size)
        val slots = (Spec.TEA_TONES + Spec.ORCHARD_TONES + Spec.FLOWER_TONES).toSet()
        assertEquals(12, slots.size)
        assertEquals(emptySet<FarmlandSRGB>(), slots intersect main.toSet())
    }

    @Test
    fun coloursAreSoftAndWarm() {
        val all = Spec.FLOODED_TONES + Spec.GROWING_TONES + Spec.GOLDEN_TONES + Spec.TILLED_TONES +
            Spec.TEA_TONES + Spec.ORCHARD_TONES + Spec.FLOWER_TONES
        for (colour in all) {
            assertTrue("$colour", colour.channelSpread <= 112)
            assertTrue("$colour luma ${colour.lumaPermille}", colour.lumaPermille in 550..920)
        }
    }

    @Test
    fun bundsStandOffTheirFields() {
        for (appearance in everyAppearance()) {
            assertTrue("${appearance.stage}", appearance.fill.lumaPermille - appearance.bund.lumaPermille >= 60)
        }
    }

    /** iOS checks against `Map3DColor` and `Map3DPalette`; here their own source says what they are. */
    @Test
    fun packedColourIsTheMapsLayout() {
        assertEquals(0xFF030201u, FarmlandSRGB(1, 2, 3).packed)
        val geometry = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DKit/Map3DGeometry.swift").readText()
        assertTrue("UInt32(color.red) | UInt32(color.green) << 8 | UInt32(color.blue) << 16 | 0xFF << 24" in geometry)
        val palette = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DKit/Map3DPalette.swift").readText()
        val farm = Regex("""static let farm = Map3DColor\.rgb\(0x(\w{2})(\w{2})(\w{2})\)""").find(palette)
        assertNotNull(farm)
        val (red, green, blue) = farm!!.groupValues.drop(1).map { it.toInt(16) }
        assertEquals(FarmlandSRGB(red, green, blue).packed, Engine.GROUND_TINT_FALLBACK)
    }

    // iOS's cases: water

    @Test
    fun waterShinesWhenFloodedAndNotWhenRipeOrPloughed() {
        for (appearance in everyAppearance()) {
            val range = when (appearance.stage) {
                FLOODED_TRANSPLANT, STORED_WATER_FALLOW -> Spec.WATER_MIRROR_SPECULAR
                GOLDEN_HARVEST, TILLED_FALLOW -> Spec.DRY_SPECULAR
                else -> 0..1000
            }
            assertTrue("$appearance", appearance.waterSpecularPermille in range)
        }
        for (zone in TaiwanFarmlandZone.entries) {
            val months = (1..12).map { Engine.appearance(zone, parcel(seed = 3, month = it)) }
            val wet = months.filter { it.stage.isWaterMirror }.map { it.waterSpecularPermille }
            val dry = months.filter { it.stage == GOLDEN_HARVEST }.map { it.waterSpecularPermille }
            assertFalse("$zone", wet.isEmpty())
            assertFalse("$zone", dry.isEmpty())
            assertTrue("$zone", wet.min() > dry.max())
        }
    }

    // iOS's cases: bunds and blending

    @Test
    fun bundWidths() {
        for (appearance in everyAppearance()) assertTrue(appearance.bundWidthCentimetres in Spec.BUND_WIDTH_RANGE)
        for (zone in TaiwanFarmlandZone.entries) {
            for (area in listOf(400, 3_000, 8_000, 50_000)) {
                val width = Engine.bundWidthCentimetres(zone, TaiwanFarmlandCrop.PADDY, area)
                assertTrue(width in Spec.BUND_WIDTH_RANGE)
                assertTrue(Engine.bundWidthCentimetres(zone, TaiwanFarmlandCrop.TERRACE, area) >= width)
            }
            assertTrue(
                Engine.bundWidthCentimetres(zone, TaiwanFarmlandCrop.PADDY, 500) <
                    Engine.bundWidthCentimetres(zone, TaiwanFarmlandCrop.PADDY, 30_000),
            )
        }
        assertEquals(120, Engine.bundWidthCentimetres(LANYANG_SINGLE_CROP_PLAIN, TaiwanFarmlandCrop.PADDY, 100))
        assertEquals(180, Engine.bundWidthCentimetres(EAST_RIFT_AND_FOOTHILL_TERRACE, TaiwanFarmlandCrop.TERRACE, 90_000))
    }

    @Test
    fun alphaRisesWithConfidence() {
        val alphas = Spec.CONFIDENCE_BAND_RANGE.map { Engine.alphaPermille(it) }
        assertEquals(listOf(550, 700, 850, 1000), alphas)
        assertEquals(alphas.sorted(), alphas)
        assertEquals(4, alphas.toSet().size)
    }

    // iOS's cases: light

    @Test
    fun nightIsQuiet() {
        assertTrue(FarmlandLighting.NIGHT.luminancePermille <= Spec.NIGHT_LUMINANCE_CEILING_PERMILLE)
        val order = listOf(FarmlandLighting.DAY, FarmlandLighting.OVERCAST_RAIN, FarmlandLighting.DUSK, FarmlandLighting.NIGHT)
            .map { it.luminancePermille }
        assertEquals(order.sortedDescending(), order)
        for (appearance in everyAppearance()) {
            val night = appearance.lit(FarmlandLighting.NIGHT)
            assertTrue("$appearance", night.fill.lumaPermille <= Spec.NIGHT_LUMINANCE_CEILING_PERMILLE)
            assertTrue(night.bund.lumaPermille <= Spec.NIGHT_LUMINANCE_CEILING_PERMILLE)
            assertTrue(night.waterSpecularPermille < appearance.waterSpecularPermille + 1)
            for (lighting in FarmlandLighting.entries) {
                val lit = appearance.lit(lighting)
                assertTrue(lit.fill.lumaPermille <= appearance.fill.lumaPermille)
                assertTrue(lit.waterSpecularPermille in 0..1000)
                assertEquals(appearance.alphaPermille, lit.alphaPermille)
            }
        }
    }

    // iOS's cases: giving way

    @Test
    fun railwayClearances() {
        assertTrue(Rules.RightOfWay.ELEVATED_VIADUCT.clearanceMetres >= 6.0)
        assertTrue(Rules.RightOfWay.GROUND_LINE.clearanceMetres >= 8.0)
        assertTrue(Rules.RightOfWay.EMBANKMENT.clearanceMetres >= 8.0)
        assertEquals(3.5, Engine.rightOfWayInsetMetres(Rules.RightOfWay.ELEVATED_VIADUCT, 2.5), 0.0)
        assertEquals(5.0, Engine.rightOfWayInsetMetres(Rules.RightOfWay.GROUND_LINE, 3.0), 0.0)
        assertEquals(0.0, Engine.rightOfWayInsetMetres(Rules.RightOfWay.EMBANKMENT, 12.0), 0.0)
        assertEquals(0.0, Engine.rightOfWayInsetMetres(null, 0.0), 0.0)
        // Every edge, once pulled back, clears its line.
        for (kind in Rules.RightOfWay.entries) {
            for (half in 0..24) {
                val edge = half * 0.5
                assertTrue(edge + Engine.rightOfWayInsetMetres(kind, edge) >= kind.clearanceMetres)
            }
        }
        val placed = Engine.planChunk(
            listOf(
                chunkParcel(1, rightOfWay = Rules.RightOfWay.ELEVATED_VIADUCT, edge = 4.0),
                chunkParcel(2, rightOfWay = Rules.RightOfWay.GROUND_LINE, edge = 10.0),
            ),
        )
        assertEquals(listOf(2.0, 0.0), placed.map { it.rightOfWayInsetMetres })
    }

    @Test
    fun buildingsAndLandmarksHideTheirFields() {
        assertTrue(Rules.Footprint.OPEN.drawsParcel)
        assertFalse(Rules.Footprint.REPLACED_PLOT.drawsParcel)
        assertFalse(Rules.Footprint.UNDER_LANDMARK.drawsParcel)
        val placed = Engine.planChunk(
            listOf(
                chunkParcel(1, footprint = Rules.Footprint.REPLACED_PLOT),
                chunkParcel(2, footprint = Rules.Footprint.UNDER_LANDMARK),
                chunkParcel(3, band = 0),
            ),
        )
        assertEquals(
            listOf(FarmlandChunkPlacement.Outcome.HIDDEN, FarmlandChunkPlacement.Outcome.HIDDEN, FarmlandChunkPlacement.Outcome.SHADED),
            placed.map { it.outcome },
        )
        assertEquals(
            listOf(FarmlandChunkPlacement.Reason.UNDER_FOOTPRINT, FarmlandChunkPlacement.Reason.UNDER_FOOTPRINT, null),
            placed.map { it.reason },
        )
        assertEquals(listOf(0L, 0L, Rules.triangles(8)), placed.map { it.triangles.toLong() })
    }

    @Test
    fun drawOrderPutsFieldsUnderTheRailwayAndBuildings() {
        val layers = Rules.Layer.entries
        assertEquals(layers.sortedBy { it.rawValue }, layers.toList())
        assertTrue(Rules.Layer.LAND_COVER_GROUND < Rules.Layer.FARMLAND_FILL)
        assertTrue(Rules.Layer.FARMLAND_FILL < Rules.Layer.FARMLAND_BUND)
        assertTrue(Rules.Layer.FARMLAND_BUND < Rules.Layer.RAILWAY_RIGHT_OF_WAY)
        assertTrue(Rules.Layer.RAILWAY_RIGHT_OF_WAY < Rules.Layer.BUILDING_FOOTPRINT)
        assertTrue(Rules.Layer.BUILDING_FOOTPRINT < Rules.Layer.LANDMARK)
        val lifts = layers.map { it.liftCentimetres }
        assertEquals(lifts.size, lifts.toSet().size)
        assertEquals(lifts.sorted(), lifts)
    }

    @Test
    fun fieldsGiveWayToForestCityAndWater() {
        val away = setOf(FarmlandGroundCover.FOREST, FarmlandGroundCover.BUILT_UP, FarmlandGroundCover.WATER)
        for (cover in FarmlandGroundCover.entries) assertEquals("$cover", cover !in away, Rules.drawsOver(cover))
    }

    @Test
    fun vertexCapLeavesALargeOutlineToTheGround() {
        assertEquals(64, Rules.MAX_VERTICES_PER_PARCEL)
        assertEquals(512, Rules.CHUNK_SIDE_METRES)
        assertEquals(2L + 8, Rules.triangles(4))
        assertEquals(0L, Rules.triangles(2))
        val placed = Engine.planChunk(listOf(chunkParcel(1, vertices = 64), chunkParcel(2, vertices = 65), chunkParcel(3, vertices = 2)))
        assertEquals(
            listOf(FarmlandChunkPlacement.Outcome.SHADED, FarmlandChunkPlacement.Outcome.GROUND_TINT, FarmlandChunkPlacement.Outcome.GROUND_TINT),
            placed.map { it.outcome },
        )
        assertEquals(FarmlandChunkPlacement.Reason.OVER_VERTEX_CAP, placed[1].reason)
    }

    @Test
    fun chunkBudgetLeavesTheLeastSureToTheGroundFirst() {
        // 64 points cost 190 triangles; 50 of them pass the budget.
        val cost = Rules.triangles(64).toInt()
        assertEquals(190, cost)
        val parcels = List(50) { chunkParcel(it.toLong(), band = it % 4, vertices = 64) }
        val placed = Engine.planChunk(parcels)
        val shaded = placed.filter { it.outcome == FarmlandChunkPlacement.Outcome.SHADED }
        assertTrue(shaded.sumOf { it.triangles } <= Rules.MAX_TRIANGLES_PER_CHUNK)
        val dropped = placed.filter { it.reason == FarmlandChunkPlacement.Reason.OVER_CHUNK_BUDGET }
        val overflow = 50 * cost - Rules.MAX_TRIANGLES_PER_CHUNK
        assertEquals((overflow + cost - 1) / cost, dropped.size)
        // Band 0 goes first, lowest id first.
        assertTrue(dropped.all { parcels[it.id.toInt()].confidenceBand == 0 })
        assertEquals(List(dropped.size) { it * 4L }, dropped.map { it.id })
        // Within budget, nothing is dropped.
        assertTrue(Engine.planChunk(parcels.take(40)).all { it.outcome == FarmlandChunkPlacement.Outcome.SHADED })
        // The same chunk gives the same plan.
        assertEquals(placed, Engine.planChunk(parcels))
    }

    // iOS's cases: licence and colour literals

    @Test
    fun attributionCarriesTheWholeCredit() {
        val credit = "Fields of The World, second edition (CC BY 4.0) Contains modified Copernicus Sentinel data (2025), Taylor Geospatial mosaics"
        assertTrue(credit in Spec.ATTRIBUTION)
        assertTrue(Spec.attributionIsComplete(Spec.ATTRIBUTION))
        assertFalse(Spec.attributionIsComplete("Fields of The World (CC BY 4.0)"))
        assertFalse(Spec.attributionIsComplete(credit.replace(" (2025)", "")))
        assertEquals("TAIWAN-FTW-FARMLAND-3D-SHADING-SPEC", Spec.SPEC_ID)
        assertEquals(1498, Spec.DECISION)
    }

    /** iOS looks for its hexadecimal colours; the Kotlin files have no hexadecimal number at all, and no platform type. */
    @Test
    fun noHexColourLiterals() {
        for (name in listOf("Map3DFarmlandShadingSpec.kt", "Map3DFarmlandShadingEngine.kt")) {
            val text = StringsAndWiringTestSources.source(name)
            assertFalse(name, "0x" in text)
            val imports = Regex("""(?m)^import (.+)$""").findAll(text).map { it.groupValues[1] }.toList()
            assertTrue("$name imports $imports", imports.all { it.startsWith("io.github.a91453.railwaygame.") })
            assertFalse("$name names a platform type", Regex("""\b(android|androidx|java)\.""").containsMatchIn(text))
        }
    }

    @Test
    fun theSameParcelAlwaysLooksTheSame() {
        assertEquals(everyAppearance(), everyAppearance())
    }

    // Android: held to the Swift files

    /** Swift code with its comments gone. No file here has `//` in a string. */
    private fun swift(name: String): String =
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/$name").readText().replace(Regex("//.*"), "")

    private val spec = swift("Map3DFarmlandShadingSpec.swift")
    private val engine = swift("Map3DFarmlandShadingEngine.swift")

    /** `bundWidthRange` is `BUND_WIDTH_RANGE`. */
    private fun kotlinName(swiftName: String) = swiftName.replace(Regex("(?<=[a-z0-9])(?=[A-Z])"), "_").uppercase()

    /** From the line [start] begins to the brace that closes it. */
    private fun block(text: String, start: String): String {
        val from = text.indexOf(start)
        assertTrue("Swift has no `$start`", from >= 0)
        var depth = 0
        for (index in text.indexOf('{', from) until text.length) {
            if (text[index] == '{') depth += 1
            if (text[index] == '}') depth -= 1
            if (depth == 0) return text.substring(from, index + 1)
        }
        error("`$start` is not closed")
    }

    /** What a Kotlin constant would be written as in Swift. */
    private fun literal(value: Any?): String = when (value) {
        is String -> "\"$value\""
        is IntRange -> "${value.first}...${value.last}"
        is ClosedFloatingPointRange<*> -> "${value.start}...${value.endInclusive}"
        is TaiwanFarmlandSeasonStage -> ".${value.rawValue}"
        is List<*> -> value.joinToString(",", "[", "]") { literal(it) }
        else -> "$value"
    }

    /** Without white space, a digit separator or a last comma; a string stays as it is. */
    private fun plain(literal: String): String =
        if (literal.startsWith("\"")) literal else literal.replace(Regex("""\s|(?<=\d)_(?=\d)"""), "").replace(",]", "]")

    private fun everyConstant(declaration: String, holder: Any, count: Int) {
        val body = block(spec, declaration)
        val constants = Regex("""static let (\w+)(?:: \[\w+])? =\s*(\[[^]]*]|.+)""").findAll(body)
            .associate { it.groupValues[1] to plain(it.groupValues[2]) }
        assertEquals("a declaration this test cannot read", Regex("""\bstatic (let|var)\b""").findAll(body).count(), constants.size)
        assertEquals(declaration, count, constants.size)
        val fields = holder.javaClass.declaredFields
            .filter { !it.isSynthetic && it.name != "INSTANCE" && !it.name.startsWith("$") }.associateBy { it.name }
        assertEquals("the same constants on both sides", constants.keys.map(::kotlinName).toSet(), fields.keys)
        for ((name, value) in constants) {
            val expected = if (name == "attribution") constants.getValue("requiredAttribution") else value
            val field = fields.getValue(kotlinName(name)).apply { isAccessible = true }
            assertEquals(name, expected, plain(literal(field.get(null))))
        }
    }

    @Test
    fun everySwiftConstantIsHereWithItsValue() {
        everyConstant("public enum Map3DFarmlandShadingSpec", Spec, 33)
        everyConstant("public enum FarmlandExclusionRules", Rules, 3)
    }

    /** `case .a, .b: value` of the Swift switch in [function], a line for each name. */
    private fun cases(function: String, within: String = spec): Map<String, String> =
        Regex("""case ([^:]+): (.+)""").findAll(block(within, function)).flatMap { found ->
            found.groupValues[1].split(",").map { it.trim().removePrefix(".") to found.groupValues[2].trim() }
        }.toMap()

    /** Every switch over an enum, name by name. */
    @Test
    fun everySwiftSwitchAnswersTheSame() {
        val stages = TaiwanFarmlandSeasonStage.entries
        val tones = mapOf(
            "floodedTones" to Spec.FLOODED_TONES, "growingTones" to Spec.GROWING_TONES, "goldenTones" to Spec.GOLDEN_TONES,
            "tilledTones" to Spec.TILLED_TONES, "teaTones" to Spec.TEA_TONES, "orchardTones" to Spec.ORCHARD_TONES,
            "flowerTones" to Spec.FLOWER_TONES,
        )
        assertEquals(cases("func tones(").mapValues { tones.getValue(it.value) }, stages.associate { it.rawValue to Spec.tones(it) })
        assertEquals(cases("func bundSoil("), stages.associate { it.rawValue to "${Spec.bundSoil(it)}" })
        assertEquals(
            cases("func specular("),
            stages.associate { it.rawValue to "Specular(base: ${Spec.specular(it).base}, step: ${Spec.specular(it).step})" },
        )
        assertEquals(cases("func bundBaseCentimetres("), TaiwanFarmlandZone.entries.associate { it.rawValue to "${Spec.bundBaseCentimetres(it)}" })
        assertEquals(cases("func bundCropCentimetres("), TaiwanFarmlandCrop.entries.associate { it.rawValue to "${Spec.bundCropCentimetres(it)}" })
        val lights = FarmlandLighting.entries
        assertEquals(cases("var luminancePermille"), lights.associate { it.rawValue to "${it.luminancePermille}" })
        assertEquals(cases("var specularPermille", block(spec, "enum FarmlandLighting")), lights.associate { it.rawValue to "${it.specularPermille}" })
        assertEquals(cases("var clearanceMetres"), Rules.RightOfWay.entries.associate { it.rawValue to "${it.clearanceMetres}" })
        assertEquals(cases("var liftCentimetres").values.toList(), Rules.Layer.entries.map { "${it.liftCentimetres}" })
        assertEquals(cases("var liftCentimetres").keys.map(::kotlinName), Rules.Layer.entries.map { it.name })
        assertEquals(
            cases("func drawsOver(").entries.associate { kotlinName(it.key) to it.value },
            FarmlandGroundCover.entries.associate { it.name to "${Rules.drawsOver(it)}" },
        )
        assertEquals(
            mapOf("1" to "self = .tea", "2" to "self = .orchard", "3" to "self = .terrace"),
            cases("public init(cropHint: Int)", block(spec, "enum TaiwanFarmlandCrop")),
        )
        assertEquals(mapOf("3...5" to "4", "12" to "-4", "1" to "-4", "2" to "-4"), cases("func teaMonthStep("))
        assertEquals(listOf(-4, -4, 4, 4, 4, 0, 0, 0, 0, 0, 0, -4), Spec.MONTH_RANGE.map(Spec::teaMonthStep))
    }

    @Test
    fun everySwiftEnumHasTheSameCasesInTheSameOrder() {
        fun names(entries: List<Enum<*>>) = entries.map { it.name }
        val kotlin = mapOf(
            "TaiwanFarmlandZone" to names(TaiwanFarmlandZone.entries),
            "TaiwanFarmlandCrop" to names(TaiwanFarmlandCrop.entries),
            "TaiwanFarmlandSeasonStage" to names(TaiwanFarmlandSeasonStage.entries),
            "FarmlandLighting" to names(FarmlandLighting.entries),
            "RightOfWay" to names(Rules.RightOfWay.entries),
            "Footprint" to names(Rules.Footprint.entries),
            "Layer" to names(Rules.Layer.entries),
            "Outcome" to names(FarmlandChunkPlacement.Outcome.entries),
            "Reason" to names(FarmlandChunkPlacement.Reason.entries),
        )
        fun declared(text: String) = Regex("""(?m)^\s*case ([\w, ]+)$""").findAll(text)
            .flatMap { found -> found.groupValues[1].split(",").map { it.trim() } }.toList()
        val all = spec + engine
        assertEquals(Regex("""public enum (\w+): \w+""").findAll(all).map { it.groupValues[1] }.toSet(), kotlin.keys)
        for ((name, cases) in kotlin) assertEquals(name, declared(block(all, "public enum $name:")).map(::kotlinName), cases)

        val raw = TaiwanFarmlandZone.entries.map { it.name to it.rawValue } + TaiwanFarmlandCrop.entries.map { it.name to it.rawValue } +
            TaiwanFarmlandSeasonStage.entries.map { it.name to it.rawValue } + FarmlandLighting.entries.map { it.name to it.rawValue } +
            Rules.RightOfWay.entries.map { it.name to it.rawValue } + Rules.Footprint.entries.map { it.name to it.rawValue } +
            FarmlandChunkPlacement.Outcome.entries.map { it.name to it.rawValue } + FarmlandChunkPlacement.Reason.entries.map { it.name to it.rawValue }
        for ((name, rawValue) in raw) assertEquals(name, kotlinName(rawValue))
        assertEquals(Rules.Layer.entries.indices.toList(), Rules.Layer.entries.map { it.rawValue })

        val cover = block(swift("LandCoverGrid.swift"), "public enum Cover: Int")
        assertTrue("case unknown = 0" in cover)
        assertEquals(listOf("UNKNOWN") + declared(cover).map(::kotlinName), names(FarmlandGroundCover.entries))
        assertEquals(FarmlandGroundCover.entries.indices.toList(), FarmlandGroundCover.entries.map { it.rawValue })
    }

    /** The stored fields of every type, in Swift's order. */
    @Test
    fun everySwiftStructHasTheSameFieldsInTheSameOrder() {
        val kotlin = listOf(
            FarmlandSRGB::class, FTWFieldParcel::class, Spec.Specular::class, FarmlandMaterialAppearance::class,
            FarmlandLitAppearance::class, FarmlandChunkParcel::class, FarmlandChunkPlacement::class,
        ).associate { type ->
            type.java.simpleName to type.java.declaredFields
                .filter { !it.isSynthetic && !it.name.startsWith("$") && it.name != "Companion" }.map { it.name }
        }
        val all = spec + engine
        val declared = Regex("""public struct (\w+):""").findAll(all).map { it.groupValues[1] }.associateWith { name ->
            Regex("""(?m)^\s*public let (\w+):""").findAll(block(all, "public struct $name:")).map { it.groupValues[1] }.toList()
        }
        assertEquals(declared, kotlin)
    }

    private fun fnv1a64(text: String): String {
        var hash = 0xcbf29ce484222325uL
        for (byte in text.encodeToByteArray()) hash = (hash xor byte.toUByte().toULong()) * 0x100000001b3uL
        return hash.toString(16)
    }

    /**
     * What no table shows: the formulas and the order of the rules. Without comments
     * and white space the two files have these FNV-1a: when they do not, iOS has
     * changed. Carry the change over, work out the Swift answers below again
     * (decision 2055 §4) and only then write the new number here.
     */
    @Test
    fun theSwiftCodeIsTheOneThisWasPortedFrom() {
        fun lock(code: String) = fnv1a64(code.replace(Regex("\\s+"), ""))
        assertEquals("Map3DFarmlandShadingSpec.swift changed: port it, then update this lock", "b349a35053807c65", lock(spec))
        assertEquals("Map3DFarmlandShadingEngine.swift changed: port it, then update this lock", "90b66aad4f708dd3", lock(engine))
    }

    // Android: the answers of the Swift engine itself

    /** The generator of the Swift program that worked out the answers below. */
    private class Random(private var state: ULong) {
        fun next(bound: Int): Int {
            state = state * 6_364_136_223_846_793_005uL + 1_442_695_040_888_963_407uL
            return ((state shr 33) % bound.toULong()).toInt()
        }

        fun <T> pick(list: List<T>): T = list[next(list.size)]

        /** [low]..[high], or one time in [odds] a number far out or just past it. */
        fun around(low: Int, high: Int, odds: Int): Int =
            if (next(odds) == 0) pick(listOf(Int.MIN_VALUE, -17, -1, low - 1, high + 1, 1_000, Int.MAX_VALUE)) else low + next(high - low + 1)

        /** One of [edges] or its neighbour either way, something that is no place, or [low] and up to [steps] steps on. */
        fun place(edges: List<Double>, low: Int, steps: Int, scale: Double): Double = when (next(10)) {
            0 -> pick(edges)
            1 -> Math.nextUp(pick(edges))
            2 -> Math.nextDown(pick(edges))
            3 -> pick(listOf(Double.NaN, Double.POSITIVE_INFINITY, Double.NEGATIVE_INFINITY, 0.0, -0.0))
            else -> (low + next(steps)) / scale
        }
    }

    /** The very bits of a number. */
    private fun bits(value: Double) = value.toRawBits().toULong().toString(16)

    private fun text(c: FarmlandSRGB) = "${c.r},${c.g},${c.b}"

    private fun text(a: FarmlandMaterialAppearance): String =
        "${a.zone.rawValue} ${a.crop.rawValue} ${a.stage.rawValue} ${text(a.fill)} ${text(a.bund)} ${a.waterSpecularPermille} " +
            "${a.bundWidthCentimetres} ${a.alphaPermille} ${a.fill.packed} ${a.fill.lumaPermille} ${a.fill.channelSpread} " +
            FarmlandLighting.entries.joinToString(" ") {
                val lit = a.lit(it)
                "${lit.lighting.rawValue} ${text(lit.fill)} ${text(lit.bund)} ${lit.waterSpecularPermille} ${lit.alphaPermille}"
            }

    /** One random question of a kind and what the engine says to it. */
    private fun line(kind: String, r: Random): String = when (kind) {
        "place" -> {
            val latitude = r.place(listOf(24.55, 24.95, 24.35), 242_000, 9_000, 10_000.0)
            val longitude = r.place(listOf(121.55, 121.95, 121.15), 1_210_000, 11_000, 10_000.0)
            val elevation = r.place(listOf(100.0), -50, 2_500, 10.0)
            val edge = r.place(listOf(6.0, 8.0), -2_000, 14_000, 1_000.0)
            val railway = r.next(4).let { if (it == 3) null else Rules.RightOfWay.entries[it] }
            "${TaiwanFarmlandZone.classify(latitude, longitude, elevation).rawValue} ${bits(Engine.rightOfWayInsetMetres(railway, edge))}"
        }
        "parcel" -> {
            val zone = TaiwanFarmlandZone.entries[r.next(3)]
            val seed = r.around(0, 15, 40)
            val band = r.around(0, 3, 40)
            val hint = r.around(0, 15, 40).let { if (r.next(2) == 0) it else r.next(4) }
            val month = r.around(1, 12, 40)
            val area = if (r.next(4) == 0) r.pick(listOf(0, 1, 1_499, 1_500, 5_999, 6_000, 19_999, 20_000, Int.MAX_VALUE)) else r.around(1, 30_000, 40)
            FTWFieldParcel.of(seed, band, hint, month, area)?.let { text(Engine.appearance(zone, it)) } ?: "nil"
        }
        "rule" -> {
            val zone = TaiwanFarmlandZone.entries[r.next(3)]
            val crop = TaiwanFarmlandCrop.entries[r.next(4)]
            val stage = TaiwanFarmlandSeasonStage.entries[r.next(8)]
            val seed = r.around(-20, 40, 10)
            val month = r.around(-3, 16, 10)
            val colour = FarmlandSRGB(r.around(0, 255, 20), r.around(0, 255, 20), r.around(0, 255, 20))
            val step = r.around(-300, 300, 10)
            val permille = r.around(-50, 1_100, 10)
            val shine = r.around(0, 1_000, 5)
            val vertices = r.around(0, 70, 10)
            val lit = FarmlandMaterialAppearance(zone, crop, stage, colour, colour, shine, 0, 0).lit(FarmlandLighting.entries[r.next(4)])
            "${TaiwanFarmlandCrop.fromCropHint(seed).rawValue} ${Engine.stage(zone, crop, month, seed).rawValue} " +
                "${text(Engine.fill(stage, seed, month))} ${Engine.waterSpecularPermille(stage, seed)} " +
                "${Engine.bundWidthCentimetres(zone, crop, r.around(-10, 25_000, 10))} ${Engine.alphaPermille(r.around(-2, 6, 10))} " +
                "${text(colour)} ${colour.packed} ${colour.lumaPermille} ${colour.channelSpread} ${text(colour.nudged(step))} " +
                "${text(colour.scaled(permille))} ${lit.waterSpecularPermille} ${text(lit.fill)} ${Rules.triangles(vertices)} ${Spec.teaMonthStep(month)}"
        }
        "chunk" -> {
            val crowded = r.next(3) > 0
            val count = if (crowded) 40 + r.next(50) else r.next(10)
            val ids = r.pick(listOf(6, 1_000))
            Engine.planChunk(
                List(count) {
                    val id = if (r.next(20) == 0) r.pick(listOf(Long.MIN_VALUE, -1L, 4_294_967_296L, Long.MAX_VALUE)) else r.next(ids).toLong()
                    val band = r.around(0, 3, 60)
                    val vertices = if (crowded) 58 + r.next(8) else r.around(0, 66, 10)
                    val footprint = if (r.next(12) == 0) Rules.Footprint.entries[1 + r.next(2)] else Rules.Footprint.OPEN
                    val railway = r.next(8).let { if (it > 2) null else Rules.RightOfWay.entries[it] }
                    FarmlandChunkParcel(id, band, vertices, footprint, railway, r.place(listOf(6.0, 8.0), 0, 12_000, 1_000.0))
                },
            ).joinToString(",") {
                "${it.id}:${it.outcome.rawValue}:${it.reason?.rawValue ?: "nil"}:${bits(it.rightOfWayInsetMetres)}:${it.triangles}"
            }
        }
        else -> error(kind)
    }

    /**
     * What the Swift engine answered to 20,000 questions of each kind, out-of-range
     * ones among them, the generator started at 2055: the FNV-1a of every 1,000
     * lines. Worked out by running the Swift files, not by this code.
     */
    private val swiftAnswers = mapOf(
        "place" to listOf(
            "35c190b3718b927", "ed0c4f7a7a4df1f", "8b46f039b555a0f9", "2054ee342b8c2526", "99c96d51f41e45fa",
            "77ee40eba59bf9d6", "c21181977dc267ad", "175ec9d04547936c", "794a2e2a86570e31", "6f09d98623439713",
            "89a1ca22a2d1eb22", "8efc5b4072d869ab", "2ee143c3e8b0e9a7", "6c288adbd5f30efe", "3ede3c59dca64089",
            "2d8436b3d17157b3", "884b422b1174a359", "75171ac8c47e76e3", "1d620b488f4a4d42", "4aca411cefaa0786",
        ),
        "parcel" to listOf(
            "94edcfcca9261977", "1553456973cf440f", "22612caffd9895c2", "11008cc51d4398e9", "ad500f6e602b7027",
            "9f472a2fee26f3a6", "f739305dfea06664", "3f3d63c44b9a1a3a", "84d87386f083b47b", "43190aba70420dcb",
            "951d322a365df78", "b6db60de83347c66", "6d1f320fb6654dc4", "712ff43fedbf59c", "53a10e2baa4d2dcf",
            "6479a2267d8f9971", "c677c7f981e3c2f2", "be1b119fd2cffcf5", "542b92b934a62516", "67baf95a4e72b46f",
        ),
        "rule" to listOf(
            "2c41964f0e9d7566", "99c15cd493f69a56", "a42ae2b143717465", "c8ba3f0201b1d87d", "e96bd3b7211ff23c",
            "bb15a6200a24dde0", "9b4b92b5327a4a5e", "fecd677b86925dc8", "9963d2da563b86ca", "86d479ec07046324",
            "616ddcc05279145", "1856500ed71adbc0", "16d9cf8f8901b407", "6de08fa41e659ff4", "37dd5b0c52ae8ba6",
            "351ce01d22ed561f", "800ab9f5382139b7", "cce6f948ff643953", "22e1920c9be050a3", "491e892c554c2034",
        ),
        "chunk" to listOf(
            "155e00f91bdaf534", "1a6abcfb105e4227", "17c464f07709e46f", "447df8dadb4757b4", "7f2b7baef3def1",
            "78bdb2236bf209b", "7f2c611629ace3d2", "e72da91d5afd2b6c", "f10a8083d173499f", "29d279b77ac98399",
            "28dc96cadbec11dc", "fc6c2ca9b8261b27", "3575df9074020249", "8faf9134f91a7aea", "1dcd80823ea584f6",
            "81b296cabbd02326", "c2507987bf3c474c", "80dfa0aa61a410b8", "696c1b80173cc20f", "46165a6d9eac59ba",
        ),
    )

    @Test
    fun answersEightyThousandRandomQuestionsAsSwiftDoes() {
        for ((kind, sums) in swiftAnswers) {
            val random = Random(2055uL)
            assertEquals(20, sums.size)
            for ((block, sum) in sums.withIndex()) {
                val lines = buildString { repeat(1_000) { append(line(kind, random)).append('\n') } }
                assertEquals("$kind, questions ${block * 1_000} on", sum, fnv1a64(lines))
            }
        }
    }

    /** Every parcel the record can hold, by day and in the four lights; and the bund at every area to past the last step. */
    @Test
    fun everyParcelAndEveryAreaIsSwifts() {
        assertEquals("ea42cc8831a1039f", fnv1a64(everyParcel()))
        assertEquals("9510629b730c7185", fnv1a64(everyBund()))
    }

    private fun everyParcel() = buildString {
        for (zone in TaiwanFarmlandZone.entries) for (seed in 0..15) for (band in 0..3) for (hint in 0..15) for (month in 1..12) {
            append(text(Engine.appearance(zone, parcel(seed, band, hint, month)))).append('\n')
        }
    }

    private fun everyBund() = buildString {
        for (zone in TaiwanFarmlandZone.entries) for (crop in TaiwanFarmlandCrop.entries) for (area in 0..20_001) {
            append(Engine.bundWidthCentimetres(zone, crop, area)).append('\n')
        }
    }

    // Android: what the ported cases and the random questions do not reach

    /** Swift compares whole characters: an accent on the credit's last letter makes it another letter. */
    @Test
    fun aMarkOnTheCreditsLastLetterSpoilsIt() {
        val credit = Spec.REQUIRED_ATTRIBUTION
        for (mark in listOf("\u0301", "\u200C", "\u200D", "\uFE0F")) {
            assertFalse(Spec.attributionIsComplete(credit + mark))
            assertTrue(Spec.attributionIsComplete("$credit$mark$credit"))
        }
        for (text in listOf("é${credit}é", "$credit.", "©\n$credit\n©", credit + credit)) assertTrue(text, Spec.attributionIsComplete(text))
        assertFalse(Spec.attributionIsComplete(""))
        assertFalse(Spec.attributionIsComplete(credit.lowercase()))
    }

    /** 43 parcels of 64 points and one of 8 are the budget to the triangle: nothing more is left to the ground. */
    @Test
    fun aChunkStopsAtExactlyItsBudget() {
        val full = List(43) { chunkParcel(it.toLong(), vertices = 64) } + chunkParcel(43)
        assertEquals(Rules.MAX_TRIANGLES_PER_CHUNK.toLong(), full.sumOf { Rules.triangles(it.vertexCount) })
        assertTrue(Engine.planChunk(full).all { it.outcome == FarmlandChunkPlacement.Outcome.SHADED })
        val over = Engine.planChunk(full + chunkParcel(44, band = 0))
        assertEquals(listOf(44L), over.filter { it.outcome != FarmlandChunkPlacement.Outcome.SHADED }.map { it.id })
    }

    @Test
    fun onlyFloodedStagesAreMirrors() {
        assertEquals(listOf(FLOODED_TRANSPLANT, STORED_WATER_FALLOW), TaiwanFarmlandSeasonStage.entries.filter { it.isWaterMirror })
    }

    /** Products Swift's 64 bits hold and 32 bits would not. */
    @Test
    fun hugeNumbersDoNotWrapRound() {
        assertEquals(FarmlandSRGB(0, 0, 0), FarmlandSRGB(255, 128, 1).scaled(-10_000_000))
        assertEquals(FarmlandSRGB(255, 128, 1), FarmlandSRGB(255, 128, 1).scaled(10_000_000))
        assertEquals(2_999_999_998L, Rules.triangles(1_000_000_000))
    }

    @Test
    fun specularRangesAndColoursReadAsWritten() {
        assertEquals(640..760, Spec.specular(FLOODED_TRANSPLANT).range)
        assertEquals(60..105, Spec.specular(GOLDEN_HARVEST).range)
        assertEquals(FarmlandSRGB(0, 255, 7), FarmlandSRGB(-1, 256, 7))
        assertEquals(FarmlandSRGB(0, 255, 7).hashCode(), FarmlandSRGB(-1, 256, 7).hashCode())
        assertNotEquals(FarmlandSRGB(1, 2, 3), FarmlandSRGB(0, 2, 3))
        assertNotEquals(FarmlandSRGB(1, 2, 3), FarmlandSRGB(1, 0, 3))
        assertNotEquals(FarmlandSRGB(1, 2, 3), FarmlandSRGB(1, 2, 0))
        assertEquals("FarmlandSRGB(1, 2, 3)", "${FarmlandSRGB(1, 2, 3)}")
        val alone = FarmlandChunkParcel(id = 1, confidenceBand = 3, vertexCount = 8)
        assertEquals(chunkParcel(1), alone)
        assertEquals(emptyList<FarmlandChunkPlacement>(), Engine.planChunk(emptyList()))
    }
}
