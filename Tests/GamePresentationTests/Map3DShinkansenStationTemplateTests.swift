import Foundation
@testable import GamePresentation
import XCTest

/// Decision 1482: ``Map3DShinkansenStationTemplateSpec`` (the 23 Tōkaidō
/// and San'yō Shinkansen station templates) and
/// ``Map3DShinkansenStationGeometryBuilder`` (their boxes): the catalogue,
/// the track layouts' clearances, the near and far triangle budgets,
/// tunnel portals, Z-fighting, night lights, determinism and Codable.
final class Map3DShinkansenStationTemplateTests: XCTestCase {
    private typealias Spec = Map3DShinkansenStationTemplateSpec
    private typealias Builder = Map3DShinkansenStationGeometryBuilder

    private static let tokaidoIDs = [
        "tokaido-odawara", "tokaido-atami", "tokaido-mishima", "tokaido-shin-fuji", "tokaido-shizuoka",
        "tokaido-kakegawa", "tokaido-hamamatsu", "tokaido-toyohashi", "tokaido-mikawa-anjo",
        "tokaido-gifu-hashima", "tokaido-maibara",
    ]
    private static let sanyoIDs = [
        "sanyo-shin-kobe", "sanyo-nishi-akashi", "sanyo-himeji", "sanyo-aioi", "sanyo-okayama",
        "sanyo-shin-kurashiki", "sanyo-fukuyama", "sanyo-shin-onomichi", "sanyo-mihara",
        "sanyo-higashi-hiroshima", "sanyo-hiroshima", "sanyo-shin-iwakuni",
    ]

    private func template(_ id: String, file: StaticString = #filePath, line: UInt = #line) throws -> ShinkansenStationTemplateEntry {
        try XCTUnwrap(Spec.entry(id: id), "no template \(id)", file: file, line: line)
    }

    // MARK: - The catalogue

    func testTheCatalogueHasTwentyThreeUniqueStationsInOrder() {
        XCTAssertEqual(Spec.all.count, 23)
        XCTAssertEqual(Set(Spec.all.map(\.id)).count, 23)
        XCTAssertEqual(Spec.entries(on: .jrCentralTokaido).map(\.id), Self.tokaidoIDs)
        XCTAssertEqual(Spec.entries(on: .jrWestSanyo).map(\.id), Self.sanyoIDs)
        XCTAssertEqual(Spec.entries(on: .jrCentralTokaido).map(\.sequence), Array(1...11))
        XCTAssertEqual(Spec.entries(on: .jrWestSanyo).map(\.sequence), Array(1...12))
        for entry in Spec.all {
            let prefix = entry.corridorOperator == .jrCentralTokaido ? "tokaido-" : "sanyo-"
            XCTAssertTrue(entry.id.hasPrefix(prefix), entry.id)
            XCTAssertFalse(entry.zhName.isEmpty || entry.jaName.isEmpty || entry.enName.isEmpty || entry.landmarkTag.isEmpty, entry.id)
            XCTAssertEqual(entry.platformLengthMeters, 410.0, entry.id)
            XCTAssertGreaterThan(entry.platformLengthMeters, ShinkansenStationDimensions.sixteenCarTrainLength, entry.id)
            XCTAssertTrue(ShinkansenStationDimensions.viaductDeckHeightRange.contains(entry.viaductHeightMeters), entry.id)
            XCTAssertEqual(entry.problems(), [], entry.id)
        }
        XCTAssertEqual(Spec.problems(), [])
        XCTAssertNil(Spec.entry(id: "tokaido-nagoya"))
    }

    func testTheTopologiesAreAssignedAsSpecified() {
        func ids(_ topology: ShinkansenStationTopology) -> Set<String> {
            Set(Spec.entries(with: topology).map(\.id))
        }
        XCTAssertEqual(ids(.twoSideTunnelBracketedAllStop), ["tokaido-atami", "sanyo-shin-kobe"])
        XCTAssertEqual(ids(.mixedIslandSideThreeTrackTwoPassThrough), ["sanyo-himeji", "sanyo-shin-iwakuni"])
        XCTAssertEqual(ids(.twoIslandFourTrackAllStop), ["sanyo-okayama", "sanyo-hiroshima"])
        XCTAssertEqual(ids(.twoSideTwoPassThrough).count, 17)
        XCTAssertEqual(Spec.entries(on: .jrCentralTokaido).filter { $0.topology == .twoSideTwoPassThrough }.count, 10)
        XCTAssertEqual(Spec.entries(on: .jrWestSanyo).filter { $0.topology == .twoSideTwoPassThrough }.count, 7)
        XCTAssertEqual(Spec.all.filter { $0.topologyVariant == .threeTrackRefugeVariant }.map(\.id), ["tokaido-mishima"])
    }

