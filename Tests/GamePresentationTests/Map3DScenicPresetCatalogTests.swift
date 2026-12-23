import Foundation
import GameCore
@testable import GamePresentation
import XCTest

final class Map3DScenicPresetCatalogTests: XCTestCase {
    private static let repoRoot = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()

    // MARK: - Catalog Completeness & Uniqueness

    func testCatalogCountUniquenessAndFullOpenMapCoverage() {
        let presets = Map3DScenicPresetCatalog.all
        XCTAssertGreaterThanOrEqual(presets.count, 10)
        XCTAssertLessThanOrEqual(presets.count, 12)
        XCTAssertEqual(presets.count, 12)

        // IDs and neutral localization keys must be strictly unique and non-empty.
        XCTAssertEqual(Set(presets.map(\.id)).count, presets.count, "Preset IDs must be unique.")
        XCTAssertEqual(Set(presets.map(\.titleKey)).count, presets.count, "Title keys must be unique.")
        XCTAssertEqual(Set(presets.map(\.descriptionKey)).count, presets.count, "Description keys must be unique.")

        for preset in presets {
            XCTAssertFalse(preset.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            XCTAssertTrue(preset.titleKey.hasPrefix("scenic.preset."), "\(preset.id) titleKey format")
            XCTAssertTrue(preset.titleKey.hasSuffix(".title"), "\(preset.id) titleKey suffix")
            XCTAssertTrue(preset.descriptionKey.hasPrefix("scenic.preset."), "\(preset.id) descriptionKey format")
            XCTAssertTrue(preset.descriptionKey.hasSuffix(".description"), "\(preset.id) descriptionKey suffix")
            XCTAssertEqual(Map3DScenicPresetCatalog.preset(id: preset.id), preset)
        }

        // Every shipped real-world map (Taiwan + OverseasMaps.open) must be covered.
        let expectedMapIDs: Set<Map3DScenicMapID> = Set([.taiwan] + OverseasMaps.open.compactMap { Map3DScenicMapID($0) })
        XCTAssertEqual(Set(Map3DScenicMapID.allCases), expectedMapIDs)
        XCTAssertEqual(Map3DScenicPresetCatalog.coveredMapIDs, Map3DScenicMapID.allCases)
        for mapID in Map3DScenicMapID.allCases {
            XCTAssertFalse(
                Map3DScenicPresetCatalog.presets(for: mapID).isEmpty,
                "Shipped map \(mapID.rawValue) must have at least one scenic preset."
            )
        }

        // IAPRegion and RailDiscoveryRegion cross-mappings stay aligned.
        let mappedIAPRegions = Set(Map3DScenicMapID.allCases.compactMap(\.iapRegion))
        XCTAssertEqual(mappedIAPRegions, Set(IAPRegion.allCases))
        XCTAssertNil(Map3DScenicMapID.rovaniemi.iapRegion)
        XCTAssertEqual(Set(Map3DScenicMapID.allCases.map(\.discoveryRegion)), Set(RailDiscoveryRegion.allCases))

        // Every landscape category, key lighting moods, and minimap modes are represented.
        for category in Map3DScenicCategory.allCases {
            XCTAssertFalse(
                Map3DScenicPresetCatalog.presets(in: category).isEmpty,
                "Category \(category.rawValue) should be represented in the catalog."
            )
        }
        let times = Set(presets.map(\.suggestedTimeOfDay))
        XCTAssertTrue(times.contains(.clearDay))
        XCTAssertTrue(times.contains(.dusk))
        XCTAssertTrue(times.contains(.night))
        XCTAssertTrue(presets.contains(where: \.showsMinimapByDefault))
        XCTAssertTrue(presets.contains(where: { !$0.showsMinimapByDefault }))
    }

    func testTrilingualCopyAndMetadataAreComplete() {
        for language in DisplayLanguage.allCases {
            for mapID in Map3DScenicMapID.allCases {
                XCTAssertFalse(mapID.title(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertTrue(mapID.labelKey.hasPrefix("scenic.map."))
            }
            for timeOfDay in Map3DScenicTimeOfDay.allCases {
                XCTAssertFalse(timeOfDay.title(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertTrue(timeOfDay.labelKey.hasPrefix("scenic.time."))
                XCTAssertEqual(timeOfDay.preferredWeather, .clear)
            }
            for category in Map3DScenicCategory.allCases {
                XCTAssertFalse(category.title(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                XCTAssertFalse(category.symbolName.isEmpty)
                XCTAssertTrue(category.labelKey.hasPrefix("scenic.category."))
            }
            for preset in Map3DScenicPresetCatalog.all {
                XCTAssertFalse(preset.title(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(preset.id) title (\(language))")
                XCTAssertFalse(preset.description(in: language).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "\(preset.id) description (\(language))")
            }
        }
    }

    // MARK: - Geographic Boundary Cross-Validation

    func testEveryPresetFallsInsideShippedRealWorldMapExtentsAndWorldBounds() throws {
        // 1. Taiwan: cross-check against WholeTaiwan constants and GameWorld.newWholeTaiwanGame().
        XCTAssertEqual(
            Map3DScenicMapID.taiwan.coordinateExtent,
            MapPack.Extent(
                north: WholeTaiwan.north,
                south: WholeTaiwan.south,
                west: WholeTaiwan.west,
                east: WholeTaiwan.east
            )
        )
        let taiwanWorld = GameWorld.newWholeTaiwanGame()
        let taiwanFrame = try XCTUnwrap(RealWorldFrame(world: taiwanWorld))
        let taiwanRegion = WorldRegion(bounds: WholeTaiwan.bounds)

        for preset in Map3DScenicPresetCatalog.presets(for: .taiwan) {
            XCTAssertTrue(preset.isWithinMapExtent, "\(preset.id) outside WholeTaiwan extent")
            XCTAssertTrue(preset.isWithinWorld(taiwanWorld), "\(preset.id) outside WholeTaiwan world bounds")
            let pt = taiwanFrame.worldPosition(latitude: preset.latitude, longitude: preset.longitude)
            XCTAssertGreaterThanOrEqual(pt.x, taiwanRegion.minX, "\(preset.id) world X < minX")
            XCTAssertLessThanOrEqual(pt.x, taiwanRegion.maxX, "\(preset.id) world X > maxX")
            XCTAssertGreaterThanOrEqual(pt.y, taiwanRegion.minY, "\(preset.id) world Y < minY")
            XCTAssertLessThanOrEqual(pt.y, taiwanRegion.maxY, "\(preset.id) world Y > maxY")
        }

        // 2. Overseas maps: load actual shipped pack.json manifests from the repository.
        for overseas in OverseasMaps.open.sorted(by: { $0.rawValue < $1.rawValue }) {
            let mapID = try XCTUnwrap(Map3DScenicMapID(overseas), overseas.rawValue)
            let manifestURL = Self.repoRoot
                .appendingPathComponent("RailwayGameApp/Resources/MapPacks")
                .appendingPathComponent(overseas.packFolder)
                .appendingPathComponent("pack.json")
            let manifestData = try Data(contentsOf: manifestURL)
            let shippedExtent = try MapPack.extent(ofManifest: manifestData)
            let shippedLayout = try XCTUnwrap(MapPack.Layout(manifest: manifestData), "\(overseas.rawValue) layout")

            XCTAssertEqual(
                mapID.coordinateExtent,
                shippedExtent,
                "\(mapID.rawValue) coordinateExtent must match shipped MapPacks/\(overseas.packFolder)/pack.json"
            )

            let frame = RealWorldFrame(anchor: shippedLayout.anchor, bounds: shippedLayout.anchorBounds ?? shippedLayout.bounds)
            let worldRegion = WorldRegion(bounds: shippedLayout.bounds)

            let mapPresets = Map3DScenicPresetCatalog.presets(for: mapID)
            XCTAssertFalse(mapPresets.isEmpty, "\(mapID.rawValue) should have presets")
            for preset in mapPresets {
                XCTAssertTrue(
                    shippedExtent.holds(latitude: preset.latitude, longitude: preset.longitude),
                    "\(preset.id) (\(preset.latitude), \(preset.longitude)) outside shipped \(overseas.rawValue) extent"
                )
                let pt = frame.worldPosition(latitude: preset.latitude, longitude: preset.longitude)
                XCTAssertGreaterThanOrEqual(pt.x, worldRegion.minX, "\(preset.id) world X < minX")
                XCTAssertLessThanOrEqual(pt.x, worldRegion.maxX, "\(preset.id) world X > maxX")
                XCTAssertGreaterThanOrEqual(pt.y, worldRegion.minY, "\(preset.id) world Y < minY")
                XCTAssertLessThanOrEqual(pt.y, worldRegion.maxY, "\(preset.id) world Y > maxY")
            }
        }

        // 3. Cross-check against RailDiscoveryRegion bounds and CountryLookup detection.
        for preset in Map3DScenicPresetCatalog.all {
            let bounds = preset.mapID.discoveryRegion.coordinateBounds
            XCTAssertGreaterThanOrEqual(preset.latitude, bounds.minLatitude, "\(preset.id) lat below discovery bounds")
            XCTAssertLessThanOrEqual(preset.latitude, bounds.maxLatitude, "\(preset.id) lat above discovery bounds")
            XCTAssertGreaterThanOrEqual(preset.longitude, bounds.minLongitude, "\(preset.id) lon below discovery bounds")
            XCTAssertLessThanOrEqual(preset.longitude, bounds.maxLongitude, "\(preset.id) lon above discovery bounds")

            let anchor = try XCTUnwrap(GeoAnchor(latitudeDegrees: preset.latitude, longitudeDegrees: preset.longitude))
            XCTAssertEqual(
                Map3DScenicMapID.detect(for: anchor),
                preset.mapID,
                "\(preset.id) anchor did not resolve back to \(preset.mapID.rawValue)"
            )
        }
    }

    func testMapExtentContainsRejectsOutOfBoundsAndNonFiniteCoordinates() {
        XCTAssertFalse(Map3DScenicMapID.taiwan.contains(latitude: 35.6812, longitude: 139.7671))
        XCTAssertFalse(Map3DScenicMapID.hongKong.contains(latitude: 25.04804, longitude: 121.51703))
        XCTAssertFalse(Map3DScenicMapID.kansai.contains(latitude: 33.58970, longitude: 130.42070))
        XCTAssertFalse(Map3DScenicMapID.fukuoka.contains(latitude: 34.70190, longitude: 135.49590))
        XCTAssertFalse(Map3DScenicMapID.rovaniemi.contains(latitude: 60.1699, longitude: 24.9384))
        XCTAssertFalse(Map3DScenicMapID.taiwan.contains(latitude: .nan, longitude: 121.5))
        XCTAssertFalse(Map3DScenicMapID.taiwan.contains(latitude: 25.0, longitude: .infinity))
    }

    // MARK: - Camera Safety & Extreme Clamping

    func testAllOfficialPresetsHaveSafeCameraFraming() {
        for preset in Map3DScenicPresetCatalog.all {
            XCTAssertTrue(preset.isCameraSafe, "\(preset.id) must already be within safe camera bounds.")
            XCTAssertEqual(preset.clamped(), preset, "\(preset.id) should not change under clamping.")

            let pose = preset.clampedCameraPose
            XCTAssertTrue(Map3DScenicCameraPose.safeDistanceRange.contains(pose.distanceMeters), "\(preset.id) distance")
            XCTAssertGreaterThanOrEqual(pose.bearingDegrees, 0.0, "\(preset.id) bearing low")
            XCTAssertLessThan(pose.bearingDegrees, 360.0, "\(preset.id) bearing high")
            XCTAssertTrue(Map3DScenicCameraPose.safePitchDegreesRange.contains(pose.pitchDegrees), "\(preset.id) pitch")
            XCTAssertGreaterThanOrEqual(
                pose.eyeAltitudeAboveTargetMeters,
                Map3DScenicCameraPose.minimumSafeEyeAltitudeMeters - 1e-9,
                "\(preset.id) eye altitude must clear ground"
            )
            XCTAssertNotNil(
                Map3DScreenshotView(pose.screenshotViewArgument),
                "\(preset.id) screenshot view argument should parse cleanly"
            )
        }
    }

    func testCameraPoseClampingHandlesExtremeAndNonFiniteInputs() {
        // Underflow distance, negative bearing, negative pitch.
        let low = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: -500,
            bearingDegrees: -45,
            pitchDegrees: -30
        )
        XCTAssertEqual(low.distanceMeters, Double(Map3DCamera.nearest), accuracy: 1e-9)
        XCTAssertEqual(low.bearingDegrees, 315.0, accuracy: 1e-9)
        XCTAssertEqual(low.pitchDegrees, 0.0, accuracy: 1e-9)
        XCTAssertEqual(low.eyeAltitudeAboveTargetMeters, Double(Map3DCamera.nearest), accuracy: 1e-9)

        // Overflow distance, multi-revolution bearing, over-tilted pitch (would clip horizon/ground).
        let high = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: 250_000,
            bearingDegrees: 1_095,
            pitchDegrees: 95
        )
        XCTAssertEqual(high.distanceMeters, Double(Map3DCamera.farthest), accuracy: 1e-9)
        XCTAssertEqual(high.bearingDegrees, 15.0, accuracy: 1e-9)
        XCTAssertEqual(high.pitchDegrees, 60.0, accuracy: 1e-9)
        XCTAssertGreaterThanOrEqual(high.eyeAltitudeAboveTargetMeters, Map3DScenicCameraPose.minimumSafeEyeAltitudeMeters)

        // Minimum distance at maximum tilt still clears >= 30 m above ground.
        let tightest = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: 1,
            bearingDegrees: 360,
            pitchDegrees: 180
        )
        XCTAssertEqual(tightest.distanceMeters, 60.0, accuracy: 1e-9)
        XCTAssertEqual(tightest.bearingDegrees, 0.0, accuracy: 1e-9)
        XCTAssertEqual(tightest.pitchDegrees, 60.0, accuracy: 1e-9)
        XCTAssertEqual(tightest.eyeAltitudeAboveTargetMeters, 30.0, accuracy: 1e-9)

        // Negative zero and exact multiples of 360 wrap cleanly to +0.0.
        XCTAssertEqual(Map3DScenicCameraPose.normalizeBearing(-0.0), 0.0)
        XCTAssertEqual(Map3DScenicCameraPose.normalizeBearing(-720.0), 0.0)
        XCTAssertEqual(Map3DScenicCameraPose.normalizeBearing(720.0), 0.0)
        XCTAssertEqual(Map3DScenicCameraPose.normalizeBearing(-1e-18), 0.0)

        // NaN and +/-Infinity never leak non-finite numbers.
        let nanPose = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: .nan,
            bearingDegrees: .nan,
            pitchDegrees: .nan
        )
        XCTAssertEqual(nanPose.distanceMeters, Map3DScenicCameraPose.defaultDistanceMeters)
        XCTAssertEqual(nanPose.bearingDegrees, Map3DScenicCameraPose.defaultBearingDegrees)
        XCTAssertEqual(nanPose.pitchDegrees, Map3DScenicCameraPose.defaultPitchDegrees)

        let posInf = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: .infinity,
            bearingDegrees: .infinity,
            pitchDegrees: .infinity
        )
        XCTAssertEqual(posInf.distanceMeters, Double(Map3DCamera.farthest), accuracy: 1e-9)
        XCTAssertEqual(posInf.bearingDegrees, 0.0, accuracy: 1e-9)
        XCTAssertEqual(posInf.pitchDegrees, 60.0, accuracy: 1e-9)

        let negInf = Map3DScenicPresetCatalog.clampedPose(
            distanceMeters: -.infinity,
            bearingDegrees: -.infinity,
            pitchDegrees: -.infinity
        )
        XCTAssertEqual(negInf.distanceMeters, Double(Map3DCamera.nearest), accuracy: 1e-9)
        XCTAssertEqual(negInf.bearingDegrees, 0.0, accuracy: 1e-9)
        XCTAssertEqual(negInf.pitchDegrees, 0.0, accuracy: 1e-9)

        // Clamping a custom out-of-range Map3DScenicPreset yields a safe preset.
        let extreme = Map3DScenicPreset(
            id: "test-extreme",
            mapID: .taiwan,
            sortOrder: 99,
            latitude: 25.04804,
            longitude: 121.51703,
            distanceMeters: 5,
            bearingDegrees: -120,
            pitchDegrees: 88,
            suggestedTimeOfDay: .clearDay,
            showsMinimapByDefault: false,
            titleKey: "scenic.preset.test_extreme.title",
            descriptionKey: "scenic.preset.test_extreme.description",
            category: .urbanElevated,
            titleZH: "測試",
            titleEN: "Test",
            titleJA: "テスト",
            descriptionZH: "說明",
            descriptionEN: "Desc",
            descriptionJA: "説明"
        )
        XCTAssertFalse(extreme.isCameraSafe)
        let safe = Map3DScenicPresetCatalog.clampedPreset(extreme)
        XCTAssertTrue(safe.isCameraSafe)
        XCTAssertEqual(safe.distanceMeters, 60.0, accuracy: 1e-9)
        XCTAssertEqual(safe.bearingDegrees, 240.0, accuracy: 1e-9)
        XCTAssertEqual(safe.pitchDegrees, 60.0, accuracy: 1e-9)
    }

    func testTerrainClearedCameraPreventsGroundClippingBehindEye() throws {
        let preset = try XCTUnwrap(Map3DScenicPresetCatalog.preset(id: "tw-pingxi-mountain"))

        // Flat ground at 100 m, with a steep 390 m ridge behind the camera's initial oblique eye
        // (at 380 m distance and 44° tilt, initial eye is at 100 + 380 * cos(44°) ≈ 373.3 m < 390 + 30 = 420 m,
        // while directly overhead at 0° tilt eye reaches 100 + 380 = 480 m >= 420 m).
        let hillGround: (_ x: Float, _ z: Float) -> Float = { x, z in
            let distFromTarget = hypotf(x, z)
            return distFromTarget > 60 ? 390 : 100
        }

        let camera = Map3DScenicPresetCatalog.clampedCamera(
            for: preset,
            target: Map3DPoint(0, 50, 0), // Below local terrain: must lift onto ground.
            viewport: (844, 390),
            minimumEyeClearance: PhotoSpots.skylineClearance,
            ground: hillGround
        )
        XCTAssertEqual(camera.target.y, 100, accuracy: 1e-3, "Target below terrain must lift to drawn ground.")
        XCTAssertGreaterThanOrEqual(
            camera.eye.y,
            hillGround(camera.eye.x, camera.eye.z) + PhotoSpots.skylineClearance - 0.01,
            "Eye must stay above hilly terrain behind the target."
        )
        XCTAssertLessThan(
            Double(camera.pitch ?? 0) * 180 / .pi,
            preset.pitchDegrees,
            "Camera pitch should steepen toward nadir to clear the hill behind the eye."
        )

        // When even a 0° top-down eye at the preset's distance cannot clear an extreme ridge,
        // distance is raised (within safe bounds) so eye.y still clears terrain + clearance.
        let extremeGround: (_ x: Float, _ z: Float) -> Float = { _, _ in 500 }
        let lifted = Map3DScenicPresetCatalog.clampedCamera(
            for: preset,
            target: Map3DPoint(0, 0, 0),
            viewport: (844, 390),
            minimumEyeClearance: 600, // Exceeds 380 m preset distance even at nadir.
            ground: extremeGround
        )
        XCTAssertEqual(lifted.target.y, 500, accuracy: 1e-3)
        XCTAssertEqual(lifted.pitch ?? -1, 0, accuracy: 1e-4)
        XCTAssertGreaterThanOrEqual(lifted.distance, 600 - 0.01)
        XCTAssertGreaterThanOrEqual(lifted.eye.y, 500 + 600 - 0.01)

        // Non-finite target and viewport are safely sanitized.
        let sanitized = preset.camera(
            lookingAt: Map3DPoint(.nan, .infinity, -.infinity),
            viewport: (.nan, -10),
            minimumEyeClearance: -.infinity
        )
        XCTAssertTrue(sanitized.target.x.isFinite)
        XCTAssertTrue(sanitized.target.y.isFinite)
        XCTAssertTrue(sanitized.target.z.isFinite)
        XCTAssertGreaterThan(sanitized.viewport.width, 0)
        XCTAssertGreaterThan(sanitized.viewport.height, 0)
        XCTAssertGreaterThanOrEqual(sanitized.eye.y - sanitized.target.y, 30 - 0.01)
    }

    // MARK: - Filtering, Lookup, Sorting & Bridges

    func testFilteringLookupAndDeterministicSorting() throws {
        XCTAssertNil(Map3DScenicPresetCatalog.preset(id: "non-existent-preset"))

        // Map key aliases resolve consistently; unlaunched regions return empty.
        XCTAssertEqual(
            Map3DScenicPresetCatalog.presets(forMapKey: "  HONGKONG ").map(\.id),
            Map3DScenicPresetCatalog.presets(for: .hongKong).map(\.id)
        )
        XCTAssertEqual(
            Map3DScenicPresetCatalog.presets(forMapKey: "kyushuYamaguchi").map(\.id),
            Map3DScenicPresetCatalog.presets(for: .fukuoka).map(\.id)
        )
        XCTAssertEqual(
            Map3DScenicPresetCatalog.presets(forMapKey: "kyushu").map(\.id),
            Map3DScenicPresetCatalog.presets(for: .fukuoka).map(\.id)
        )
        XCTAssertTrue(Map3DScenicPresetCatalog.presets(forMapKey: "tokyo").isEmpty)
        XCTAssertTrue(Map3DScenicPresetCatalog.presets(forMapKey: "nagoya").isEmpty)
        XCTAssertTrue(Map3DScenicPresetCatalog.presets(forMapKey: "").isEmpty)

        // OverseasMap bridge matches Map3DScenicMapID filter.
        for overseas in OverseasMaps.open {
            XCTAssertEqual(
                Map3DScenicPresetCatalog.presets(forOverseas: overseas),
                Map3DScenicPresetCatalog.presets(for: try XCTUnwrap(Map3DScenicMapID(overseas)))
            )
        }
        // Decision 1855: a map not open yet has none.
        for overseas in OverseasMap.allCases where !OverseasMaps.open.contains(overseas) {
            XCTAssertNil(Map3DScenicMapID(overseas))
            XCTAssertEqual(Map3DScenicPresetCatalog.presets(forOverseas: overseas), [])
        }

        // Combined map + category + timeOfDay + minimapOnly filters.
        let taiwanMinimap = Map3DScenicPresetCatalog.presets(for: .taiwan, minimapOnly: true)
        XCTAssertEqual(taiwanMinimap.map(\.id), ["tw-taipei-elevated"])

        let taiwanDusk = Map3DScenicPresetCatalog.presets(for: .taiwan, timeOfDay: .dusk)
        XCTAssertEqual(taiwanDusk.map(\.id), ["tw-changhua-roundhouse"])

        let kansaiHeritage = Map3DScenicPresetCatalog.presets(for: .kansai, category: .heritageLandmark)
        XCTAssertEqual(kansaiHeritage.map(\.id), ["kansai-kyoto-toji"])

        // World detection: Whole Taiwan returns Taiwan presets; small Taipei box puts Taipei first; blank returns empty.
        let wholeTaiwan = GameWorld.newWholeTaiwanGame()
        XCTAssertEqual(
            Map3DScenicPresetCatalog.presets(for: wholeTaiwan, withinWorldBoundsOnly: true).map(\.id),
            Map3DScenicPresetCatalog.presets(for: .taiwan).map(\.id)
        )

        let smallBounds = try WorldBounds(width: 16_384 * 64, height: 16_384 * 64)
        var taipeiOnlyWorld = GameWorld(bounds: smallBounds, economy: GameEconomy(balance: 1_000_000_000))
        taipeiOnlyWorld.setGeoAnchor(try XCTUnwrap(GeoAnchor(latitudeDegrees: 25.04804, longitudeDegrees: 121.51703)))
        let taipeiInBounds = Map3DScenicPresetCatalog.presets(for: taipeiOnlyWorld, withinWorldBoundsOnly: true)
        XCTAssertEqual(taipeiInBounds.map(\.id), ["tw-taipei-elevated"])
        let taipeiPrioritized = Map3DScenicPresetCatalog.presets(for: taipeiOnlyWorld, withinWorldBoundsOnly: false)
        XCTAssertEqual(taipeiPrioritized.first?.id, "tw-taipei-elevated")
        XCTAssertEqual(taipeiPrioritized.count, Map3DScenicPresetCatalog.presets(for: .taiwan).count)

        let blankWorld = GameWorld(bounds: smallBounds, economy: GameEconomy(balance: 1_000_000_000))
        XCTAssertNil(Map3DScenicMapID.detect(for: blankWorld))
        XCTAssertTrue(Map3DScenicPresetCatalog.presets(for: blankWorld).isEmpty)

        // Deterministic sorting across all SortOrder modes regardless of input permutation.
        let all = Map3DScenicPresetCatalog.all
        let reversed = Array(all.reversed())
        let rotated = Array(all.dropFirst(5) + all.prefix(5))
        let interleaved = stride(from: 0, to: all.count, by: 2).map { all[$0] }
            + stride(from: 1, to: all.count, by: 2).map { all[$0] }

        XCTAssertEqual(Map3DScenicPresetCatalog.sorted(all, by: .canonical), all)
        for order in Map3DScenicPresetCatalog.SortOrder.allCases {
            let expected = Map3DScenicPresetCatalog.sorted(all, by: order)
            XCTAssertEqual(Map3DScenicPresetCatalog.sorted(reversed, by: order), expected, "reversed \(order)")
            XCTAssertEqual(Map3DScenicPresetCatalog.sorted(rotated, by: order), expected, "rotated \(order)")
            XCTAssertEqual(Map3DScenicPresetCatalog.sorted(interleaved, by: order), expected, "interleaved \(order)")
        }

        // Verify distanceAscending and latitudeDescending monotonicity.
        let byDistance = Map3DScenicPresetCatalog.sorted(all, by: .distanceAscending)
        for (a, b) in zip(byDistance, byDistance.dropFirst()) {
            XCTAssertLessThanOrEqual(a.distanceMeters, b.distanceMeters)
        }
        let byNorth = Map3DScenicPresetCatalog.sorted(all, by: .latitudeDescending)
        XCTAssertEqual(byNorth.first?.id, "fi-rovaniemi-snowfield")
        for (a, b) in zip(byNorth, byNorth.dropFirst()) {
            XCTAssertGreaterThanOrEqual(a.latitude, b.latitude)
        }

        // Bridge to CameraSpot & Codable round-trip.
        let frame = try XCTUnwrap(RealWorldFrame(world: wholeTaiwan))
        let taipei = try XCTUnwrap(Map3DScenicPresetCatalog.preset(id: "tw-taipei-elevated"))
        let spot = taipei.cameraSpot(in: frame, language: .english)
        XCTAssertEqual(spot.name, taipei.titleEN)
        XCTAssertEqual(spot.distance, taipei.distanceMeters, accuracy: 1e-6)
        XCTAssertTrue(spot.savedIn3D)

        let encoded = try JSONEncoder().encode(taipei)
        let decoded = try JSONDecoder().decode(Map3DScenicPreset.self, from: encoded)
        XCTAssertEqual(decoded, taipei)
    }

    // MARK: - Trademark, Unlaunched Region & Private String Hygiene Guards

    func testNoForbiddenOperatorTrademarksUnlaunchedRegionsOrPrivateStrings() throws {
        let macHomePrefix = ["", "Users", ""].joined(separator: "/")
        let linuxHomePrefix = ["", "home", ""].joined(separator: "/")

        // Substring blocklist: railway operator company names, branded services,
        // unlaunched regions (Apple 2.3.1(a)), and internal/private strings.
        let forbiddenSubstrings = [
            // Operator names & branded trains / lines (IAP-0 5A)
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
            // Unlaunched regions (Apple 2.3.1(a))
            "東京", "Tokyo", "名古屋", "Nagoya", "札幌", "Sapporo",
            // Internal / review-unsafe / local paths
            "舊版", "earlier version", "TestFlight", "sandbox", "debug",
            "プレビュー", "デモ", "測試", "範例",
            macHomePrefix, linuxHomePrefix, "file://", "private",
        ]

        // Standalone word-boundary abbreviations for railway operators.
        let forbiddenWordRegex = try NSRegularExpression(
            pattern: #"\b(JR|MTR|KCR|TRA|THSR|TRTC|KRTC|TYMC|VR)\b"#,
            options: [.caseInsensitive]
        )

        var corpus: [(label: String, text: String)] = []
        for preset in Map3DScenicPresetCatalog.all {
            corpus.append(("\(preset.id).id", preset.id))
            corpus.append(("\(preset.id).titleKey", preset.titleKey))
            corpus.append(("\(preset.id).descriptionKey", preset.descriptionKey))
            for lang in DisplayLanguage.allCases {
                corpus.append(("\(preset.id).title(\(lang))", preset.title(in: lang)))
                corpus.append(("\(preset.id).description(\(lang))", preset.description(in: lang)))
            }
        }
        for mapID in Map3DScenicMapID.allCases {
            corpus.append(("map.\(mapID.rawValue).labelKey", mapID.labelKey))
            for lang in DisplayLanguage.allCases {
                corpus.append(("map.\(mapID.rawValue).title(\(lang))", mapID.title(in: lang)))
            }
        }
        for category in Map3DScenicCategory.allCases {
            corpus.append(("category.\(category.rawValue).labelKey", category.labelKey))
            for lang in DisplayLanguage.allCases {
                corpus.append(("category.\(category.rawValue).title(\(lang))", category.title(in: lang)))
            }
        }
        for time in Map3DScenicTimeOfDay.allCases {
            corpus.append(("time.\(time.rawValue).labelKey", time.labelKey))
            for lang in DisplayLanguage.allCases {
                corpus.append(("time.\(time.rawValue).title(\(lang))", time.title(in: lang)))
            }
        }

        for entry in corpus {
            let lower = entry.text.lowercased()
            for term in forbiddenSubstrings {
                XCTAssertFalse(
                    lower.contains(term.lowercased()),
                    "\(entry.label) must not contain forbidden term '\(term)': \(entry.text)"
                )
            }
            let range = NSRange(entry.text.startIndex..<entry.text.endIndex, in: entry.text)
            let match = forbiddenWordRegex.firstMatch(in: entry.text, options: [], range: range)
            XCTAssertNil(
                match,
                "\(entry.label) must not contain operator abbreviation: \(entry.text)"
            )
        }

        // Source-level hygiene check on Map3DScenicPresetCatalog.swift:
        // zero `.text(` calls (keeps extract.py Japanese coverage at 0 fallbacks)
        // and zero local machine path leaks.
        let sourceURL = Self.repoRoot.appendingPathComponent("Sources/GamePresentation/Map3DScenicPresetCatalog.swift")
        let sourceText = try String(contentsOf: sourceURL, encoding: .utf8)
        XCTAssertFalse(sourceText.contains(".text("), "Catalog must use pure-data trilingual switches / keys rather than .text(...)")
        XCTAssertFalse(sourceText.contains(macHomePrefix), "Catalog source must never contain local paths.")
        XCTAssertFalse(sourceText.contains(linuxHomePrefix), "Catalog source must never contain local paths.")
        XCTAssertFalse(sourceText.contains("file://"), "Catalog source must never contain local file URLs.")
    }
}
