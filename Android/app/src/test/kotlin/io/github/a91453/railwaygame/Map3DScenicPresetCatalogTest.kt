package io.github.a91453.railwaygame

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.atanh
import kotlin.math.cos
import kotlin.math.hypot
import kotlin.math.sin

/**
 * Decision 2108: Android unit and cross-platform zero-drift tests for
 * [Map3DScenicPresetCatalog], ported 1:1 from iOS
 * `Tests/GamePresentationTests/Map3DScenicPresetCatalogTests.swift` plus direct
 * Swift source parity & FNV-1a hash-lock verification.
 */
class Map3DScenicPresetCatalogTest {
    private val swiftSource: String by lazy {
        StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DScenicPresetCatalog.swift").readText()
    }

    // MARK: - Catalog Completeness & Uniqueness

    @Test
    fun catalogCountUniquenessAndFullOpenMapCoverage() {
        val presets = Map3DScenicPresetCatalog.all
        assertTrue(presets.size in 10..12)
        assertEquals(12, presets.size)

        // IDs and neutral localization keys must be strictly unique and non-empty.
        assertEquals("Preset IDs must be unique.", presets.size, presets.map { it.id }.toSet().size)
        assertEquals("Title keys must be unique.", presets.size, presets.map { it.titleKey }.toSet().size)
        assertEquals("Description keys must be unique.", presets.size, presets.map { it.descriptionKey }.toSet().size)

        for (preset in presets) {
            assertTrue(preset.id.isNotBlank())
            assertTrue("${preset.id} titleKey format", preset.titleKey.startsWith("scenic.preset."))
            assertTrue("${preset.id} titleKey suffix", preset.titleKey.endsWith(".title"))
            assertTrue("${preset.id} descriptionKey format", preset.descriptionKey.startsWith("scenic.preset."))
            assertTrue("${preset.id} descriptionKey suffix", preset.descriptionKey.endsWith(".description"))
            assertEquals(preset, Map3DScenicPresetCatalog.preset(preset.id))
        }

        // Every shipped real-world map (Taiwan + open overseas maps) must be covered.
        val expectedMapIDs = buildSet {
            add(Map3DScenicMapID.TAIWAN)
            for (overseas in Map3DScenicOverseasMap.open) {
                Map3DScenicMapID.fromOverseas(overseas)?.let(::add)
            }
        }
        assertEquals(expectedMapIDs, Map3DScenicMapID.entries.toSet())
        assertEquals(Map3DScenicMapID.entries, Map3DScenicPresetCatalog.coveredMapIDs)
        for (mapID in Map3DScenicMapID.entries) {
            assertTrue(
                "Shipped map ${mapID.rawValue} must have at least one scenic preset.",
                Map3DScenicPresetCatalog.presets(mapID).isNotEmpty(),
            )
        }

        // IapRegion and AdvisorRailRegion cross-mappings stay aligned.
        val mappedIapRegions = Map3DScenicMapID.entries.mapNotNull { it.iapRegion }.toSet()
        assertEquals(IapRegion.entries.toSet(), mappedIapRegions)
        assertNull(Map3DScenicMapID.ROVANIEMI.iapRegion)
        assertEquals(AdvisorRailRegion.entries.toSet(), Map3DScenicMapID.entries.map { it.discoveryRegion }.toSet())

        // Every landscape category, key lighting moods, and minimap modes are represented.
        for (category in Map3DScenicCategory.entries) {
            assertTrue(
                "Category ${category.rawValue} should be represented in the catalog.",
                Map3DScenicPresetCatalog.presetsInCategory(category).isNotEmpty(),
            )
        }
        val times = presets.map { it.suggestedTimeOfDay }.toSet()
        assertTrue(Map3DScenicTimeOfDay.CLEAR_DAY in times)
        assertTrue(Map3DScenicTimeOfDay.DUSK in times)
        assertTrue(Map3DScenicTimeOfDay.NIGHT in times)
        assertTrue(presets.any { it.showsMinimapByDefault })
        assertTrue(presets.any { !it.showsMinimapByDefault })
    }

    @Test
    fun trilingualCopyAndMetadataAreComplete() {
        for (language in AdvisorLanguage.entries) {
            for (mapID in Map3DScenicMapID.entries) {
                assertTrue(mapID.title(language).isNotBlank())
                assertTrue(mapID.labelKey.startsWith("scenic.map."))
            }
            for (timeOfDay in Map3DScenicTimeOfDay.entries) {
                assertTrue(timeOfDay.title(language).isNotBlank())
                assertTrue(timeOfDay.labelKey.startsWith("scenic.time."))
                assertEquals(Map3DScenicWeather.CLEAR, timeOfDay.preferredWeather)
            }
            for (category in Map3DScenicCategory.entries) {
                assertTrue(category.title(language).isNotBlank())
                assertTrue(category.symbolName.isNotEmpty())
                assertTrue(category.labelKey.startsWith("scenic.category."))
            }
            for (preset in Map3DScenicPresetCatalog.all) {
                assertTrue("${preset.id} title ($language)", preset.title(language).isNotBlank())
                assertTrue("${preset.id} description ($language)", preset.description(language).isNotBlank())
            }
        }
        assertEquals(Map3DScenicPhotoLight.NOON, Map3DScenicTimeOfDay.CLEAR_DAY.photoLookLight)
        assertEquals(Map3DScenicPhotoLight.DAWN, Map3DScenicTimeOfDay.DAWN.photoLookLight)
        assertEquals(Map3DScenicPhotoLight.DUSK, Map3DScenicTimeOfDay.DUSK.photoLookLight)
        assertEquals(Map3DScenicPhotoLight.BLUE_HOUR, Map3DScenicTimeOfDay.BLUE_HOUR.photoLookLight)
        assertEquals(Map3DScenicPhotoLight.NIGHT, Map3DScenicTimeOfDay.NIGHT.photoLookLight)
    }

