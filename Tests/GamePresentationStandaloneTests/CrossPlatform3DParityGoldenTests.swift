import Foundation
import GameCore
@testable import GamePresentation
import XCTest

/// Decision 2590: Swift-side 1:1 cross-platform 3D parity golden test suite.
///
/// Mirrors every fixed-seed golden vector, Y-south coordinate sign invariant,
/// cross-region boundary clamp, and NaN/Inf/Int32 edge-case regression from
/// Android's `CrossPlatform3DParityGuardTest.kt`, locking both platforms to
/// identical outputs without introducing any new player-facing strings or
/// GameCore changes.
final class CrossPlatform3DParityGoldenTests: XCTestCase {
    func testCameraAndEngineConstantsMatchCrossPlatformContract() {
        XCTAssertEqual(Map3DCamera.nearest, 60)
        XCTAssertEqual(Map3DCamera.farthest, 12_000)
        XCTAssertEqual(Map3DCamera.fieldOfView, 35 * .pi / 180, accuracy: 1e-6)
        XCTAssertEqual(Map3DCamera.mostLean, 80 * .pi / 180, accuracy: 1e-6)
        XCTAssertEqual(Map3DCamera.leanHoldsTo, 1_200)
        XCTAssertEqual(Map3DCamera.leanGoneFrom, 2_400)
        XCTAssertEqual(Map3DCamera.leanClearance, 10)

        XCTAssertEqual(Map3DSpeedSense.referenceTopSpeed, 300 / 3.6, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.defaultTopSpeed, 130 / 3.6, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.absoluteShare, 0.6)
        XCTAssertEqual(Map3DSpeedSense.relativeShare, 0.4)
        XCTAssertEqual(Map3DSpeedSense.lensStartSpeed, 50 / 3.6, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.widestLensLandscape, 84 * .pi / 180, accuracy: 1e-6)
        XCTAssertEqual(Map3DSpeedSense.widestLensPortrait, 90 * .pi / 180, accuracy: 1e-6)

        XCTAssertEqual(Map3DSkylineBeacons.leastHeight, 120)
        XCTAssertEqual(Map3DSkylineBeacons.mostOnAMap, 18)
        XCTAssertEqual(Map3DSkylineBeacons.mostTriangles, 16_000)
        XCTAssertEqual(Map3DSkylineBeacons.clearTo, 1_500)
        XCTAssertEqual(Map3DSkylineBeacons.airScale, 7_250)
        XCTAssertEqual(Map3DSkylineBeacons.fadesFrom, 11_000)
        XCTAssertEqual(Map3DSkylineBeacons.farthest, 12_000)
        XCTAssertEqual(Map3DSkylineBeacons.ownAir.from, 1_000)
        XCTAssertEqual(Map3DSkylineBeacons.ownAir.whole, 2_500)
        XCTAssertEqual(Map3DSkylineBeacons.looksTo, 12_500)
        XCTAssertEqual(Map3DSkylineBeacons.mistSlope, 0.03)
        XCTAssertEqual(Map3DSkylineBeacons.catalog.count, 22)

        XCTAssertEqual(Map3DHorizonRings.segments, 128)
        XCTAssertEqual(Map3DHorizonRings.raysPerSegment, 4)
        XCTAssertEqual(Map3DHorizonRings.rowsPerColumn, 3)
        XCTAssertEqual(Map3DHorizonRings.peakKept, 0.85)
        XCTAssertEqual(Map3DHorizonRings.nearestPlace, 3_300)
        XCTAssertEqual(Map3DHorizonRings.builtMargin, 300)
        XCTAssertEqual(Map3DHorizonRings.furthestPlace, 39_000)
        XCTAssertEqual(Map3DHorizonRings.farPlane, 40_000)
        XCTAssertEqual(Map3DHorizonRings.ringSlack, 800)
        XCTAssertEqual(Map3DHorizonRings.ringSlackUp, 200)
        XCTAssertEqual(Map3DHorizonRings.windowSlack, 10_000)
        XCTAssertEqual(Map3DHorizonRings.lowestTopRay, -2)

        XCTAssertEqual(Map3DWeather.Surface.wettingSeconds, 40.0)
        XCTAssertEqual(Map3DWeather.Surface.dryingSeconds, 90.0)
        XCTAssertEqual(Map3DWeather.Surface.settlingSeconds, 60.0)
        XCTAssertEqual(Map3DWeather.Surface.meltingSeconds, 120.0)
        XCTAssertEqual(Map3DWeather.Surface.longestStep, 0.5)
        XCTAssertEqual(PhotoCompositionGrid.crossReach, 0.035)
        XCTAssertEqual(Map3DScenicPresetCatalog.all.count, 12)
    }