    func testABrokenCatalogueIsReported() throws {
        let odawara = try template("tokaido-odawara")
        var broken = Spec.all
        broken.append(odawara)
        XCTAssertFalse(Spec.problems(of: broken).isEmpty, "a repeated id")
        XCTAssertFalse(Spec.problems(of: Array(Spec.all.dropLast())).isEmpty, "a missing San'yō station")
        var dimensions = ShinkansenStationDimensions()
        dimensions.pierSpacing = 35
        dimensions.structureGaugeHalfWidth = 1.80
        dimensions.soundBarrierHeight = 3.0
        dimensions.trackGauge = 1.067
        XCTAssertEqual(dimensions.problems().count, 4)
        XCTAssertEqual(ShinkansenStationDimensions().problems(), [])
    }

    // MARK: - Budgets

    func testEveryStationIsWithinTheNearAndFarTriangleBudgets() {
        XCTAssertEqual(Builder.nearTriangleBudget, 4_500)
        XCTAssertEqual(Builder.farTriangleBudget, 650)
        for entry in Spec.all {
            let near = Builder.build(entry: entry, lod: .near).summary
            let far = Builder.build(entry: entry, lod: .far).summary
            XCTAssertLessThanOrEqual(near.triangleCount, 4_500, entry.id)
            XCTAssertLessThanOrEqual(far.triangleCount, 650, entry.id)
            XCTAssertLessThan(far.triangleCount * 4, near.triangleCount, "\(entry.id): far must be under 25 % of near")
            XCTAssertEqual(near.triangleCount, near.boxCount * 12, entry.id)
            XCTAssertEqual(near.vertexCount, near.boxCount * 24, entry.id)
            XCTAssertEqual(near.partCounts.map(\.count).reduce(0, +), near.boxCount, entry.id)
        }
    }

    func testTheFarVersionDropsTheDetail() throws {
        for entry in Spec.all {
            let far = Builder.build(entry: entry, lod: .far)
            for tag in [ShinkansenPartTag.platformFence, .catenaryMast, .catenaryBeam, .contactWire, .rail, .trackSlab,
                        .warningStrip, .canopyColumn, .canopyLight, .nameBoard, .concourseWindow, .ticketGate,
                        .tunnelPortalPillar, .tunnelPortalLintel] {
                XCTAssertEqual(far.summary.count(of: tag), 0, "\(entry.id) far \(tag)")
            }
            for tag in [ShinkansenPartTag.viaductDeck, .soundBarrier, .canopyRoof, .concourse] {
                XCTAssertGreaterThan(far.summary.count(of: tag), 0, "\(entry.id) far \(tag)")
            }
            XCTAssertEqual(far.summary.count(of: .soundBarrier), 2, entry.id)
            XCTAssertTrue(far.primitives.allSatisfy { $0.lod == .far }, entry.id)
            XCTAssertEqual(far.summary.nightEmissiveCount, 0, entry.id)
        }
        let near = try Builder.build(entry: template("sanyo-okayama"), lod: .near)
        XCTAssertTrue(near.primitives.allSatisfy { $0.lod == .near })
        XCTAssertEqual(near.summary.count(of: .platformFence), 4 * 16, "four platform edges, a panel a car")
    }

    // MARK: - Tracks and clearances