    // MARK: - Geographic Boundary Cross-Validation

    @Test
    fun everyPresetFallsInsideShippedRealWorldMapExtentsAndWorldBounds() {
        // 1. Taiwan: cross-check against WholeTaiwan.swift constants.
        val wholeTaiwanSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/WholeTaiwan.swift").readText()
        fun extractWholeTaiwan(name: String): Double =
            Regex("""public static let $name = ([0-9.]+)""").find(wholeTaiwanSwift)!!.groupValues[1].toDouble()
        val wholeTaiwanExtent = Map3DScenicExtent(
            north = extractWholeTaiwan("north"),
            south = extractWholeTaiwan("south"),
            west = extractWholeTaiwan("west"),
            east = extractWholeTaiwan("east"),
        )
        assertEquals(wholeTaiwanExtent, Map3DScenicMapID.TAIWAN.coordinateExtent)

        for (preset in Map3DScenicPresetCatalog.presets(Map3DScenicMapID.TAIWAN)) {
            assertTrue("${preset.id} outside WholeTaiwan extent", preset.isWithinMapExtent)
            assertEquals(Map3DScenicMapID.TAIWAN, Map3DScenicMapID.detect(preset.latitude, preset.longitude))
        }

        // 2. Overseas maps: load actual shipped pack.json manifests from the repository.
        for (overseas in Map3DScenicOverseasMap.open.sortedBy { it.rawValue }) {
            val mapID = checkNotNull(Map3DScenicMapID.fromOverseas(overseas)) { overseas.rawValue }
            val manifestText = StringsAndWiringTestSources
                .repositoryFile("RailwayGameApp/Resources/MapPacks/${overseas.packFolder}/pack.json")
                .readText()
            val extentMatch = Regex(
                """"extent"\s*:\s*\{\s*"north"\s*:\s*([0-9.\-]+)\s*,\s*"south"\s*:\s*([0-9.\-]+)\s*,\s*"west"\s*:\s*([0-9.\-]+)\s*,\s*"east"\s*:\s*([0-9.\-]+)\s*\}""",
            ).find(manifestText)
            assertNotNull("extent missing in ${overseas.packFolder}/pack.json", extentMatch)
            val shippedExtent = Map3DScenicExtent(
                north = extentMatch!!.groupValues[1].toDouble(),
                south = extentMatch.groupValues[2].toDouble(),
                west = extentMatch.groupValues[3].toDouble(),
                east = extentMatch.groupValues[4].toDouble(),
            )
            assertEquals(
                "${mapID.rawValue} coordinateExtent must match shipped MapPacks/${overseas.packFolder}/pack.json",
                shippedExtent,
                mapID.coordinateExtent,
            )

            // Verify Mercator projection stays inside the shipped box's symmetric world half-extents.
            val anchorLat = (shippedExtent.north + shippedExtent.south) / 2.0
            val anchorLon = (shippedExtent.west + shippedExtent.east) / 2.0
            val metresPerRad = 6_378_137.0 * cos(anchorLat * PI / 180.0)
            fun mercatorY(lat: Double) = atanh(sin(lat * PI / 180.0))
            val maxHalfX = abs((shippedExtent.east - anchorLon) * PI / 180.0 * metresPerRad)
            val maxHalfY = maxOf(
                abs((mercatorY(shippedExtent.north) - mercatorY(anchorLat)) * metresPerRad),
                abs((mercatorY(shippedExtent.south) - mercatorY(anchorLat)) * metresPerRad),
            )
            val mapPresets = Map3DScenicPresetCatalog.presets(mapID)
            assertTrue("${mapID.rawValue} should have presets", mapPresets.isNotEmpty())
            for (preset in mapPresets) {
                assertTrue(
                    "${preset.id} outside shipped ${overseas.rawValue} extent",
                    shippedExtent.holds(preset.latitude, preset.longitude),
                )
                val px = abs((preset.longitude - anchorLon) * PI / 180.0 * metresPerRad)
                val py = abs((mercatorY(preset.latitude) - mercatorY(anchorLat)) * metresPerRad)
                assertTrue("${preset.id} projected X inside bounds", px <= maxHalfX + 1e-6)
                assertTrue("${preset.id} projected Y inside bounds", py <= maxHalfY + 1e-6)
                assertEquals(mapID, Map3DScenicMapID.detect(preset.latitude, preset.longitude))
            }
        }

        // 3. Cross-check against RailDiscoveryRegion bounds in Sources/GamePresentation/RailDiscovery.swift.
        val discoverySwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/RailDiscovery.swift").readText()
        val discoveryBounds = mapOf(
            Map3DScenicMapID.TAIWAN to "taiwan",
            Map3DScenicMapID.FUKUOKA to "kyushu",
            Map3DScenicMapID.KANSAI to "kansai",
            Map3DScenicMapID.HONG_KONG to "hongKong",
            Map3DScenicMapID.ROVANIEMI to "rovaniemi",
        ).mapValues { (_, caseName) ->
            val m = Regex("""case \.$caseName:\s*\(([0-9.]+),\s*([0-9.]+),\s*([0-9.]+),\s*([0-9.]+)\)""").find(discoverySwift)!!
            listOf(m.groupValues[1].toDouble(), m.groupValues[2].toDouble(), m.groupValues[3].toDouble(), m.groupValues[4].toDouble())
        }
        for (preset in Map3DScenicPresetCatalog.all) {
            val (minLat, maxLat, minLon, maxLon) = discoveryBounds.getValue(preset.mapID)
            assertTrue("${preset.id} lat in discovery bounds", preset.latitude in minLat..maxLat)
            assertTrue("${preset.id} lon in discovery bounds", preset.longitude in minLon..maxLon)
        }
    }

