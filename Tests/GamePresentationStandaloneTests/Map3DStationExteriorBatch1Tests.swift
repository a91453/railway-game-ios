import XCTest
@testable import GamePresentation

final class Map3DStationExteriorBatch1Tests: XCTestCase {
    func testAllStudiesLightGlassAndCanopiesWithoutGroundPads() {
        for station in Map3DStationExteriorBatch1.Station.allCases {
            for detail: Map3DStationExteriorBatch1.LevelOfDetail in [.near, .far] {
                let model = Map3DStationExteriorBatch1.model(for: station, detail: detail)
                XCTAssertGreaterThan(model.vertices.filter { $0.layer == Map3DVertex.glowing }.count, 12,
                                     "\(station.rawValue) \(detail) has no night lighting")
                let ground = Map3DPalette.ground
                for start in stride(from: 0, to: model.vertices.count, by: 3) {
                    let triangle = model.vertices[start..<(start + 3)]
                    XCTAssertFalse(triangle.allSatisfy { $0.color == ground && abs($0.z - 0.32) < 0.002 },
                                   "\(station.rawValue) has an exposed ground footprint")
                }
            }
        }
    }

    func testReducedDistantStudiesStayWithinTarget() {
        for station: Map3DStationExteriorBatch1.Station in
            [.hualienTRA, .taitungTRA, .nangangTRA] {
            let far = Map3DStationExteriorBatch1.model(for: station, detail: .far)
            // Decision 946: Hualien's far study carries the studio's far
            // welcome canopy (2,368 triangles). Decision 1174: Nangang's
            // the studio's far station, towers and block C (1,356).
            let target = station == .hualienTRA ? 3_400 : station == .nangangTRA ? 1_800 : 1_200
            XCTAssertLessThanOrEqual(far.triangleCount, target, "\(station.rawValue)")
        }
    }