    func testCoordinateYSouthAndCameraHeadingSignsMatchAndroid() {
        let projection = Map3DHorizonProjection(
            anchorLatitude: 25.033946307135494,
            anchorLongitude: 121.56455513294843,
            anchorX: 0,
            anchorZ: 0
        )
        XCTAssertLessThan(projection.z(latitude: 25.133946307135494), 0, "Higher latitude (north) must map to negative Z")
        XCTAssertGreaterThan(projection.z(latitude: 24.933946307135494), 0, "Lower latitude (south) must map to positive Z")
        XCTAssertGreaterThan(projection.x(longitude: 121.66455513294843), 0, "Higher longitude (east) must map to positive X")
        XCTAssertLessThan(projection.x(longitude: 121.46455513294843), 0, "Lower longitude (west) must map to negative X")
        XCTAssertEqual(projection.latitude(z: projection.z(latitude: 25.08)), 25.08, accuracy: 1e-9)
        XCTAssertEqual(projection.longitude(x: projection.x(longitude: 121.62)), 121.62, accuracy: 1e-9)

        var northCam = Map3DCamera(target: Map3DPoint(100, 20, 200), distance: 500, heading: 0)
        northCam.pitch = .pi / 3
        XCTAssertEqual(northCam.forward.x, 0, accuracy: 1e-5)
        XCTAssertEqual(northCam.forward.z, -1, accuracy: 1e-5)
        XCTAssertGreaterThan(northCam.eye.z, northCam.target.z, "Looking north puts eye south (+Z) of target")
        XCTAssertEqual(northCam.eye.x, 100, accuracy: 1e-4)

        var eastCam = northCam
        eastCam.heading = .pi / 2
        XCTAssertEqual(eastCam.forward.x, 1, accuracy: 1e-5)
        XCTAssertEqual(eastCam.forward.z, 0, accuracy: 1e-5)
        XCTAssertLessThan(eastCam.eye.x, eastCam.target.x, "Looking east puts eye west (-X) of target")
    }

    private func anchor(_ latitude: Int64, _ longitude: Int64) throws -> GeoAnchor {
        try XCTUnwrap(GeoAnchor(latitude: latitude, longitude: longitude))
    }