    @Test
    fun mapExtentContainsRejectsOutOfBoundsAndNonFiniteCoordinates() {
        assertFalse(Map3DScenicMapID.TAIWAN.contains(35.6812, 139.7671))
        assertFalse(Map3DScenicMapID.HONG_KONG.contains(25.04804, 121.51703))
        assertFalse(Map3DScenicMapID.KANSAI.contains(33.58970, 130.42070))
        assertFalse(Map3DScenicMapID.FUKUOKA.contains(34.70190, 135.49590))
        assertFalse(Map3DScenicMapID.ROVANIEMI.contains(60.1699, 24.9384))
        assertFalse(Map3DScenicMapID.TAIWAN.contains(Double.NaN, 121.5))
        assertFalse(Map3DScenicMapID.TAIWAN.contains(25.0, Double.POSITIVE_INFINITY))
        assertFalse(Map3DScenicMapID.TAIWAN.contains(Double.NEGATIVE_INFINITY, 121.5))
        assertNull(Map3DScenicMapID.detect(35.6812, 139.7671))
        assertNull(Map3DScenicMapID.detect(Double.NaN, Double.NaN))
    }

    // MARK: - Camera Safety & Extreme Clamping

    @Test
    fun allOfficialPresetsHaveSafeCameraFraming() {
        for (preset in Map3DScenicPresetCatalog.all) {
            assertTrue("${preset.id} must already be within safe camera bounds.", preset.isCameraSafe)
            assertEquals("${preset.id} should not change under clamping.", preset, preset.clamped())

            val pose = preset.clampedCameraPose
            assertTrue("${preset.id} distance", pose.distanceMeters in Map3DScenicCameraPose.SAFE_DISTANCE_RANGE)
            assertTrue("${preset.id} bearing", pose.bearingDegrees >= 0.0 && pose.bearingDegrees < 360.0)
            assertTrue("${preset.id} pitch", pose.pitchDegrees in Map3DScenicCameraPose.SAFE_PITCH_DEGREES_RANGE)
            assertTrue(
                "${preset.id} eye altitude must clear ground",
                pose.eyeAltitudeAboveTargetMeters >= Map3DScenicCameraPose.MINIMUM_SAFE_EYE_ALTITUDE_METERS - 1e-9,
            )
            val parts = pose.screenshotViewArgument.split(",")
            assertEquals(3, parts.size)
            assertTrue(parts.all { it.toIntOrNull() != null })
        }
    }

    @Test
    fun cameraPoseClampingHandlesExtremeAndNonFiniteInputs() {
        // Underflow distance, negative bearing, negative pitch.
        val low = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters = -500.0,
            bearingDegrees = -45.0,
            pitchDegrees = -30.0,
        )
        assertEquals(Map3DScenicCameraPose.CAMERA_NEAREST_METERS, low.distanceMeters, 1e-9)
        assertEquals(315.0, low.bearingDegrees, 1e-9)
        assertEquals(0.0, low.pitchDegrees, 1e-9)
        assertEquals(Map3DScenicCameraPose.CAMERA_NEAREST_METERS, low.eyeAltitudeAboveTargetMeters, 1e-9)