    func testTheTopologiesTrackAndThroughTrackCounts() {
        let expected: [ShinkansenStationTopology: (tracks: Int, through: Int, platforms: Int)] = [
            .twoSideTunnelBracketedAllStop: (2, 0, 2),
            .twoSideTwoPassThrough: (4, 2, 2),
            .mixedIslandSideThreeTrackTwoPassThrough: (5, 2, 2),
            .twoIslandFourTrackAllStop: (4, 0, 2),
        ]
        for topology in ShinkansenStationTopology.allCases {
            guard let want = expected[topology] else { return XCTFail("\(topology) not listed") }
            XCTAssertEqual(topology.trackCount, want.tracks, "\(topology)")
            XCTAssertEqual(topology.passThroughTrackCount, want.through, "\(topology)")
            XCTAssertEqual(topology.platformCount, want.platforms, "\(topology)")
            let layout = ShinkansenTrackLayout.make(topology: topology, dimensions: ShinkansenStationDimensions())
            XCTAssertEqual(layout.tracks.count, want.tracks, "\(topology)")
            XCTAssertEqual(layout.passThroughTrackCount, want.through, "\(topology)")
            XCTAssertEqual(layout.platforms.count, want.platforms, "\(topology)")
            XCTAssertEqual(layout.platforms.filter { $0.kind == .island }.count, topology.islandPlatformCount, "\(topology)")
        }
        for entry in Spec.all {
            let summary = Builder.build(entry: entry, lod: .near).summary
            XCTAssertEqual(summary.trackCenterYs.count, entry.topology.trackCount, entry.id)
            XCTAssertEqual(summary.passThroughTrackCount, entry.topology.passThroughTrackCount, entry.id)
            XCTAssertEqual(summary.count(of: .trackSlab), entry.topology.trackCount, entry.id)
            XCTAssertEqual(summary.count(of: .rail), 2 * entry.topology.trackCount, entry.id)
            XCTAssertEqual(summary.count(of: .platformSlab), entry.topology.platformCount, entry.id)
        }
    }

    func testEveryStoppingTrackMeetsItsPlatformEdgeAtTheStructureGauge() {
        for entry in Spec.all {
            let geometry = Builder.build(entry: entry, lod: .near)
            let layout = geometry.layout
            XCTAssertTrue(geometry.summary.clearanceOK, "\(entry.id): \(geometry.summary.clearanceProblems)")
            XCTAssertEqual(geometry.summary.platformEdgeClearances.count, entry.topology.stoppingTrackCount, entry.id)
            for clearance in geometry.summary.platformEdgeClearances {
                XCTAssertEqual(clearance, entry.dimensions.structureGaugeHalfWidth, accuracy: 1e-9, entry.id)
                XCTAssertTrue(ShinkansenStationDimensions.structureGaugeHalfWidthRange.contains(clearance), entry.id)
            }
            for track in layout.tracks {
                for platform in layout.platforms {
                    XCTAssertGreaterThanOrEqual(platform.distance(toTrackAt: track.centerY), 1.70 - 1e-9, "\(entry.id) track \(track.index)")
                }
                if track.role == .passThrough {
                    XCTAssertTrue(layout.platforms.allSatisfy { $0.distance(toTrackAt: track.centerY) > 1.75 }, "\(entry.id) through \(track.index)")
                }
            }
            let ys = layout.trackCenterYs
            XCTAssertEqual(ys, ys.sorted(), entry.id)
            for (first, second) in zip(ys, ys.dropFirst()) {
                XCTAssertGreaterThanOrEqual(second - first, 4.30 - 1e-9, entry.id)
            }
            let through = layout.tracks.filter { $0.role == .passThrough }.map(\.centerY)
            if through.count == 2 {
                XCTAssertEqual(through[1] - through[0], 4.30, accuracy: 1e-9, "\(entry.id): the through tracks are the main lines")
            }
            XCTAssertEqual(entry.dimensions.trackGauge, 1.435)
        }
    }

    func testAClearanceProblemIsReported() {
        var dimensions = ShinkansenStationDimensions()
        dimensions.structureGaugeHalfWidth = 1.2
        let layout = ShinkansenTrackLayout.make(topology: .twoSideTwoPassThrough, dimensions: dimensions)
        XCTAssertFalse(layout.clearanceProblems(dimensions: dimensions).isEmpty)
        dimensions = ShinkansenStationDimensions()
        dimensions.trackCenterSpacing = 3.8
        let tight = ShinkansenTrackLayout.make(topology: .twoIslandFourTrackAllStop, dimensions: dimensions)
        XCTAssertFalse(tight.clearanceProblems(dimensions: dimensions).isEmpty)
    }

