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
            [.hualienTRA, .taitungTRA, .nangangTRA, .taichungHSR] {
            let far = Map3DStationExteriorBatch1.model(for: station, detail: .far)
            // Decision 946: Hualien's far study carries the studio's far
            // welcome canopy (2,368 triangles). Decision 1174: Nangang's
            // the studio's far station, towers and block C (1,356).
            let target = station == .hualienTRA ? 3_400 : station == .nangangTRA ? 1_800 : 1_200
            XCTAssertLessThanOrEqual(far.triangleCount, target, "\(station.rawValue)")
        }
    }

    func testZuoyingHSRStudyKeepsBothOSMWaysAndTwoRoofHeights() {
        let near = Map3DStationExteriorBatch1.model(for: .zuoyingHSR, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .zuoyingHSR, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        let outlines = [Map3DStationExteriorBatch1.zuoyingHSRFootprint,
                        Map3DStationExteriorBatch1.xinzuoyingFootprint]
        XCTAssertEqual(outlines.map(\.count), [10, 17])
        for outline in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - 0.32) < 0.002
                })
            }
        }
        XCTAssertEqual(near.maximum.z, 32, accuracy: 0.1) // estimated HSR crown
        XCTAssertTrue(near.vertices.contains { abs($0.z - 26) < 0.01 }) // TRA roof
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xEEF1EE), 0xDEE5E3, 0xD0D8D7,
                       0xB0C0C1, 0x91B7BD, 0x648991, 0x667B80].map(Map3DColor.rgb)
        func luminance(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        for (lighter, darker) in zip(ordered, ordered.dropFirst()) {
            XCTAssertTrue(colours.contains(lighter))
            XCTAssertGreaterThan(luminance(lighter), luminance(darker))
        }
    }

    func testTainanHSRStudyKeepsFourOSMOutlinesAndTwoDetails() {
        let near = Map3DStationExteriorBatch1.model(for: .tainanHSR, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .tainanHSR, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        let outlines: [([(Float, Float)], Float)] = [
            (Map3DStationExteriorBatch1.tainanHSRFootprint, 0.32),
            (Map3DStationExteriorBatch1.tainanPlatformWestFootprint, 24),
            (Map3DStationExteriorBatch1.tainanPlatformEastFootprint, 24),
            (Map3DStationExteriorBatch1.shalunFootprint, 0.32),
        ]
        XCTAssertEqual(outlines.map { $0.0.count }, [18, 7, 4, 7])
        for (outline, top) in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - top) < 0.002
                })
            }
        }
        XCTAssertEqual(near.maximum.z, 27, accuracy: 0.01)
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xE7EBEA), 0xD8E0DF, 0xC9D3D2,
                       0xAABABB, 0x9CB5B9, 0x637F86, 0x687779].map(Map3DColor.rgb)
        func luminance(_ colour: UInt32) -> Float {
            Float(colour & 255) * 0.2126 + Float((colour >> 8) & 255) * 0.7152
                + Float((colour >> 16) & 255) * 0.0722
        }
        for (lighter, darker) in zip(ordered, ordered.dropFirst()) {
            XCTAssertTrue(colours.contains(lighter))
            XCTAssertGreaterThan(luminance(lighter), luminance(darker))
        }
    }

    func testTaichungHSRStudyPreservesFiveWaysAndThreeDistinctHalls() {
        let near = Map3DStationExteriorBatch1.model(for: .taichungHSR, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .taichungHSR, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        XCTAssertEqual(near.maximum.z, 30.08, accuracy: 0.01) // estimated roof plus rib
        XCTAssertTrue(near.vertices.contains { abs($0.z - 23) < 0.01 })
        XCTAssertTrue(near.vertices.contains { abs($0.z - 18) < 0.01 })
        let outlines: [([(Float, Float)], Float)] = [
            (Map3DStationExteriorBatch1.taichungHSRFootprint, 0.32),
            (Map3DStationExteriorBatch1.xinwuriFootprint, 0.32),
            (Map3DStationExteriorBatch1.taichungMRTFootprint, 8.32),
            (Map3DStationExteriorBatch1.taichungLinkEWFootprint, 4.32),
            (Map3DStationExteriorBatch1.taichungLinkNSFootprint, 4.32)
        ]
        XCTAssertEqual(outlines.map { $0.0.count }, [25, 32, 9, 8, 4])
        for (outline, top) in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - top) < 0.002
                })
            }
        }
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xE6EAE6), 0xD8E0DD, 0xD4D8D1,
                       0xA8B8B6, 0x98B7B8, 0x6A8589, 0x697A7B].map(Map3DColor.rgb)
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

    func testTaoyuanHSRStudyKeepsHSRAndA18FootprintsSeparate() {
        let near = Map3DStationExteriorBatch1.model(for: .taoyuanHSR, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .taoyuanHSR, detail: .far)
        XCTAssertGreaterThan(near.triangleCount, far.triangleCount)
        XCTAssertLessThanOrEqual(near.triangleCount, 6_000)
        XCTAssertLessThanOrEqual(far.triangleCount, 2_500)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        let outlines: [([(Float, Float)], Float)] = [
            (Map3DStationExteriorBatch1.taoyuanHSRFootprint, 0.32),
            (Map3DStationExteriorBatch1.taoyuanA18Footprint, 8.32)
        ]
        XCTAssertEqual(outlines[0].0.count, 26)
        XCTAssertEqual(outlines[1].0.count, 18)
        for (outline, top) in outlines {
            for (east, north) in outline {
                XCTAssertTrue(near.vertices.contains {
                    abs($0.x - east) < 0.002 && abs($0.y + north) < 0.002
                        && abs($0.z - top) < 0.002
                })
            }
        }
        XCTAssertEqual(near.maximum.z, 30, accuracy: 0.01)
        let colours = Set(near.vertices.map(\.color))
        let ordered = [UInt32(0xE6E9E6), 0xCBD6D3, 0xB6CACB,
                       0x8EABB0, 0xB98E8E, 0x607F86].map(Map3DColor.rgb)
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

    /// Decision 1174: the studio's 2016 station beside the 1917 one,
    /// where the first batch's hall stood, clear of the old station.
    func testTaichungStudyUsesSurveyedFootprintsAndStaysOutsideOperationalCatalog() throws {
        let near = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .near)
        let far = Map3DStationExteriorBatch1.model(for: .taichungTRA, detail: .far)
        XCTAssertNil(Map3DStationKit.model(id: near.name))
        XCTAssertNil(Map3DStationKit.model(id: far.name))
        // The two studio models whole (the new station within the
        // studio's 6,000 and 2,400, the old one decision 945's) and the
        // two outlines' edges.
        let hall = try XCTUnwrap(Map3DTaichungNewStation.model()), hallFar = try XCTUnwrap(Map3DTaichungNewStation.model(far: true))
        let old = try XCTUnwrap(Map3DTaichungOldStation.model()), oldFar = try XCTUnwrap(Map3DTaichungOldStation.model(far: true))
        XCTAssertEqual(hall.triangleCount, 4_268)
        XCTAssertEqual(hallFar.triangleCount, 1_552)
        let edges = (Map3DStationExteriorBatch1.mainFootprint.count + Map3DStationExteriorBatch1.oldFootprint.count) * 2
        XCTAssertEqual(near.triangleCount, hall.triangleCount + old.triangleCount + edges)
        XCTAssertEqual(far.triangleCount, hallFar.triangleCount + oldFar.triangleCount + edges)
        XCTAssertEqual(hall.minimum.z, 0, accuracy: 0.001)
        XCTAssertEqual(hall.maximum.z, 37, accuracy: 0.01)

        // Every OSM way vertex appears on the exported plinth boundary.
        for (x, north) in Map3DStationExteriorBatch1.mainFootprint + Map3DStationExteriorBatch1.oldFootprint {
            XCTAssertTrue(near.vertices.contains { abs($0.x - x) < 0.002 && abs($0.y + north) < 0.002 && abs($0.z - 0.32) < 0.002 })
        }
        // The roof's four corners about the hall's middle, turned 23.9529°
        // (mesh's 20.9529° plus `bearing: 87`'s +3° CCW along the tracks,
        // decision 1175).
        let turn = Float(23.9529) * .pi / 180, origin = Map3DTaichungNewStation.origin
        for (along, across) in [(Float(125), Float(37.5)), (-125, 37.5), (-125, -37.5), (125, -37.5)] {
            let east = origin.east + along * cosf(turn) - across * sinf(turn), north = origin.north + along * sinf(turn) + across * cosf(turn)
            for model in [near, far] {
                let nearest = model.vertices.filter { $0.z > 25 }.map { hypotf($0.x - east, $0.y + north) }.min() ?? .infinity
                XCTAssertLessThan(nearest, 0.05, "roof corner \(along), \(across)")
            }
        }
        // The new station keeps clear of the 1917 station after the +3°
        // track alignment (`bearing: 87`): across the ground, its steps,
        // deck and walls (all under 20 m) stay at least 8.19 m from the old
        // station's outline (9.64 m as measured), its roof's corner 28 m up
        // stays at least 6.4 m clear (6.50 m as measured), and it clears
        // the placed old station model by at least 6 m (6.70 m as measured).
        // Each of the new station's edges, a point every metre.
        let delta = Float(3) * .pi / 180, cosDelta = cosf(delta), sinDelta = sinf(delta)
        func placedPoint(_ v: Map3DVertex) -> (x: Float, y: Float) {
            (origin.east + v.x * cosDelta - v.y * sinDelta, origin.north + v.x * sinDelta + v.y * cosDelta)
        }
        func clearance(of model: Map3DModelPack.Model, from others: [(x: Float, y: Float)], closed: Bool) -> Float {
            var least = Float.infinity
            let count = closed ? others.count : 0
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                for corner in 0..<3 {
                    let pa = placedPoint(model.vertices[start + corner]), pb = placedPoint(model.vertices[start + (corner + 1) % 3])
                    let steps = max(1, Int(hypotf(pb.x - pa.x, pb.y - pa.y).rounded(.up)))
                    for step in 0...steps {
                        let t = Float(step) / Float(steps)
                        let px = pa.x + (pb.x - pa.x) * t, py = pa.y + (pb.y - pa.y) * t
                        if closed {
                            for index in 0..<count {
                                let p = others[index], q = others[(index + 1) % count]
                                let (ex, ey) = (q.x - p.x, q.y - p.y)
                                let share = min(max(((px - p.x) * ex + (py - p.y) * ey) / max(ex * ex + ey * ey, 1e-6), 0), 1)
                                least = min(least, hypotf(px - p.x - ex * share, py - p.y - ey * share))
                            }
                        } else {
                            for p in others { least = min(least, hypotf(px - p.x, py - p.y)) }
                        }
                    }
                }
            }
            return least
        }
        let outline = Map3DStationExteriorBatch1.oldFootprint.map { (x: $0.0, y: $0.1) }
        // Only the end near the old station can come close: the parts
        // within 60 m of its outline's middle.
        let middle = (x: outline.map(\.x).reduce(0, +) / Float(outline.count), y: outline.map(\.y).reduce(0, +) / Float(outline.count))
        for (model, name) in [(hall, "near"), (hallFar, "far")] {
            var close: [Map3DVertex] = []
            for start in stride(from: 0, to: model.vertices.count, by: 3) {
                let triangle = model.vertices[start..<(start + 3)]
                if triangle.contains(where: { let p = placedPoint($0); return hypotf(p.x - middle.x, p.y - middle.y) < 90 }) { close += triangle }
            }
            let part = Map3DModelPack.Model(name: name, vertices: close, minimum: model.minimum, maximum: model.maximum)
            XCTAssertGreaterThanOrEqual(clearance(of: part, from: outline, closed: true), 6.4, name)
            var low: [Map3DVertex] = []
            for start in stride(from: 0, to: close.count, by: 3) where close[start..<(start + 3)].allSatisfy({ $0.z <= 20 }) {
                low += close[start..<(start + 3)]
            }
            XCTAssertFalse(low.isEmpty)
            let lowPart = Map3DModelPack.Model(name: name, vertices: low, minimum: model.minimum, maximum: model.maximum)
            XCTAssertGreaterThanOrEqual(clearance(of: lowPart, from: outline, closed: true), 8.19, name)
        }
        // The old station as the study places it (east, north of the
        // study's origin): the study's vertices in its palette's brick.
        let brick = Map3DTaichungOldStation.meshPalette[0]
        let placedOld = near.vertices.filter { $0.color == brick }.map { (x: $0.x, y: -$0.y) }
        XCTAssertFalse(placedOld.isEmpty)
        var closeHall: [Map3DVertex] = []
        for start in stride(from: 0, to: hall.vertices.count, by: 3) {
            let triangle = hall.vertices[start..<(start + 3)]
            if triangle.contains(where: { let p = placedPoint($0); return hypotf(p.x - middle.x, p.y - middle.y) < 90 }) { closeHall += triangle }
        }
        let closePart = Map3DModelPack.Model(name: "close", vertices: closeHall, minimum: hall.minimum, maximum: hall.maximum)
        XCTAssertGreaterThanOrEqual(clearance(of: closePart, from: placedOld, closed: false), 6)

        let colours = Set(near.vertices.map(\.color))
        // The first batch's two loose colours are gone; the new station is
        // in the palette's.
        XCTAssertFalse(colours.contains(Map3DColor.rgb(0xE5E7E2)))
        XCTAssertFalse(colours.contains(Map3DColor.rgb(0xEEE7DA)))
        for expected in Map3DTaichungNewStation.meshPalette { XCTAssertTrue(colours.contains(expected)) }
        // Old Taichung 1917 station uses the studio Tatsuno red-brick palette.
        for expected in Map3DTaichungOldStation.meshPalette {
            XCTAssertTrue(colours.contains(expected), "missing studio Old Taichung palette colour")
        }
        // The panes of both are curtain glass in the scene.
        for detail in [Map3DStationExteriorBatch1.LevelOfDetail.near, .far] {
            let glass = Map3DStationExteriorBatch1.sceneMesh(for: .taichungTRA, detail: detail).vertices.filter { $0.layer == Map3DVertex.curtainGlass }
            XCTAssertTrue(glass.contains { $0.color == Map3DPalette.paneSky }, "\(detail)")
        }
    }
}