        // Overflow distance, multi-revolution bearing, over-tilted pitch.
        val high = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters = 250_000.0,
            bearingDegrees = 1_095.0,
            pitchDegrees = 95.0,
        )
        assertEquals(Map3DScenicCameraPose.CAMERA_FARTHEST_METERS, high.distanceMeters, 1e-9)
        assertEquals(15.0, high.bearingDegrees, 1e-9)
        assertEquals(60.0, high.pitchDegrees, 1e-9)
        assertTrue(high.eyeAltitudeAboveTargetMeters >= Map3DScenicCameraPose.MINIMUM_SAFE_EYE_ALTITUDE_METERS)

        // Minimum distance at maximum tilt still clears >= 30 m above ground.
        val tightest = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters = 1.0,
            bearingDegrees = 360.0,
            pitchDegrees = 180.0,
        )
        assertEquals(60.0, tightest.distanceMeters, 1e-9)
        assertEquals(0.0, tightest.bearingDegrees, 1e-9)
        assertEquals(60.0, tightest.pitchDegrees, 1e-9)
        assertEquals(30.0, tightest.eyeAltitudeAboveTargetMeters, 1e-9)

        // Negative zero and exact multiples of 360 wrap cleanly to +0.0.
        assertEquals(0.0, Map3DScenicCameraPose.normalizeBearing(-0.0), 0.0)
        assertEquals(0.0.toBits(), Map3DScenicCameraPose.normalizeBearing(-0.0).toBits())
        assertEquals(0.0, Map3DScenicCameraPose.normalizeBearing(-720.0), 0.0)
        assertEquals(0.0, Map3DScenicCameraPose.normalizeBearing(720.0), 0.0)
        assertEquals(0.0, Map3DScenicCameraPose.normalizeBearing(-1e-18), 0.0)

        // Half-away-from-zero rounding in screenshotViewArgument matches Swift Double.rounded().
        assertEquals("223,13,39", Map3DScenicCameraPose(222.5, 12.5, 38.5).screenshotViewArgument)

        // NaN and +/-Infinity never leak non-finite numbers.
        val nanPose = Map3DScenicPresetCatalog.clampedPose(Double.NaN, Double.NaN, Double.NaN)
        assertEquals(Map3DScenicCameraPose.DEFAULT_DISTANCE_METERS, nanPose.distanceMeters, 0.0)
        assertEquals(Map3DScenicCameraPose.DEFAULT_BEARING_DEGREES, nanPose.bearingDegrees, 0.0)
        assertEquals(Map3DScenicCameraPose.DEFAULT_PITCH_DEGREES, nanPose.pitchDegrees, 0.0)

        val posInf = Map3DScenicPresetCatalog.clampedPose(
            Double.POSITIVE_INFINITY,
            Double.POSITIVE_INFINITY,
            Double.POSITIVE_INFINITY,
        )
        assertEquals(Map3DScenicCameraPose.CAMERA_FARTHEST_METERS, posInf.distanceMeters, 1e-9)
        assertEquals(0.0, posInf.bearingDegrees, 1e-9)
        assertEquals(60.0, posInf.pitchDegrees, 1e-9)

        val negInf = Map3DScenicPresetCatalog.clampedPose(
            Double.NEGATIVE_INFINITY,
            Double.NEGATIVE_INFINITY,
            Double.NEGATIVE_INFINITY,
        )
        assertEquals(Map3DScenicCameraPose.CAMERA_NEAREST_METERS, negInf.distanceMeters, 1e-9)
        assertEquals(0.0, negInf.bearingDegrees, 1e-9)
        assertEquals(0.0, negInf.pitchDegrees, 1e-9)

        // Clamping a custom out-of-range preset yields a safe preset.
        val extreme = Map3DScenicPreset(
            id = "test-extreme",
            mapID = Map3DScenicMapID.TAIWAN,
            sortOrder = 99,
            latitude = 25.04804,
            longitude = 121.51703,
            distanceMeters = 5.0,
            bearingDegrees = -120.0,
            pitchDegrees = 88.0,
            suggestedTimeOfDay = Map3DScenicTimeOfDay.CLEAR_DAY,
            showsMinimapByDefault = false,
            titleKey = "scenic.preset.test_extreme.title",
            descriptionKey = "scenic.preset.test_extreme.description",
            category = Map3DScenicCategory.URBAN_ELEVATED,
            titleZH = "範例",
            titleEN = "Sample",
            titleJA = "サンプル",
            descriptionZH = "說明",
            descriptionEN = "Desc",
            descriptionJA = "説明",
        )
        assertFalse(extreme.isCameraSafe)
        val safe = Map3DScenicPresetCatalog.clampedPreset(extreme)
        assertTrue(safe.isCameraSafe)
        assertEquals(60.0, safe.distanceMeters, 1e-9)
        assertEquals(240.0, safe.bearingDegrees, 1e-9)
        assertEquals(60.0, safe.pitchDegrees, 1e-9)
    }

    @Test
    fun terrainClearedCameraPreventsGroundClippingBehindEye() {
        val preset = checkNotNull(Map3DScenicPresetCatalog.preset("tw-pingxi-mountain"))

        val hillGround: (Float, Float) -> Float = { x, z ->
            if (hypot(x, z) > 60f) 390f else 100f
        }

        val camera = Map3DScenicPresetCatalog.clampedCamera(
            preset = preset,
            target = Map3DScenicPoint(0f, 50f, 0f),
            viewportWidth = 844f,
            viewportHeight = 390f,
            minimumEyeClearance = Map3DScenicCameraPose.SKYLINE_CLEARANCE_METERS,
            ground = hillGround,
        )
        assertEquals("Target below terrain must lift to drawn ground.", 100f, camera.target.y, 1e-3f)
        assertTrue(
            "Eye must stay above hilly terrain behind the target.",
            camera.eye.y >= hillGround(camera.eye.x, camera.eye.z) + Map3DScenicCameraPose.SKYLINE_CLEARANCE_METERS - 0.01f,
        )
        assertTrue(
            "Camera pitch should steepen toward nadir to clear the hill behind the eye.",
            camera.pitch.toDouble() * 180.0 / PI < preset.pitchDegrees,
        )

        // When even a 0° top-down eye at the preset's distance cannot clear an extreme ridge,
        // distance is raised (within safe bounds) so eye.y still clears terrain + clearance.
        val extremeGround: (Float, Float) -> Float = { _, _ -> 500f }
        val lifted = Map3DScenicPresetCatalog.clampedCamera(
            preset = preset,
            target = Map3DScenicPoint(0f, 0f, 0f),
            viewportWidth = 844f,
            viewportHeight = 390f,
            minimumEyeClearance = 600f,
            ground = extremeGround,
        )
        assertEquals(500f, lifted.target.y, 1e-3f)
        assertEquals(0f, lifted.pitch, 1e-4f)
        assertTrue(lifted.distance >= 600f - 0.01f)
        assertTrue(lifted.eye.y >= 500f + 600f - 0.01f)

        // Non-finite target and viewport are safely sanitized.
        val sanitized = preset.camera(
            lookingAt = Map3DScenicPoint(Float.NaN, Float.POSITIVE_INFINITY, Float.NEGATIVE_INFINITY),
            viewportWidth = Float.NaN,
            viewportHeight = -10f,
            minimumEyeClearance = Float.NEGATIVE_INFINITY,
        )
        assertTrue(sanitized.target.x.isFinite())
        assertTrue(sanitized.target.y.isFinite())
        assertTrue(sanitized.target.z.isFinite())
        assertTrue(sanitized.viewportWidth > 0f)
        assertTrue(sanitized.viewportHeight > 0f)
        assertTrue(sanitized.eye.y - sanitized.target.y >= 30f - 0.01f)
    }

    // MARK: - Filtering, Lookup, Sorting & Bridges

    @Test
    fun filteringLookupAndDeterministicSorting() {
        assertNull(Map3DScenicPresetCatalog.preset("non-existent-preset"))

        // Map key aliases resolve consistently; unlaunched regions return empty.
        assertEquals(
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.HONG_KONG).map { it.id },
            Map3DScenicPresetCatalog.presetsForMapKey("  HONGKONG ").map { it.id },
        )
        assertEquals(
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.FUKUOKA).map { it.id },
            Map3DScenicPresetCatalog.presetsForMapKey("kyushuYamaguchi").map { it.id },
        )
        assertEquals(
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.FUKUOKA).map { it.id },
            Map3DScenicPresetCatalog.presetsForMapKey("kyushu").map { it.id },
        )
        assertEquals(
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.TAIWAN).map { it.id },
            Map3DScenicPresetCatalog.presetsForMapKey("TW").map { it.id },
        )
        assertEquals(
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.ROVANIEMI).map { it.id },
            Map3DScenicPresetCatalog.presetsForMapKey("fi").map { it.id },
        )
        assertTrue(Map3DScenicPresetCatalog.presetsForMapKey("tokyo").isEmpty())
        assertTrue(Map3DScenicPresetCatalog.presetsForMapKey("nagoya").isEmpty())
        assertTrue(Map3DScenicPresetCatalog.presetsForMapKey("").isEmpty())

        // OverseasMap bridge matches Map3DScenicMapID filter; unlaunched map returns empty.
        for (overseas in Map3DScenicOverseasMap.open) {
            val mapID = checkNotNull(Map3DScenicMapID.fromOverseas(overseas))
            assertEquals(
                Map3DScenicPresetCatalog.presets(mapID),
                Map3DScenicPresetCatalog.presetsForOverseas(overseas),
            )
        }
        for (overseas in Map3DScenicOverseasMap.entries.filterNot { it.isOpen }) {
            assertNull(Map3DScenicMapID.fromOverseas(overseas))
            assertEquals(emptyList<Map3DScenicPreset>(), Map3DScenicPresetCatalog.presetsForOverseas(overseas))
        }

        // Combined map + category + timeOfDay + minimapOnly filters.
        assertEquals(
            listOf("tw-taipei-elevated"),
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.TAIWAN, minimapOnly = true).map { it.id },
        )
        assertEquals(
            listOf("tw-changhua-roundhouse"),
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.TAIWAN, timeOfDay = Map3DScenicTimeOfDay.DUSK).map { it.id },
        )
        assertEquals(
            listOf("kansai-kyoto-toji"),
            Map3DScenicPresetCatalog.presets(Map3DScenicMapID.KANSAI, category = Map3DScenicCategory.HERITAGE_LANDMARK).map { it.id },
        )

        // Detected-map prioritization (small Taipei-only bounds vs whole Taiwan vs blank world).
        val taipeiInBounds = Map3DScenicPresetCatalog.presetsForDetectedMap(
            mapID = Map3DScenicMapID.TAIWAN,
            withinBounds = { it.id == "tw-taipei-elevated" },
            withinWorldBoundsOnly = true,
        )
        assertEquals(listOf("tw-taipei-elevated"), taipeiInBounds.map { it.id })
        val taipeiPrioritized = Map3DScenicPresetCatalog.presetsForDetectedMap(
            mapID = Map3DScenicMapID.TAIWAN,
            withinBounds = { it.id == "tw-pingxi-mountain" },
            withinWorldBoundsOnly = false,
        )
        assertEquals("tw-pingxi-mountain", taipeiPrioritized.first().id)
        assertEquals(Map3DScenicPresetCatalog.presets(Map3DScenicMapID.TAIWAN).size, taipeiPrioritized.size)
        assertTrue(Map3DScenicPresetCatalog.presetsForDetectedMap(mapID = null, withinBounds = { true }).isEmpty())

        // Deterministic sorting across all SortOrder modes regardless of input permutation.
        val all = Map3DScenicPresetCatalog.all
        val reversed = all.reversed()
        val rotated = all.drop(5) + all.take(5)
        val interleaved = all.filterIndexed { i, _ -> i % 2 == 0 } + all.filterIndexed { i, _ -> i % 2 == 1 }

        assertEquals(all, Map3DScenicPresetCatalog.sorted(all, by = Map3DScenicPresetCatalog.SortOrder.CANONICAL))
        for (order in Map3DScenicPresetCatalog.SortOrder.entries) {
            val expected = Map3DScenicPresetCatalog.sorted(all, by = order)
            assertEquals("reversed $order", expected, Map3DScenicPresetCatalog.sorted(reversed, by = order))
            assertEquals("rotated $order", expected, Map3DScenicPresetCatalog.sorted(rotated, by = order))
            assertEquals("interleaved $order", expected, Map3DScenicPresetCatalog.sorted(interleaved, by = order))
        }

        val byDistance = Map3DScenicPresetCatalog.sorted(all, by = Map3DScenicPresetCatalog.SortOrder.DISTANCE_ASCENDING)
        for ((a, b) in byDistance.zipWithNext()) {
            assertTrue(a.distanceMeters <= b.distanceMeters)
        }
        val byNorth = Map3DScenicPresetCatalog.sorted(all, by = Map3DScenicPresetCatalog.SortOrder.LATITUDE_DESCENDING)
        assertEquals("fi-rovaniemi-snowfield", byNorth.first().id)
        for ((a, b) in byNorth.zipWithNext()) {
            assertTrue(a.latitude >= b.latitude)
        }

        // CameraSpot bridge & value-equality round-trip.
        val taipei = checkNotNull(Map3DScenicPresetCatalog.preset("tw-taipei-elevated"))
        val spot = taipei.cameraSpot(worldX = 123.0, worldY = 456.0, language = AdvisorLanguage.ENGLISH)
        assertEquals(taipei.titleEN, spot.name)
        assertEquals(taipei.distanceMeters, spot.distance, 1e-6)
        assertTrue(spot.savedIn3D)
        assertEquals(taipei, taipei.copy())
        assertEquals(taipei.hashCode(), taipei.copy().hashCode())
    }

    // MARK: - Trademark, Unlaunched Region & Private String Hygiene Guards

    @Test
    fun noForbiddenOperatorTrademarksUnlaunchedRegionsOrPrivateStrings() {
        val macHomePrefix = listOf("", "Users", "").joinToString("/")
        val linuxHomePrefix = listOf("", "home", "").joinToString("/")

        val forbiddenSubstrings = listOf(
            "台鐵", "臺鐵", "台灣鐵路", "臺灣鐵路",
            "台灣高鐵", "臺灣高鐵",
            "台北捷運", "臺北捷運", "高雄捷運", "桃園捷運", "台中捷運", "臺中捷運", "新北捷運",
            "普悠瑪", "太魯閣", "自強號", "莒光號",
            "港鐵", "九廣鐵路", "機場快綫", "Airport Express",
            "新幹線", "Shinkansen",
            "JR西日本", "JR九州", "JR東海", "JR東日本", "JR West", "JR Kyushu", "JR Central",
            "阪急", "Hankyu", "阪神電", "阪神線", "阪神本線", "阪神難波", "Hanshin",
            "近鐵", "近鉄", "Kintetsu",
            "京阪電", "京阪線", "京阪本線", "Keihan", "南海電", "南海線", "南海本線", "Nankai",
            "大阪メトロ", "Osaka Metro", "御堂筋",
            "芬蘭國鐵", "Fintraffic",
            "東京", "Tokyo", "名古屋", "Nagoya", "札幌", "Sapporo",
            "舊版", "earlier version", "TestFlight", "sandbox", "debug",
            "プレビュー", "デモ", "測試", "範例",
            macHomePrefix, linuxHomePrefix, "file://", "private",
        )
        val forbiddenWordRegex = Regex("""\b(JR|MTR|KCR|TRA|THSR|TRTC|KRTC|TYMC|VR)\b""", RegexOption.IGNORE_CASE)

        val corpus = mutableListOf<Pair<String, String>>()
        for (preset in Map3DScenicPresetCatalog.all) {
            corpus += "${preset.id}.id" to preset.id
            corpus += "${preset.id}.titleKey" to preset.titleKey
            corpus += "${preset.id}.descriptionKey" to preset.descriptionKey
            for (lang in AdvisorLanguage.entries) {
                corpus += "${preset.id}.title($lang)" to preset.title(lang)
                corpus += "${preset.id}.description($lang)" to preset.description(lang)
            }
        }
        for (mapID in Map3DScenicMapID.entries) {
            corpus += "map.${mapID.rawValue}.labelKey" to mapID.labelKey
            for (lang in AdvisorLanguage.entries) {
                corpus += "map.${mapID.rawValue}.title($lang)" to mapID.title(lang)
            }
        }
        for (category in Map3DScenicCategory.entries) {
            corpus += "category.${category.rawValue}.labelKey" to category.labelKey
            for (lang in AdvisorLanguage.entries) {
                corpus += "category.${category.rawValue}.title($lang)" to category.title(lang)
            }
        }
        for (time in Map3DScenicTimeOfDay.entries) {
            corpus += "time.${time.rawValue}.labelKey" to time.labelKey
            for (lang in AdvisorLanguage.entries) {
                corpus += "time.${time.rawValue}.title($lang)" to time.title(lang)
            }
        }

        for ((label, text) in corpus) {
            val lower = text.lowercase()
            for (term in forbiddenSubstrings) {
                assertFalse("$label must not contain forbidden term '$term': $text", lower.contains(term.lowercase()))
            }
            assertFalse("$label must not contain operator abbreviation: $text", forbiddenWordRegex.containsMatchIn(text))
        }

        // Source-level hygiene & pure-Kotlin check.
        val ktSource = StringsAndWiringTestSources.source("Map3DScenicPresetCatalog.kt")
        assertFalse("Catalog must not use .text(", ktSource.contains(".text("))
        assertFalse(ktSource.contains(macHomePrefix))
        assertFalse(ktSource.contains(linuxHomePrefix))
        assertFalse(ktSource.contains("file://"))
        assertFalse("Must stay pure Kotlin without Android imports", Regex("""(?m)^import (android|androidx|com\.google)\.""").containsMatchIn(ktSource))
    }

    // MARK: - Cross-Platform Zero-Drift Checks Against Swift Original

    @Test
    fun allTwelvePresetsMatchSwiftCatalogFieldByField() {
        val blocks = swiftSource.substringAfter("public static let all: [Map3DScenicPreset] = [")
            .substringBefore("\n    ]\n")
            .split("Map3DScenicPreset(")
            .drop(1)
        assertEquals(12, blocks.size)
        assertEquals(blocks.size, Map3DScenicPresetCatalog.all.size)

        fun field(block: String, name: String): String =
            Regex("""(?m)^\s*$name:\s*(.+?)(?:,)?$""").find(block)!!.groupValues[1].trim()

        fun unquote(raw: String): String = raw.removePrefix("\"").removeSuffix("\"")

        for ((block, preset) in blocks.zip(Map3DScenicPresetCatalog.all)) {
            assertEquals(unquote(field(block, "id")), preset.id)
            assertEquals(field(block, "mapID").removePrefix("."), preset.mapID.rawValue)
            assertEquals(field(block, "sortOrder").toInt(), preset.sortOrder)
            assertEquals(field(block, "latitude").toDouble(), preset.latitude, 0.0)
            assertEquals(field(block, "longitude").toDouble(), preset.longitude, 0.0)
            assertEquals(field(block, "distanceMeters").toDouble(), preset.distanceMeters, 0.0)
            assertEquals(field(block, "bearingDegrees").toDouble(), preset.bearingDegrees, 0.0)
            assertEquals(field(block, "pitchDegrees").toDouble(), preset.pitchDegrees, 0.0)
            assertEquals(field(block, "suggestedTimeOfDay").removePrefix("."), preset.suggestedTimeOfDay.rawValue)
            assertEquals(field(block, "showsMinimapByDefault").toBoolean(), preset.showsMinimapByDefault)
            assertEquals(unquote(field(block, "titleKey")), preset.titleKey)
            assertEquals(unquote(field(block, "descriptionKey")), preset.descriptionKey)
            assertEquals(field(block, "category").removePrefix("."), preset.category.rawValue)
            assertEquals(unquote(field(block, "titleZH")), preset.titleZH)
            assertEquals(unquote(field(block, "titleEN")), preset.titleEN)
            assertEquals(unquote(field(block, "titleJA")), preset.titleJA)
            assertEquals(unquote(field(block, "descriptionZH")), preset.descriptionZH)
            assertEquals(unquote(field(block, "descriptionEN")), preset.descriptionEN)
            assertEquals(unquote(field(block, "descriptionJA")), preset.descriptionJA)
        }
    }

    @Test
    fun enumsConstantsAndTrilingualTitlesMatchSwiftSource() {
        fun enumCases(enumDecl: String): List<String> {
            val section = swiftSource.substringAfter(enumDecl).substringBefore("\n}")
            return Regex("""(?m)^\s*case\s+(\w+)(?:\s*=\s*"(\w+)")?""").findAll(section)
                .map { m -> m.groupValues[2].ifEmpty { m.groupValues[1] } }
                .toList()
        }
        assertEquals(enumCases("public enum Map3DScenicMapID:"), Map3DScenicMapID.entries.map { it.rawValue })
        assertEquals(enumCases("public enum Map3DScenicTimeOfDay:"), Map3DScenicTimeOfDay.entries.map { it.rawValue })
        assertEquals(enumCases("public enum Map3DScenicCategory:"), Map3DScenicCategory.entries.map { it.rawValue })
        assertEquals(
            enumCases("public enum SortOrder: String,"),
            Map3DScenicPresetCatalog.SortOrder.entries.map { it.rawValue },
        )

        // Verify camera pose defaults and ranges against Swift source + Map3DCamera + PhotoSpots.
        assertTrue("defaultDistanceMeters: Double = 450" in swiftSource)
        assertTrue("defaultBearingDegrees: Double = 0" in swiftSource)
        assertTrue("defaultPitchDegrees: Double = 38" in swiftSource)
        assertTrue("safePitchDegreesRange: ClosedRange<Double> = 0.0...60.0" in swiftSource)
        assertEquals(450.0, Map3DScenicCameraPose.DEFAULT_DISTANCE_METERS, 0.0)
        assertEquals(0.0, Map3DScenicCameraPose.DEFAULT_BEARING_DEGREES, 0.0)
        assertEquals(38.0, Map3DScenicCameraPose.DEFAULT_PITCH_DEGREES, 0.0)
        assertEquals(0.0, Map3DScenicCameraPose.SAFE_PITCH_DEGREES_RANGE.start, 0.0)
        assertEquals(60.0, Map3DScenicCameraPose.SAFE_PITCH_DEGREES_RANGE.endInclusive, 0.0)

        val cameraSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/Map3DCamera.swift").readText()
        assertTrue("public static let nearest: Float = 60" in cameraSwift)
        assertTrue("public static let farthest: Float = 12_000" in cameraSwift)
        assertEquals(60.0, Map3DScenicCameraPose.CAMERA_NEAREST_METERS, 0.0)
        assertEquals(12_000.0, Map3DScenicCameraPose.CAMERA_FARTHEST_METERS, 0.0)

        val photoSpotsSwift = StringsAndWiringTestSources.repositoryFile("Sources/GamePresentation/PhotoSpots.swift").readText()
        assertTrue("public static let skylineClearance: Float = 30" in photoSpotsSwift)
        assertEquals(30f, Map3DScenicCameraPose.SKYLINE_CLEARANCE_METERS, 0f)

        // Verify every trilingual label and symbolName appears verbatim in Swift.
        for (mapID in Map3DScenicMapID.entries) {
            assertTrue("\"${mapID.labelKey}\"" in swiftSource)
            for (lang in AdvisorLanguage.entries) assertTrue("\"${mapID.title(lang)}\"" in swiftSource)
        }
        for (time in Map3DScenicTimeOfDay.entries) {
            assertTrue("\"${time.labelKey}\"" in swiftSource)
            for (lang in AdvisorLanguage.entries) assertTrue("\"${time.title(lang)}\"" in swiftSource)
        }
        for (category in Map3DScenicCategory.entries) {
            assertTrue("\"${category.labelKey}\"" in swiftSource)
            assertTrue("\"${category.symbolName}\"" in swiftSource)
            for (lang in AdvisorLanguage.entries) assertTrue("\"${category.title(lang)}\"" in swiftSource)
        }
    }

    @Test
    fun swiftCatalogSourceHashLockMatchesPortedContract() {
        assertEquals(
            "Map3DScenicPresetCatalog.swift changed on iOS — port the diff to Kotlin before updating this hash lock.",
            IOS_SWIFT_HASH,
            fnv1a64(stripSwiftCommentsAndWhitespace(swiftSource)),
        )
    }

    private fun stripSwiftCommentsAndWhitespace(text: String): String {
        val out = StringBuilder(text.length)
        var i = 0
        val n = text.length
        var inStr = false
        while (i < n) {
            val c = text[i]
            if (inStr) {
                out.append(c)
                if (c == '\\' && i + 1 < n) {
                    out.append(text[i + 1])
                    i += 2
                    continue
                }
                if (c == '"') inStr = false
                i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '/') {
                while (i < n && text[i] != '\n') i++
                continue
            }
            if (c == '/' && i + 1 < n && text[i + 1] == '*') {
                var depth = 1
                i += 2
                while (i < n && depth > 0) {
                    if (text[i] == '/' && i + 1 < n && text[i + 1] == '*') {
                        depth++
                        i += 2
                    } else if (text[i] == '*' && i + 1 < n && text[i + 1] == '/') {
                        depth--
                        i += 2
                    } else {
                        i++
                    }
                }
                continue
            }
            if (c == '"') {
                inStr = true
                out.append(c)
                i++
                continue
            }
            if (!c.isWhitespace()) out.append(c)
            i++
        }
        return out.toString()
    }

    private fun fnv1a64(text: String): String {
        var digest = 0xCBF29CE484222325uL
        for (byte in text.encodeToByteArray()) {
            digest = (digest xor byte.toUByte().toULong()) * 0x100000001B3uL
        }
        return digest.toString(16).padStart(16, '0')
    }

    private companion object {
        const val IOS_SWIFT_HASH = "c6f184e9dc2de82c"
    }
}