    // MARK: - Tunnel portals and the large stations

    func testAtamiAndShinKobeHavePortalsAtBothEndsClearOfThePlatforms() throws {
        for id in ["tokaido-atami", "sanyo-shin-kobe"] {
            let entry = try template(id)
            XCTAssertEqual(entry.tunnelPortals, .bothEnds, id)
            for lod in ShinkansenLOD.allCases {
                let geometry = Builder.build(entry: entry, lod: lod)
                let portals = geometry.primitives.filter(\.partTag.isTunnelPortal)
                XCTAssertTrue(portals.contains { $0.centerX > 0 }, "\(id) \(lod): east portal")
                XCTAssertTrue(portals.contains { $0.centerX < 0 }, "\(id) \(lod): west portal")
                let halfPlatform = entry.platformLengthMeters / 2
                for portal in portals {
                    XCTAssertGreaterThan(min(abs(portal.minX), abs(portal.maxX)), halfPlatform, id)
                    for other in geometry.primitives where other.partTag == .platformSlab || other.partTag == .canopyRoof {
                        XCTAssertFalse(portal.intersects(other), "\(id): a portal reaches the \(other.partTag)")
                    }
                }
                XCTAssertEqual(geometry.frame.portalCenterX, halfPlatform + entry.dimensions.portalOffset, accuracy: 1e-9, id)
            }
            let near = Builder.build(entry: entry, lod: .near).summary
            XCTAssertEqual(near.count(of: .tunnelPortalPillar), 4, id)
            XCTAssertEqual(near.count(of: .tunnelPortalLintel), 2, id)
            XCTAssertEqual(near.count(of: .tunnelHillside), 2, id)
        }
        for entry in Spec.all where entry.topology != .twoSideTunnelBracketedAllStop {
            XCTAssertFalse(entry.tunnelPortals.hasPortals, entry.id)
            let geometry = Builder.build(entry: entry, lod: .near)
            XCTAssertFalse(geometry.primitives.contains { $0.partTag.isTunnelPortal }, entry.id)
            XCTAssertEqual(geometry.frame.portalCenterX, 0, entry.id)
        }
    }

    func testMiharaIsPendingAndOkayamaAndHiroshimaStopEveryTrain() throws {
        XCTAssertEqual(Spec.all.filter(\.passingTrackVerificationPending).map(\.id), ["sanyo-mihara"])
        let mihara = try template("sanyo-mihara")
        XCTAssertEqual(mihara.topology, .twoSideTwoPassThrough)
        for id in ["sanyo-okayama", "sanyo-hiroshima"] {
            let entry = try template(id)
            XCTAssertTrue(entry.isLargeReferencePrototype, id)
            let layout = Builder.build(entry: entry, lod: .near).layout
            XCTAssertEqual(layout.tracks.count, 4, id)
            XCTAssertEqual(layout.passThroughTrackCount, 0, id)
            XCTAssertTrue(layout.tracks.allSatisfy { $0.role == .stopping }, id)
            XCTAssertTrue(layout.platforms.allSatisfy { $0.kind == .island && $0.servedTrackIndices.count == 2 }, id)
        }
        let hiroshima = try template("sanyo-hiroshima")
        XCTAssertTrue(hiroshima.elevatedTramLinkReserved)
        XCTAssertTrue(hiroshima.landmarkTag.contains("minamoa"))
        XCTAssertEqual(Spec.all.filter(\.elevatedTramLinkReserved).map(\.id), ["sanyo-hiroshima"])
        XCTAssertEqual(try template("sanyo-fukuyama").landmarkTag, "fukuyama-castle")
        XCTAssertEqual(try template("tokaido-atami").landmarkTag, "atami-onsen-hillside")
        XCTAssertTrue(try template("sanyo-shin-kobe").landmarkTag.contains("rokko"))
    }

    // MARK: - Structure

