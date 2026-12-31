import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// Decision 407: each line's viaduct as its kind of railway builds it: the
/// High Speed Rail's wide box girder on one tall pier, the Taiwan
/// Railway's double-track girder on a wall pier, a metro's on one column
/// under a T-shaped cap, and a steel truss over a river.
final class Map3DViaductTests: XCTestCase {
    /// Two tracks of `system` 400 m east, 12 m over the ground, `apart`
    /// millionths of a degree (about 0.11 m each) north of each other,
    /// laid in a builder round Taipei; its chunks' meshes, near and close.
    private func pair(_ system: String, apart: Int, height: Int = 120, water: Bool = false) throws -> (mesh: Map3DMesh, rail: Float, middle: Float) {
        let latitude = 25.0478, longitude = 121.5170
        let world = GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
        let frame = try XCTUnwrap(RealWorldFrame(world: world))
        let metre = Double(WorldCoordinate.unitsPerMetre)
        let origin = frame.worldPosition(latitude: latitude, longitude: longitude)
        var builder = Map3DScene.Builder(originX: origin.x, originY: origin.y,
                                         region: WorldRegion(minX: origin.x - 2_000 * metre, minY: origin.y - 2_000 * metre,
                                                             maxX: origin.x + 2_000 * metre, maxY: origin.y + 2_000 * metre),
                                         world: world)
        if water {
            // A river under the whole of it.
            for x in stride(from: -320.0, through: 320, by: 32) {
                for z in stride(from: -64.0, through: 64, by: 32) {
                    let ring = [(-400.0, -100.0), (400, -100), (400, 100), (-400, 100)].map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }
                    builder.state.baseMap.waterCells[Map3DScene.ChunkKey(column: builder.gridCell(x, origin: builder.originX),
                                                           row: builder.gridCell(z, origin: builder.originY))] = [[ring]]
                }
            }
        }
        let lon = Int(longitude * 1e6) - 2_000, lat = Int(latitude * 1e6)
        let json = #"{"systems":["\#(system)"],"ways":[{"system":0,"kind":"b","points":[\#(lon),\#(lat),\#(height),4000,0,0]},"#
            + #"{"system":0,"kind":"b","points":[\#(lon),\#(lat - apart),\#(height),4000,0,0]}]}"#
        _ = builder.realTracks(try RealRailTracks(data: Data(json.utf8)), systems: [system], frame: frame, clearOf: Map3DRealTrains.PlayerTrack([]))
        let mesh = builder.chunks().reduce(into: Map3DMesh()) { $0.append($1.mesh); $0.append($1.close) }
        let a = builder.point(x: origin.x, y: origin.y, height: 0)
        let ground = builder.drawnGround(x: a.x, z: a.z)
        let north = frame.worldPosition(latitude: latitude, longitude: longitude)
        let south = frame.worldPosition(latitude: latitude - Double(apart) / 1e6, longitude: longitude)
        let middle = (builder.point(x: north.x, y: north.y, height: 0).z + builder.point(x: south.x, y: south.y, height: 0).z) / 2
        return (mesh, ground + 12 + Map3DScene.railLift, middle)
    }

    /// The piers' feet, the vertices on the ground away from the ends,
    /// in clusters along the line (x): each cluster's middle and spread
    /// across it (z).
    private func piers(_ mesh: Map3DMesh, under rail: Float) -> [(x: Float, across: ClosedRange<Float>)] {
        let feet = mesh.vertices.filter { $0.y < rail - 10 && abs($0.x) < 150 }.sorted { $0.x < $1.x }
        var clusters: [[Map3DVertex]] = []
        for foot in feet {
            if let last = clusters.last?.last, foot.x - last.x < 4 { clusters[clusters.count - 1].append(foot) } else { clusters.append([foot]) }
        }
        // Those whole within the stretch looked at.
        return clusters.map { cluster in
            (cluster.map(\.x).reduce(0, +) / Float(cluster.count), cluster.map(\.z).min()!...cluster.map(\.z).max()!)
        }.filter { abs($0.x) < 140 }
    }

    /// How wide the deck is, across both tracks, at the bed's foot.
    private func deck(_ mesh: Map3DMesh, rail: Float) -> Float {
        let top = mesh.vertices.filter { abs($0.y - (rail - Map3DScene.Builder.bedDrop)) < 0.05 && abs($0.x) < 150 }.map(\.z)
        return (top.max() ?? 0) - (top.min() ?? 0)
    }

    /// The High Speed Rail's two tracks, 4.5 m apart, on one box girder
    /// 13 m wide, on one pier every 35 m under their middle.
    func testTheHighSpeedRailsViaductIsOneWideGirderOnOnePier() throws {
        let (mesh, rail, middle) = try pair("thsr_sched", apart: 41)
        XCTAssertEqual(deck(mesh, rail: rail), 13, accuracy: 0.6)
        let standing = piers(mesh, under: rail)
        XCTAssertGreaterThanOrEqual(standing.count, 7)
        for (a, b) in zip(standing, standing.dropFirst()) { XCTAssertEqual(b.x - a.x, 35, accuracy: 0.5) }
        for pier in standing {
            XCTAssertLessThanOrEqual(pier.across.upperBound - pier.across.lowerBound, 5, "one pier for both tracks")
            XCTAssertEqual((pier.across.lowerBound + pier.across.upperBound) / 2, middle, accuracy: 0.3, "under their middle")
        }
    }

    /// A metro's two tracks on one round column each span, a T-shaped cap
    /// across both girders on top.
    func testAMetrosViaductStandsOnOneColumnUnderATCap() throws {
        let (mesh, rail, middle) = try pair("mrt", apart: 34)
        let standing = piers(mesh, under: rail)
        XCTAssertGreaterThanOrEqual(standing.count, 8)
        for (a, b) in zip(standing, standing.dropFirst()) { XCTAssertEqual(b.x - a.x, 30, accuracy: 0.5) }
        for pier in standing {
            XCTAssertLessThanOrEqual(pier.across.upperBound - pier.across.lowerBound, 2.1, "one column")
            XCTAssertEqual((pier.across.lowerBound + pier.across.upperBound) / 2, middle, accuracy: 0.3)
            // The cap: under the girders, wider than both tracks.
            let cap = mesh.vertices.filter { abs($0.x - pier.x) < 1.5 && $0.y < rail - 2.3 && $0.y > rail - 5 }.map(\.z)
            XCTAssertGreaterThanOrEqual((cap.max() ?? 0) - (cap.min() ?? 0), 3.7 + 3, "a T across both tracks")
        }
    }

    /// The Taiwan Railway's two tracks, 4 m apart, on one wall pier a
    /// span, 32 m apart as the reference's (rail-3d `PIER_M`).
    func testTheRailwaysDoubleTrackStandsOnOneWallPier() throws {
        let (mesh, rail, middle) = try pair("tra_sched", apart: 36)
        XCTAssertEqual(deck(mesh, rail: rail), 9, accuracy: 0.6)
        let standing = piers(mesh, under: rail)
        XCTAssertGreaterThanOrEqual(standing.count, 8)
        for (a, b) in zip(standing, standing.dropFirst()) { XCTAssertEqual(b.x - a.x, 32, accuracy: 0.5) }
        for pier in standing {
            XCTAssertEqual((pier.across.lowerBound + pier.across.upperBound) / 2, middle, accuracy: 0.3)
        }
    }

    /// Decision 600: a railway's two tracks 6 m apart on one deck, the
    /// slot between their girders filled; a metro's twin girders as far
    /// apart keep theirs.
    func testTheRailwaysWiderPairIsOneDeckAndAMetrosKeepsItsSlot() throws {
        func slab(_ mesh: Map3DMesh, rail: Float, middle: Float) -> Bool {
            mesh.vertices.contains { abs($0.z - middle) < 0.3 && $0.y > rail - Map3DScene.Builder.bedDrop - 0.05 && $0.y < rail + 1 && abs($0.x) < 150 }
        }
        let (railway, rail, middle) = try pair("tra_sched", apart: 54)
        XCTAssertEqual(deck(railway, rail: rail), 11, accuracy: 0.6)
        XCTAssertTrue(slab(railway, rail: rail, middle: middle), "one deck across the middle")
        let (metro, metroRail, metroMiddle) = try pair("mrt", apart: 54)
        XCTAssertFalse(slab(metro, rail: metroRail, middle: metroMiddle), "a metro's slot stays open")
    }

    /// Over a river the Taiwan Railway's tracks cross on a steel truss
    /// standing 6 m over the rails, its sides outside both tracks, none
    /// between them.
    func testTheRailwayCrossesARiverOnASteelTruss() throws {
        let (mesh, rail, middle) = try pair("tra_sched", apart: 36, water: true)
        let high = mesh.vertices.filter { $0.y > rail + 5 && abs($0.x) < 150 }
        XCTAssertFalse(high.isEmpty, "the truss's top")
        XCTAssertFalse(mesh.vertices.contains { abs($0.z - middle) < 1 && $0.y > rail + 1 && $0.y < rail + 5 && abs($0.x) < 150 }, "no side between the tracks")
        let (dry, dryRail, _) = try pair("tra_sched", apart: 36)
        // Decision 1937: its barriers and their posts reach 2.45 m.
        XCTAssertFalse(dry.vertices.contains { $0.y > dryRail + 2.5 }, "no truss over dry land")
    }

    /// The player's track over the water (a bridge) is a truss too.
    func testThePlayersBridgeIsATruss() {
        let world = GameWorld.newGame()
        var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
        let line = stride(from: Float(0), through: 240, by: 16).map { Map3DPoint($0, 12, 100) }
        builder.addTrackPiece(line, kind: .bridge)
        let mesh = builder.chunks().reduce(into: Map3DMesh()) { $0.append($1.mesh); $0.append($1.close) }
        XCTAssertTrue(mesh.vertices.contains { $0.y > 17 })
    }

    /// Decision 2392: curved double tracks whose pier requests stagger by
    /// 12.5–15 m along the line (crossing a 12 m spatial cell boundary) must
    /// still merge into one shared pier instead of spawning 2× dense columns.
    func testStaggeredCurvedPairMergesIntoOneSharedPierPastTwelveMetreCell() {
        var requests: [Map3DViaducts.Pier] = []
        // Metro (30 m span, reach 15 m): place track A at x = 12.1 + 30*k
        // and track B staggered by -14.2 m (x = -2.1 + 30*k), 4 m apart in z.
        // Previously cell(12.1)=1 and cell(-2.1)=-1 differed by dc=2 and missed!
        for k in 0..<8 {
            let xA: Float = 12.1 + Float(k) * 30
            let xB: Float = xA - 14.2
            requests.append(.init(top: Map3DPoint(xA, 10, 0), foot: 0, forward: Map3DPoint(1, 0, 0), kind: .viaduct, viaduct: .metro, piece: 0))
            requests.append(.init(top: Map3DPoint(xB, 10, 4), foot: 0, forward: Map3DPoint(1, 0, 0), kind: .viaduct, viaduct: .metro, piece: 1))
        }
        let groups = Map3DViaducts.sharedPiers(of: requests)
        XCTAssertEqual(groups.count, 8, "every staggered pair must merge into 1 shared pier (never 16)")
        XCTAssertTrue(groups.allSatisfy { $0.count == 2 })

        // High Speed Rail (35 m span, reach 17.5 m) staggered by 16.8 m.
        var hsr: [Map3DViaducts.Pier] = []
        for k in 0..<6 {
            let xA: Float = 24.1 + Float(k) * 35
            let xB: Float = xA - 16.8
            hsr.append(.init(top: Map3DPoint(xA, 12, 0), foot: 0, forward: Map3DPoint(1, 0, 0), kind: .viaduct, viaduct: .highSpeed, piece: 0))
            hsr.append(.init(top: Map3DPoint(xB, 12, 4.5), foot: 0, forward: Map3DPoint(1, 0, 0), kind: .viaduct, viaduct: .highSpeed, piece: 1))
        }
        let hsrGroups = Map3DViaducts.sharedPiers(of: hsr)
        XCTAssertEqual(hsrGroups.count, 6)
        XCTAssertTrue(hsrGroups.allSatisfy { $0.count == 2 })
    }

    /// Decision 2392: tall valley viaducts (e.g. 28 m Taoyuan Airport MRT in
    /// Luzhu) transition smoothly to realistic long-span box-girder spacing
    /// and sturdier piers while urban low viaducts (<= 15 m) remain exact.
    func testTallValleyViaductUsesLongSpanAndSturdierPiersWhileUrbanStaysBase() throws {
        // Urban <= 15 m stays exact base span & 1.0× pier scale.
        XCTAssertEqual(Map3DViaduct.effectiveSpan(base: 30, railHeight: 12), 30, accuracy: 0.001)
        XCTAssertEqual(Map3DViaduct.effectiveSpan(base: 32, railHeight: 15), 32, accuracy: 0.001)
        XCTAssertEqual(Map3DViaduct.tallPierScale(columnHeight: 12), 1, accuracy: 0.001)

        // Tall 28 m Luzhu valley metro viaduct transitions to ~49.5 m spans and wider columns.
        let (tallMesh, tallRail, _) = try pair("mrt", apart: 34, height: 280)
        let tallStanding = piers(tallMesh, under: tallRail + 16)
        // Compute spans on a 400 m stretch at 28 m height (base ground + 28 m).
        let feet = tallMesh.vertices.filter { $0.y < tallRail - 2 && abs($0.x) < 160 }.sorted { $0.x < $1.x }
        var clusters: [[Map3DVertex]] = []
        for foot in feet {
            if let last = clusters.last?.last, foot.x - last.x < 6 { clusters[clusters.count - 1].append(foot) } else { clusters.append([foot]) }
        }
        let centers = clusters.map { c in (x: c.map(\.x).reduce(0, +) / Float(c.count), spanAcross: (c.map(\.z).max() ?? 0) - (c.map(\.z).min() ?? 0)) }
            .filter { abs($0.x) < 145 }
        XCTAssertGreaterThanOrEqual(centers.count, 4)
        XCTAssertLessThanOrEqual(centers.count, 7, "tall 28 m viaduct must have far fewer piers than urban 30 m spacing (\(tallStanding.count))")
        for (a, b) in zip(centers, centers.dropFirst()) {
            XCTAssertGreaterThan(b.x - a.x, 44, "tall valley metro span widens past 44 m")
            XCTAssertLessThan(b.x - a.x, 54)
        }
        for c in centers {
            XCTAssertGreaterThan(c.spanAcross, 2.2, "tall 28 m metro column thickens past thin 1.8 m urban stilt")
        }
    }

    /// Decision 2466 (review L-187 P3-1): a real track is laid in pieces cut
    /// every 256 m along it. Where it stands taller than 15 m (the High Speed
    /// Rail's 17.55 m round an unbought Taichung station) its spans widen,
    /// and each piece used to start its piers from its own first span, so
    /// they bunched up or spread out at every cut. Counted from the track's
    /// own start, the pieces stand the piers the whole track stands, each gap
    /// the span its height asks for.
    func testTallRealTracksPiersRunOnEvenlyOverItsCutsEvery256Metres() throws {
        let base = Map3DViaduct.highSpeed.look().span
        let along = stride(from: 0.0, through: 1_600, by: 10).map { $0 }
        // 12 m, up to 17.55 m, on up to 26 m, and down to 12 m again.
        func height(_ at: Double) -> Float {
            switch at {
            case ..<300: 12
            case ..<500: 12 + Float((at - 300) / 200) * 5.55
            case ..<700: 17.55
            case ..<1_000: 17.55 + Float((at - 700) / 300) * 8.45
            default: max(12, 26 - Float((at - 1_000) / 400) * 14)
            }
        }
        let heights = along.map(height)
        let line = zip(along, heights).map { Map3DPoint(Float($0), $1, 40) }
        let grounds = [Float](repeating: 0, count: line.count)
        let spans = try XCTUnwrap(Map3DPierCount.spans(along: along, railHeights: heights, base: base))
        var whole = Map3DViaducts()
        whole.add(line, grounds: grounds, kind: .viaduct, viaduct: .highSpeed, from: 0, spans: spans)
        var cut = Map3DViaducts()
        let pieces = Map3DScene.Builder.pieces(of: Array(along.indices), along: along)
        XCTAssertGreaterThanOrEqual(pieces.count, 6)
        for piece in pieces {
            cut.add(piece.map { line[$0] }, grounds: piece.map { grounds[$0] }, kind: .viaduct, viaduct: .highSpeed,
                    from: Float(along[piece[0]]), spans: piece.map { spans[$0] })
        }
        let wholeAt = whole.piers.map(\.top.x), cutAt = cut.piers.map(\.top.x)
        XCTAssertEqual(cutAt.count, wholeAt.count, "\(cutAt) against \(wholeAt)")
        for (a, b) in zip(cutAt, wholeAt) { XCTAssertEqual(a, b, accuracy: 0.01) }
        // The first half a span on; then every gap the span of its height,
        // over a cut as anywhere else.
        XCTAssertEqual(try XCTUnwrap(cutAt.first), base / 2, accuracy: 0.01)
        for (a, b) in zip(cutAt, cutAt.dropFirst()) {
            let between = stride(from: Double(a), through: Double(b), by: 1).map(height)
            let low = Map3DViaduct.effectiveSpan(base: base, railHeight: between.min() ?? 0)
            let high = Map3DViaduct.effectiveSpan(base: base, railHeight: between.max() ?? 0)
            XCTAssertGreaterThanOrEqual(b - a, low - 0.5, "gap \(a)–\(b)")
            XCTAssertLessThanOrEqual(b - a, high + 0.5, "gap \(a)–\(b)")
        }
        // Each pier keeps the span it stands in, for decision 2392's merging
        // and decision 1052's sliding off a road.
        for pier in cut.piers {
            XCTAssertEqual(pier.span, Map3DViaduct.effectiveSpan(base: base, railHeight: height(Double(pier.top.x))), accuracy: 0.6)
        }
        // A piece cut short at a landmark's deck reads the count where it
        // starts and ends.
        let part = Array(line[23...40]).map { $0 + Map3DPoint(0.5, 0, 0) }
        let partSpans = Map3DPierCount.spans(spans, along: line, of: part, from: 230.5)
        XCTAssertEqual(partSpans.first ?? 0, spans[23] + 0.5 / Double(base), accuracy: 1e-4)
        XCTAssertEqual(partSpans.count, part.count)
        // A track nowhere taller than 15 m keeps decision 2392's urban
        // piers, every base span from where the piece says it starts.
        XCTAssertNil(Map3DPierCount.spans(along: [0, 100, 200], railHeights: [12, 15, 9], base: base))
    }

    /// Decision 2392: Wenhu Line (.rubber) and MRT/HSR (.slab/.thirdRail/.wiredMetro)
    /// viaducts must NOT emit the legacy coplanar −0.20 m dark ballast strip on
    /// top of their own trackSlab, preventing Z-fighting down the track centre.
    func testNonBallastedViaductsWithOwnTrackSlabEmitZeroCoplanarBallastRibbon() {
        let world = GameWorld.newGame()
        for (viaduct, track) in [(Map3DViaduct.metro, Map3DTrackKind.rubber), (.metro, .thirdRail), (.metro, .wiredMetro), (.highSpeed, .slab)] {
            var builder = Map3DScene.Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            let railY: Float = 12
            let line = stride(from: Float(0), through: 160, by: 16).map { Map3DPoint($0, railY, 100) }
            builder.addTrackPiece(line, kind: .viaduct, viaduct: viaduct, track: track)
            builder.addViaducts()
            let nearVerts = builder.nearMeshes.values.flatMap(\.vertices)
            let slabY = railY + Map3DTrackKind.slabTop
            let darkAtSlabTop = nearVerts.filter { abs($0.y - slabY) < 0.005 && $0.color == Map3DPalette.ballast }
            let ownSlabAtTop = nearVerts.filter { abs($0.y - slabY) < 0.005 && $0.color == Map3DTrackKind.slabColour }
            XCTAssertTrue(darkAtSlabTop.isEmpty, "\(viaduct)/\(track): must emit 0 coplanar ballast vertices at y=\(slabY)")
            XCTAssertFalse(ownSlabAtTop.isEmpty, "\(viaduct)/\(track): must still emit its own trackSlab at y=\(slabY)")
        }
    }
}