    func testCrossRegionBoundaryClampsMatchAndroid() throws {
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(221_000_000, 1_138_000_000)).streets, .hongKong)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(226_000_000, 1_145_000_000)).streets, .hongKong)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(226_000_001, 1_145_000_000)).streets, .taiwan)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(244_000_000, 1_183_000_000)).streets, .taiwan)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(240_000_000, 1_224_999_999)).streets, .taiwan)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(240_000_000, 1_225_000_000)).streets, .japan)
        XCTAssertEqual(Map3DRegionLook(anchor: try anchor(595_000_000, 190_000_000)).streets, .finland)
        XCTAssertFalse(Map3DRegionLook(anchor: try anchor(599_999_999, 250_000_000)).snow)
        XCTAssertTrue(Map3DRegionLook(anchor: try anchor(600_000_000, 250_000_000)).snow)

        XCTAssertEqual(Map3DFieldSeason.region(anchor: try anchor(250_339_463, 1_215_645_551)), .taiwan)
        XCTAssertEqual(Map3DFieldSeason.region(anchor: try anchor(335_900_000, 1_304_000_000)), .kyushu)
        XCTAssertEqual(Map3DFieldSeason.region(anchor: try anchor(346_900_000, 1_355_000_000)), .kansai)
        XCTAssertNil(Map3DFieldSeason.region(anchor: try anchor(223_033_380, 1_141_602_056)))
        XCTAssertNil(Map3DFieldSeason.region(anchor: try anchor(665_039_477, 257_293_906)))
    }

    func testFixedSeedGoldenVectorsMatchAndroidBitForBit() {
        // 1. Seasonal farmland 64 m tone hash & Taiwan winter flower selection (salt = 2582).
        let expectedTones: [(Int, Int, Int)] = [
            (0, 0, 1),
            (1, 0, 3),
            (-1, -1, 3),
            (17, -23, 0),
            (100, 200, 2),
            (-512, 777, 3),
            (2590, -2590, 0),
            (-2590, 2590, 0),
        ]
        for (col, row, expectedTone) in expectedTones {
            XCTAssertEqual(Map3DFieldSeason.toneIndex(cellColumn: col, cellRow: row), expectedTone, "toneIndex(\(col), \(row))")
        }
        let jan15 = Map3DFieldSeason.HalfMonth(month: 1, dayOfMonth: 15)
        XCTAssertEqual(
            Map3DFieldSeason.cellColor(region: .taiwan, halfMonth: jan15, taiwanSubZone: .centralSouth, cellColumn: 2590, cellRow: -2590).packed,
            Map3DFieldSeason.taiwanWinterFlowerColor
        )
        XCTAssertEqual(
            Map3DFieldSeason.cellColor(region: .taiwan, halfMonth: jan15, taiwanSubZone: .centralSouth, cellColumn: 0, cellRow: 0),
            Map3DFieldSeason.blended(Map3DFarmlandShadingSpec.tones(.tilledFallow)[1])
        )

        // 2. Adaptive drape grid (row 0 north -> row 2 south) & rect feather weight + NaN guards.
        let grid = Map3DDrapeGrid(
            originX: -100,
            originZ: 200,
            stepX: 50,
            stepZ: 40,
            columns: 3,
            rows: 3,
            heights: [10, 20, 30, 40, 50, 60, 70, 80, 90]
        )
        XCTAssertNotNil(grid)
        if let g = grid {
            XCTAssertEqual(g.height(x: -100, z: 200), 10.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: -75, z: 220), 30.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: -50, z: 240), 50.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: 0, z: 280), 90.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: -1_000, z: -1_000), 10.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: 1_000, z: 1_000), 90.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: .nan, z: 220), 25.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: -75, z: .nan), 15.0, accuracy: 1e-9)
            XCTAssertEqual(g.height(x: .nan, z: .nan), 10.0, accuracy: 1e-9)
        }

        let rect = Map3DDrapeRect(minX: -60, minZ: 200, maxX: 150, maxZ: 430)
        XCTAssertEqual(rect.weight(x: 0, z: 300, feather: 60), 1.0, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: 180, z: 300, feather: 60), 0.5, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: 250, z: 300, feather: 60), 0.0, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: .nan, z: 300, feather: 60), 0.0, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: 0, z: .nan, feather: 60), 0.0, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: .infinity, z: 300, feather: 60), 0.0, accuracy: 1e-9)
        XCTAssertEqual(rect.weight(x: 180, z: 300, feather: .nan), 0.0, accuracy: 1e-9)

        // 3. Skyline beacon visibility / clarity / overMist / fog golden table.
        XCTAssertEqual(Map3DSkylineBeacons.visibility(fogFar: 0.76), 0.5776, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.visibility(fogFar: 0.84), 0.7056, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.visibility(fogFar: 0.05), 0.01, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.visibility(fogFar: .nan), 1.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: 1_000, visibility: 1), 1.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: 5_000, visibility: 1), 0.6170788, accuracy: 1e-5)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: 5_000, visibility: 0.5776), 0.3726540, accuracy: 1e-5)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: 11_500, visibility: 1), 0.1258761, accuracy: 1e-5)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: 12_000, visibility: 1), 0.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.clarity(distance: .nan, visibility: 1), 0.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.overMist(rayY: -0.015), 0.5, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.overMist(rayY: .nan), 0.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.fog(land: 0.9, distance: 1_000, rayY: 0, visibility: 1), 0.9, accuracy: 1e-6)
        XCTAssertEqual(Map3DSkylineBeacons.fog(land: 0.9, distance: 5_000, rayY: 0, visibility: 1), 0.3829212, accuracy: 1e-5)
        XCTAssertEqual(Map3DSkylineBeacons.fog(land: 0.9, distance: 5_000, rayY: -0.015, visibility: 0.5776), 0.8136730, accuracy: 1e-5)
        XCTAssertEqual(Map3DSkylineBeacons.fog(land: 0.9, distance: 11_500, rayY: 0, visibility: 1), 0.8741239, accuracy: 1e-5)

        // 4. SpeedSense blended / strength golden table.
        let from = Map3DSpeedSense.lensStartSpeed
        XCTAssertEqual(Map3DSpeedSense.blended(speed: 10, maxSpeed: nil, from: from), 0.0, accuracy: 1e-6)
        XCTAssertEqual(Map3DSpeedSense.blended(speed: 25, maxSpeed: nil, from: from), 0.296, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.strength(speed: 25, maxSpeed: nil, from: from), 0.2109793, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.blended(speed: 50, maxSpeed: 300 / 3.6, from: from), 0.52, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.strength(speed: 50, maxSpeed: 300 / 3.6, from: from), 0.5299840, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.blended(speed: 300 / 3.6, maxSpeed: 300 / 3.6, from: from), 1.0, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.blended(speed: 40, maxSpeed: 130 / 3.6, from: from), 0.6256, accuracy: 1e-5)
        XCTAssertEqual(Map3DSpeedSense.strength(speed: 40, maxSpeed: 130 / 3.6, from: from), 0.6844372, accuracy: 1e-5)
    }

    func testDecision2590FieldSeasonCellCoordinateNonFiniteAndInt32Clamp() {
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: .nan, origin: 0), 0)
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: .infinity, origin: 0), 0)
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: -.infinity, origin: 0), 0)
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: 10, origin: .nan), 0)
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: 1e20, origin: 0), Int(Int32.max))
        XCTAssertEqual(Map3DFieldSeason.cellCoordinate(sceneMetres: -1e20, origin: 0), Int(Int32.min))
    }
}