    func testPiersAndPortalFramesAreSpacedAndClearOfTheConcourse() {
        for entry in Spec.all {
            let geometry = Builder.build(entry: entry, lod: .near)
            let spacing = entry.dimensions.pierSpacing
            let piers = Builder.pierPositions(for: entry, frame: geometry.frame)
            XCTAssertFalse(piers.isEmpty, entry.id)
            for x in piers {
                XCTAssertEqual(x / spacing, (x / spacing).rounded(), accuracy: 1e-9, entry.id)
                XCTAssertLessThanOrEqual(abs(x) + Builder.pierThickness / 2, geometry.frame.deckHalfLength, entry.id)
            }
            let concourse = geometry.boxes(tagged: .concourse)
            XCTAssertEqual(concourse.count, 1, entry.id)
            for pier in geometry.boxes(tagged: .viaductPier) {
                XCTAssertFalse(concourse.contains { $0.intersects(pier) }, entry.id)
                XCTAssertGreaterThanOrEqual(abs(pier.centerX) - Builder.pierThickness / 2, entry.dimensions.concourseLength / 2 + 1 - 1e-9, entry.id)
            }
            let masts = Builder.catenaryPortalPositions(for: entry, frame: geometry.frame)
            for (first, second) in zip(masts, masts.dropFirst()) {
                XCTAssertEqual(second - first, entry.dimensions.catenaryPortalSpacing, accuracy: 1e-9, entry.id)
            }
            XCTAssertEqual(geometry.summary.count(of: .catenaryMast), 2 * masts.count, entry.id)
            XCTAssertEqual(geometry.summary.count(of: .catenaryBeam), masts.count, entry.id)
            for wire in geometry.boxes(tagged: .contactWire) {
                XCTAssertEqual(wire.centerZ - geometry.frame.railTopZ, 5.0, accuracy: 1e-9, entry.id)
            }
            XCTAssertEqual(geometry.frame.platformTopZ - geometry.frame.railTopZ, 1.25, accuracy: 1e-9, entry.id)
            XCTAssertEqual(geometry.frame.deckTopZ, entry.viaductHeightMeters, entry.id)
            for barrier in geometry.boxes(tagged: .soundBarrier) {
                XCTAssertTrue(ShinkansenStationDimensions.soundBarrierHeightRange.contains(barrier.sizeZ), entry.id)
            }
            XCTAssertLessThan(geometry.frame.concourseTopZ, geometry.frame.girderBottomZ, entry.id)
            XCTAssertEqual(Builder.problems(geometry, entry: entry), [], entry.id)
            XCTAssertEqual(Builder.problems(Builder.build(entry: entry, lod: .far), entry: entry), [], entry.id)
        }
    }

    // MARK: - Z-fighting

    func testNoStationHasCoplanarOverlaps() {
        for entry in Spec.all {
            for lod in ShinkansenLOD.allCases {
                let conflicts = Builder.build(entry: entry, lod: lod).validateNoCoplanarOverlap()
                XCTAssertEqual(conflicts, [], "\(entry.id) \(lod)")
            }
        }
    }

    func testTheCoplanarCheckCatchesFlickeringFaces() {
        func box(_ z0: Double, _ z1: Double, x: Double = 0, size: Double = 10) -> ShinkansenBoxPrimitive {
            ShinkansenBoxPrimitive(partTag: .platformSlab, centerX: x, centerY: 0, centerZ: (z0 + z1) / 2,
                                   sizeX: size, sizeY: size * 0.4, sizeZ: z1 - z0, colorHex: 0xFFDCD6C8, emissiveNight: false, lod: .near)
        }
        // Two tops 0.005 m apart, overlapping: flicker (their sides are 0.4 m and more apart).
        XCTAssertEqual(Builder.validateNoCoplanarOverlap([box(0, 1), box(0.5, 1.005, size: 8)]).count, 1)
        // A strip lifted 0.02 m: fine.
        XCTAssertEqual(Builder.validateNoCoplanarOverlap([box(0, 1), box(1, 1.02)]), [])
        // Side by side, touching along an edge: fine.
        XCTAssertEqual(Builder.validateNoCoplanarOverlap([box(0, 1), box(0, 1, x: 10)]), [])
        // The same box twice: every face.
        XCTAssertEqual(Builder.validateNoCoplanarOverlap([box(0, 1), box(0, 1)]).count, 6)
    }