    func testHsinchuHSRStudyUsesTwoOSMWaysAndSeparateRoofs() {
        let near = Map3DStationExteriorBatch1.model(for: .hsinchuHSR, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .hsinchuHSR, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        XCTAssertEqual(near.maximum.z, 28.08, accuracy: 0.01) // estimated roof plus seam
        XCTAssertTrue(near.vertices.contains { abs($0.z - 13) < 0.001 }) // Liujia flat roof
        let outlines = [Map3DStationExteriorBatch1.hsinchuHSRFootprint,
                        Map3DStationExteriorBatch1.liujiaFootprint]
        XCTAssertEqual(outlines.map(\.count), [23, 11])
        for outline in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - 0.32) < 0.002
                })
            }
        }
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xE9ECE8), 0xD9E1DF, 0xCDD2CE,
                       0xAABAB9, 0x8EAEB2, 0x66878B, 0x657577].map(Map3DColor.rgb)
        func luminance(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        for (lighter, darker) in zip(ordered, ordered.dropFirst()) {
            XCTAssertTrue(colours.contains(lighter))
            XCTAssertGreaterThan(luminance(lighter), luminance(darker))
        }
        XCTAssertTrue(colours.contains(ordered.last!))
    }

    /// Decision 1174: the studio's station, towers and block C stand on
    /// OpenStreetMap's five ways, the towers at their tagged heights, in
    /// the palette's colours.
    func testNangangStudyUsesFiveOSMWaysAndTaggedTowerHeights() throws {
        let near = Map3DStationExteriorBatch1.model(for: .nangangTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .nangangTRA, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_500)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_600)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        XCTAssertEqual(near.maximum.z, 139, accuracy: 0.01)
        XCTAssertEqual(far.maximum.z, 139, accuracy: 0.01)
        XCTAssertTrue(near.vertices.contains { abs($0.z - 70) < 0.01 })
        // The studio's model itself, whole: its triangles as the studio
        // counted them, its foot on the ground.
        let studio = try XCTUnwrap(Map3DNangangStation.model()), studioFar = try XCTUnwrap(Map3DNangangStation.model(far: true))
        XCTAssertEqual(studio.triangleCount, 3_208)
        XCTAssertEqual(studioFar.triangleCount, 1_356)
        XCTAssertEqual(studio.minimum.z, 0, accuracy: 0.001)
        // Every surveyed vertex is on the ground outlines' edge.
        for outline in [Map3DStationExteriorBatch1.nangangMainFootprint, Map3DStationExteriorBatch1.nangangBlockCFootprint,
                        Map3DStationExteriorBatch1.nangangEastFootprint] {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains { abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002 && abs($0.z - 0.32) < 0.002 })
            }
        }
        // The two towers stand on OpenStreetMap's outlines of blocks A
        // and B (the model's are within half a metre of them), from the
        // station's roof up: turned the right way about the right point.
        for outline in [Map3DStationExteriorBatch1.nangangBlockAFootprint, Map3DStationExteriorBatch1.nangangBlockBFootprint] {
            for (east, north) in outline {
                let nearest = near.vertices.filter { $0.z > 100 }.map { hypotf($0.x - east, $0.y + north) }.min() ?? .infinity
                XCTAssertLessThan(nearest, 0.5, "tower corner \(east), \(north)")
            }
        }
        // Nothing of the first batch's grey-green is left; every colour is
        // the palette's.
        let colours = Set(near.vertices.map(\.color))
        for retired in [UInt32(0xE8E9E2), 0xD8E1DE, 0xB7C6C4, 0x97B8BA, 0xAAB3B1, 0xBE9F91, 0x607D84, 0x6F7879].map(Map3DColor.rgb) {
            XCTAssertFalse(colours.contains(retired))
        }
        for expected in Map3DNangangStation.meshPalette { XCTAssertTrue(colours.contains(expected)) }
        // The towers' glass and the concourse's are curtain glass in the
        // scene, lit after dark.
        for detail in [Map3DStationExteriorBatch1.LevelOfDetail.near, .far] {
            let scene = Map3DStationExteriorBatch1.sceneMesh(for: .nangangTRA, detail: detail)
            let glass = scene.vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertTrue(glass.contains { $0.color == Map3DPalette.paneSky && $0.y > 100 }, "\(detail)")
            XCTAssertTrue(glass.contains { $0.color == Map3DPalette.bracketGreen }, "\(detail)")
        }
    }

    func testBanqiaoStudyPreservesFourOSMWaysAndTaggedTowerHeight() {
        let near = Map3DStationExteriorBatch1.model(for: .banqiaoTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .banqiaoTRA, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        XCTAssertEqual(near.maximum.z, 116.8, accuracy: 0.01)
        let outlines: [([(Float, Float)], Float)] = [
            (Map3DStationExteriorBatch1.banqiaoMainFootprint, 0.32),
            (Map3DStationExteriorBatch1.banqiaoTowerSouthFootprint, 20.32),
            (Map3DStationExteriorBatch1.banqiaoTowerNorthFootprint, 20.32),
            (Map3DStationExteriorBatch1.banqiaoCircularLineFootprint, 7.32)
        ]
        for (outline, top) in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - top) < 0.002
                })
            }
        }
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xEEE5DA), 0xDDCEC2, 0xBEC7C6, 0xCDBEB5,
                       0x728C94, 0x688189, 0x5B6970].map(Map3DColor.rgb)
        func luminance(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        for (lighter, darker) in zip(ordered, ordered.dropFirst()) {
            XCTAssertTrue(colours.contains(lighter))
            XCTAssertGreaterThan(luminance(lighter), luminance(darker))
        }
        XCTAssertTrue(colours.contains(ordered.last!))
    }

    func testTaitungStudyPreservesFiveOSMWaysAndTwoDetailBudgets() {
        let near = Map3DStationExteriorBatch1.model(for: .taitungTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .taitungTRA, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        XCTAssertTrue(near.vertices.contains { $0.color == Map3DColor.rgb(0x8CACB1) && $0.z > 13 },
                      "Entrance hall glazing must rise above the front vaults")
        let outlines: [([(Float, Float)], Float)] = [
            (Map3DStationExteriorBatch1.taitungHallFootprint, 0.32),
            (Map3DStationExteriorBatch1.taitungPorticoFootprint, 5.92),
            (Map3DStationExteriorBatch1.taitungPlatformAFootprint, 5.62),
            (Map3DStationExteriorBatch1.taitungPlatformBFootprint, 5.62),
            (Map3DStationExteriorBatch1.taitungPlatformCFootprint, 5.62)
        ]
        for (outline, top) in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - top) < 0.002
                })
            }
        }
        let colours = Set(near.vertices.map(\.color))
        for colour in [UInt32(0xDCE8E6), 0xD9D0CC, 0xC6D2CF, 0xADBDBD,
                       0x8CACB1, 0x768E90, 0xBA9F92] {
            XCTAssertTrue(colours.contains(Map3DColor.rgb(colour)))
        }
        func luminance(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        let order = [0xDCE8E6, 0xD9D0CC, 0xC6D2CF, 0xADBDBD, 0x8CACB1, 0xBA9F92, 0x768E90]
            .map(Map3DColor.rgb)
        for (lighter, darker) in zip(order, order.dropFirst()) {
            XCTAssertGreaterThan(luminance(lighter), luminance(darker))
        }
    }

    func testHualienStudyUsesEightOSMWaysAndKeepsThemOutOfOperationalCatalog() {
        let near = Map3DStationExteriorBatch1.model(for: .hualienTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .hualienTRA, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        // Decision 946: the studio's welcome canopy (8,656 and 2,368) on top
        // of the other seven ways.
        XCTAssertLessThanOrEqual(near.triangleCount, 12_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 4_000)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        let ground: [[(Float, Float)]] = [
            Map3DStationExteriorBatch1.crossHallFootprint,
            Map3DStationExteriorBatch1.ticketHallFootprint,
            Map3DStationExteriorBatch1.welcomeUmbrellaFootprint,
            Map3DStationExteriorBatch1.frontHallFootprint,
            Map3DStationExteriorBatch1.rearHallFootprint
        ]
        let canopies: [[(Float, Float)]] = [
            Map3DStationExteriorBatch1.platformNorthFootprint,
            Map3DStationExteriorBatch1.platformMiddleFootprint,
            Map3DStationExteriorBatch1.platformSouthFootprint
        ]
        for (outlines, height) in [(ground, Float(0.32)), (canopies, Float(5.96))] {
            for outline in outlines {
                for (east, north) in outline {
                    XCTAssertTrue(near.vertices.contains {
                        abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002 && abs($0.z - height) < 0.002
                    })
                }
            }
        }
        let colours = Set(near.vertices.map(\.color))
        for colour in [UInt32(0xE8E6DE), 0xDDD8CB, 0xC1B19A, 0xB9B9B3, 0x9BB7B9, 0x858B89] {
            XCTAssertTrue(colours.contains(Map3DColor.rgb(colour)))
        }
        func brightness(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        let ordered = [0xE8E6DE, 0xDDD8CB, 0xB9B9B3, 0xC1B19A, 0x9BB7B9, 0x858B89]
            .map(Map3DColor.rgb)
        for (lighter, darker) in zip(ordered, ordered.dropFirst()) {
            XCTAssertGreaterThan(brightness(lighter), brightness(darker))
        }
    }

    /// Decision 946: the studio's welcome canopy, its size and lamps as the
    /// review measured them, laid inside OSM way 718223887.
    func testHualienWelcomeCanopyIsTheStudiosModelInsideItsOSMWay() throws {
        let near = try XCTUnwrap(Map3DHualienCanopy.model())
        let far = try XCTUnwrap(Map3DHualienCanopy.model(far: true))
        XCTAssertEqual(near.vertices.count / 3, 8_656)
        XCTAssertEqual(far.vertices.count / 3, 2_368)
        for model in [near, far] {
            XCTAssertEqual(model.maximum.x - model.minimum.x, 73.70, accuracy: 0.02)
            XCTAssertEqual(model.maximum.y - model.minimum.y, 30.40, accuracy: 0.02)
            XCTAssertEqual(model.minimum.z, 0, accuracy: 0.01)
            XCTAssertEqual(model.maximum.z, 14.00, accuracy: 0.02)
        }
        XCTAssertEqual(Set(near.vertices.filter { $0.layer == Map3DVertex.glowing }.map(\.color)),
                       [Map3DPalette.tunnelLamp])
        XCTAssertFalse(far.vertices.contains { $0.layer == Map3DVertex.glowing })
        XCTAssertEqual(Set(near.vertices.map(\.color)).count, 8)
        XCTAssertEqual(Set(far.vertices.map(\.color)).count, 5)
        XCTAssertTrue(Set(near.vertices.map(\.color)).isSubset(of: Set(Map3DHualienCanopy.meshPalette)))

        // Every canopy vertex in the study stands within the way's outline
        // (1 m for the outline's one cut corner the studio left square).
        let study = Map3DStationExteriorBatch1.model(for: .hualienTRA, detail: .near)
        XCTAssertFalse(study.vertices.contains { $0.color == Map3DColor.rgb(0xC1B19A) && $0.z > 9 })
        let outline = Map3DStationExteriorBatch1.welcomeUmbrellaFootprint
        func distanceOutside(_ east: Float, _ north: Float) -> Float {
            var inside = false
            var nearest = Float.infinity
            for i in outline.indices {
                let a = outline[i], b = outline[(i + 1) % outline.count]
                if (a.1 > north) != (b.1 > north), east < (b.0 - a.0) * (north - a.1) / (b.1 - a.1) + a.0 { inside.toggle() }
                let dx = b.0 - a.0, dy = b.1 - a.1
                let t = max(0, min(1, ((east - a.0) * dx + (north - a.1) * dy) / (dx * dx + dy * dy)))
                nearest = min(nearest, hypot(east - (a.0 + t * dx), north - (a.1 + t * dy)))
            }
            return inside ? 0 : nearest
        }
        let canopy = study.vertices.filter { $0.color == Map3DPalette.mtrRoofSilver || $0.color == Map3DPalette.timber }
        XCTAssertFalse(canopy.isEmpty)
        for vertex in canopy { XCTAssertLessThan(distanceOutside(vertex.x, -vertex.y), 2.5) }
    }

    func testHsinchuStudyKeepsOSMWayAndUsesStudioHeritageModel() {
        let near = Map3DStationExteriorBatch1.model(for: .hsinchuTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .hsinchuTRA, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        // Studio Hsinchu station: clock tower needle reaches Z = 20.50 m, green Mansard roof & washed stucco walls.
        XCTAssertEqual(near.maximum.z, 20.50, accuracy: 0.05)
        XCTAssertEqual(far.maximum.z, 20.50, accuracy: 0.05)
        for (east, north) in Map3DStationExteriorBatch1.hsinchuFootprint {
            XCTAssertTrue(near.vertices.contains {
                abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002 && abs($0.z - 0.32) < 0.002
            })
        }
        let angle: Float = 32.2 * .pi / 180
        let along = Map3DStationExteriorBatch1.hsinchuFootprint.map { $0.0 * cos(angle) + $0.1 * sin(angle) }
        let across = Map3DStationExteriorBatch1.hsinchuFootprint.map { -$0.0 * sin(angle) + $0.1 * cos(angle) }
        XCTAssertEqual((along.max() ?? 0) - (along.min() ?? 0), 143.68, accuracy: 0.1)
        XCTAssertEqual((across.max() ?? 0) - (across.min() ?? 0), 16.87, accuracy: 0.1)
        let colours = Set(near.vertices.map(\.color))
        for expected in Map3DHsinchuStation.meshPalette {
            XCTAssertTrue(colours.contains(expected), "missing studio Hsinchu palette colour")
        }
    }

    /// Decision 2293: the study is the 1917 station alone, on its own
    /// outline; the 2016 station beside it is a station landmark
    /// (`Map3DTaichungTRAStationTests`).
    func testTaichungStudyIsTheOldStationAlone() throws {
        let near = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .far)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        let old = try XCTUnwrap(Map3DTaichungOldStation.model()), oldFar = try XCTUnwrap(Map3DTaichungOldStation.model(far: true))
        let outline = Map3DStationExteriorBatch1.oldFootprint
        XCTAssertEqual(near.triangleCount, old.triangleCount + outline.count * 2)
        XCTAssertEqual(far.triangleCount, oldFar.triangleCount + outline.count * 2)
        // Every OSM way vertex appears on the exported plinth boundary, and
        // nothing of it is further than its eaves from that outline.
        for (x, north) in outline {
            XCTAssertTrue(near.vertices.contains { abs($0.x - x) < 0.002 && abs($0.y + north) < 0.002 && abs($0.z - 0.32) < 0.002 })
        }
        let ring = outline.map { Map3DPoint($0.0, 0, -$0.1) }
        for model in [near, far] {
            let away = model.vertices.map { Map3DStationExterior.distance(from: Map3DPoint($0.x, 0, $0.y), to: ring) }.max()
            XCTAssertLessThan(try XCTUnwrap(away), 4)
        }

        let colours = Set(near.vertices.map(\.color))
        // The first batch's two loose colours are gone.
        XCTAssertFalse(colours.contains(Map3DColor.rgb(0xE5E7E2)))
        XCTAssertFalse(colours.contains(Map3DColor.rgb(0xEEE7DA)))
        // Old Taichung 1917 station uses the studio Tatsuno red-brick palette.
        for expected in Map3DTaichungOldStation.meshPalette {
            XCTAssertTrue(colours.contains(expected), "missing studio Old Taichung palette colour")
        }
        // Its panes are curtain glass in the scene.
        for detail in [Map3DStationExteriorBatch1.LevelOfDetail.near, .far] {
            let glass = Map3DStationExteriorBatch1.sceneMesh(for: .taichungTRA, detail: detail).vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertTrue(glass.contains { $0.color == Map3DPalette.shadedGlass }, "\(detail)")
        }
    }
}