    func testWarningStripsAreLiftedOffThePlatform() {
        for entry in Spec.all {
            let geometry = Builder.build(entry: entry, lod: .near)
            let strips = geometry.boxes(tagged: .warningStrip)
            XCTAssertEqual(strips.count, geometry.layout.platforms.map(\.servedTrackIndices.count).reduce(0, +), entry.id)
            for strip in strips {
                XCTAssertEqual(strip.minZ, geometry.frame.platformTopZ, accuracy: 1e-9, entry.id)
                XCTAssertGreaterThanOrEqual(strip.maxZ - geometry.frame.platformTopZ, 0.02 - 1e-9, entry.id)
                XCTAssertEqual(strip.colorHex, 0xFFF2C94C, entry.id)
            }
        }
    }

    // MARK: - Night, colours

    func testNightLightsAreThere() {
        for entry in Spec.all {
            let geometry = Builder.build(entry: entry, lod: .near)
            let lit = geometry.primitives.filter(\.emissiveNight)
            XCTAssertGreaterThan(geometry.summary.nightEmissiveCount, 0, entry.id)
            XCTAssertEqual(lit.count, geometry.summary.nightEmissiveCount, entry.id)
            XCTAssertTrue(lit.contains { $0.partTag == .canopyLight }, entry.id)
            XCTAssertTrue(lit.contains { $0.partTag == .concourseWindow }, entry.id)
            XCTAssertTrue(lit.allSatisfy { $0.partTag == .canopyLight || $0.partTag == .concourseWindow }, entry.id)
        }
    }

    func testTheCorridorsColours() {
        XCTAssertEqual(ShinkansenCorridorOperator.jrCentralTokaido.livery.corridorBand, 0xFFFF7F00)
        XCTAssertEqual(ShinkansenCorridorOperator.jrWestSanyo.livery.corridorBand, 0xFF0072BC)
        XCTAssertEqual(ShinkansenStationLiveryPalette.rgb(0xFF0072BC), 0x0072BC)
        for palette in [ShinkansenStationLiveryPalette.jrCentral, .jrWest] {
            XCTAssertTrue(palette.allColors.allSatisfy { $0 >> 24 == 0xFF })
            XCTAssertEqual(palette.allColors.count, 18)
        }
        for entry in Spec.all {
            let geometry = Builder.build(entry: entry, lod: .near)
            let band = entry.livery.corridorBand
            XCTAssertTrue(geometry.boxes(tagged: .nameBoardBand).allSatisfy { $0.colorHex == band }, entry.id)
            XCTAssertTrue(geometry.boxes(tagged: .concourseBand).allSatisfy { $0.colorHex == band }, entry.id)
            XCTAssertEqual(geometry.summary.count(of: .nameBoard), 2 * entry.topology.platformCount, entry.id)
        }
    }

    // MARK: - Determinism and Codable

    func testTheBuilderIsDeterministic() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        for entry in Spec.all {
            for lod in ShinkansenLOD.allCases {
                let first = Builder.build(entry: entry, lod: lod)
                let second = Builder.build(entry: entry, lod: lod)
                XCTAssertEqual(first, second, "\(entry.id) \(lod)")
                XCTAssertEqual(try encoder.encode(first), try encoder.encode(second), "\(entry.id) \(lod)")
            }
        }
    }

    func testTheCatalogueAndAGeometryRoundTripThroughCodable() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let decoder = JSONDecoder()
        let catalogue = try decoder.decode([ShinkansenStationTemplateEntry].self, from: try encoder.encode(Spec.all))
        XCTAssertEqual(catalogue, Spec.all)
        for id in ["tokaido-atami", "sanyo-himeji", "sanyo-hiroshima"] {
            let geometry = try Builder.build(entry: template(id), lod: .near)
            let decoded = try decoder.decode(ShinkansenStationGeometry.self, from: try encoder.encode(geometry))
            XCTAssertEqual(decoded, geometry, id)
        }
        let dimensions = try decoder.decode(ShinkansenStationDimensions.self, from: try encoder.encode(ShinkansenStationDimensions()))
        XCTAssertEqual(dimensions, ShinkansenStationDimensions())
    }
}
