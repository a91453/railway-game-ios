import Foundation
@testable import GameCore
@testable import GamePresentation
import XCTest

/// ARCHITECTURE decision 326: the overhead line over the track.
final class Map3DOverheadLineTests: XCTestCase {
    private typealias Builder = Map3DScene.Builder

    /// A builder with `tracks` (their z) straight along x from −200 to
    /// 200 m, and `platforms` (their offset to the right, +z, of the
    /// track at z 0, 3.2 m wide).
    private func builder(tracks: [Float] = [0], kind: TrackSectionKind = .surface, platforms: [Float] = [],
                         world: GameWorld = GameWorld.newGame()) -> Builder {
        var builder = Builder(originX: 0, originY: 0, region: WorldRegion(minX: -64_000, minY: -64_000, maxX: 64_000, maxY: 64_000),
                              world: world)
        builder.state.track.trackLines = tracks.map { (line($0), kind) }
        builder.state.platforms.laidPlatforms = platforms.map {
            Builder.LaidPlatform(station: StationID(rawValue: 1), line: line(0), offset: $0, width: 3.2, structure: .surface)
        }
        return builder
    }

    private func line(_ z: Float) -> [Map3DPoint] {
        stride(from: Float(-200), through: 200, by: 16).map { Map3DPoint($0, Map3DScene.railLift, z) }
    }

    /// Where each mast stands: the middle of its top, ``Builder/mastTop``
    /// above the rails, of steel or (decision 1937) concrete.
    private func mastTops(_ meshes: [Map3DScene.ChunkKey: Map3DMesh], top: Float = Builder.mastTop,
                          colors: Set<UInt32> = [Map3DPalette.mastSteel, Map3DPalette.concrete]) -> [Map3DPoint] {
        let tops = meshes.values.flatMap(\.vertices)
            .filter { colors.contains($0.color) && $0.ny > 0.9 && abs($0.y - (Map3DScene.railLift + top)) < 0.01 }
        var groups: [[Map3DPoint]] = []
        for top in tops.map({ Map3DPoint($0.x, $0.y, $0.z) }) {
            if let index = groups.firstIndex(where: { ($0[0] - top).length < 0.5 }) { groups[index].append(top) } else { groups.append([top]) }
        }
        return groups.map { group in group.reduce(Map3DPoint(0, 0, 0)) { $0 + $1 } * (1 / Float(group.count)) }.sorted { $0.x < $1.x }
    }

    private func wires(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> [Map3DVertex] {
        meshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.overheadWire }
    }

    func testMastsStandBesideOneTrackAtMostFiftyMetresApartCloseUpOnly() {
        var b = builder()
        b.addOverheadLine()
        let masts = mastTops(b.closeMeshes)
        XCTAssertEqual(masts.count, 9, "400 m: a mast every 50 m, one at each end")
        for (a, c) in zip(masts, masts.dropFirst()) { XCTAssertLessThanOrEqual(c.x - a.x, 50.01) }
        XCTAssertTrue(masts.allSatisfy { abs(abs($0.z) - Builder.mastOffset) < 0.01 }, "beside the track, all on one side")
        XCTAssertEqual(Set(masts.map { $0.z > 0 }).count, 1)
        // The wires over the track: the contact wire zigzagging, the
        // messenger above it.
        let wire = wires(b.closeMeshes)
        XCTAssertFalse(wire.isEmpty)
        XCTAssertTrue(wire.allSatisfy { abs($0.z) < Builder.wireStagger + 0.1 })
        XCTAssertEqual(wire.map(\.y).max() ?? 0, Map3DScene.railLift + Builder.messengerHeight + Builder.wireThickness / 2, accuracy: 0.05)
        // Close up only: nothing in the full or the simplified city.
        for meshes in [b.meshes, b.nearMeshes, b.farMeshes] { XCTAssertTrue(mastTops(meshes).isEmpty && wires(meshes).isEmpty) }
    }

    /// No mast in the street at a level crossing: the spacing put
    /// one at x 0, where a street crosses the track, and its traffic drove
    /// through it. The wire spans over the street to the masts either side.
    func testNoMastStandsInTheStreetAtALevelCrossing() {
        var b = builder()
        let crossing = Map3DLevelCrossing(point: Map3DPoint(0, Map3DScene.railLift, 0), along: Map3DPoint(0, 0, 1), kind: .secondary)
        b.state.streets.crossings = [crossing]
        b.addOverheadLine()
        let masts = mastTops(b.closeMeshes)
        XCTAssertFalse(masts.isEmpty)
        XCTAssertTrue(masts.allSatisfy { abs($0.x) > crossing.halfWidth + 0.5 }, "\(masts.map(\.x))")
        XCTAssertTrue(wires(b.closeMeshes).contains { abs($0.x) < 1 }, "the wire still hangs over the street")
    }

    func testALongLinesWiresStayInTheChunksTheyHangOver() {
        // 3 km of track: each chunk holds only the spans over it, so its
        // box is not seen, nor drawn close up, from all along the line.
        var b = builder()
        b.state.track.trackLines = [(stride(from: Float(-1_500), through: 1_500, by: 16).map { Map3DPoint($0, Map3DScene.railLift, 0) }, .surface)]
        b.addOverheadLine()
        XCTAssertGreaterThan(b.closeMeshes.count, 4)
        for mesh in b.closeMeshes.values {
            let xs = mesh.vertices.map(\.x)
            XCTAssertLessThanOrEqual((xs.max() ?? 0) - (xs.min() ?? 0), Map3DScene.chunkSize + Map3DOverheadLook.spacing(.railway))
        }
    }

    func testOnACurveTheMastsStandCloserSoTheWireStaysOverTheTrack() throws {
        // A curve of 300 m radius, a quarter of a circle.
        let arc = stride(from: Float(0), through: .pi / 2, by: 0.02).map { Map3DPoint(300 * cosf($0), 0, 300 * sinf($0)) }
        let path = try XCTUnwrap(Map3DStreetLife.Path(arc))
        let supports = Builder.wireSupports(path)
        for (a, c) in zip(supports, supports.dropFirst()) {
            XCTAssertLessThan(c - a, 34, "closer than on the straight")
            let from = path.at(a).point, to = path.at(c).point
            let across = try XCTUnwrap((to - from).normalized).cross(.up)
            for distance in stride(from: a, through: c, by: 1) {
                XCTAssertLessThanOrEqual(abs((path.at(distance).point - from).dot(across)), Builder.wireStray + 0.05)
            }
        }
        let straight = try XCTUnwrap(Map3DStreetLife.Path(line(0)))
        XCTAssertEqual(Builder.wireSupports(straight), stride(from: Float(0), through: 400, by: 40).map { $0 })
    }

    func testBesideOtherTrackTheMastsStandOutsideAndBetweenTwoNone() {
        var two = builder(tracks: [0, 4.5])
        two.addOverheadLine()
        let pairs = mastTops(two.closeMeshes)
        XCTAssertEqual(Set(pairs.map { ($0.z * 100).rounded() / 100 }), [-Builder.mastOffset, 4.5 + Builder.mastOffset])
        var three = builder(tracks: [-4.5, 0, 4.5])
        three.addOverheadLine()
        let outside = mastTops(three.closeMeshes)
        XCTAssertFalse(outside.isEmpty)
        XCTAssertTrue(outside.allSatisfy { abs($0.z) > 6 }, "the middle track hangs its wires from its neighbours'")
        XCTAssertTrue(wires(three.closeMeshes).contains { abs($0.z) < 0.5 }, "it still has its wires")
    }

    func testAMastStandsClearOfAPlatformOrAtItsBackWhenItMust() {
        var clear = builder(platforms: [3.2])
        clear.addOverheadLine()
        XCTAssertTrue(mastTops(clear.closeMeshes).allSatisfy { $0.z < 0 }, "on the side with no platform")
        // Another track on that side: on the platform, at its back
        // (Chien 2026-11-14: in its middle it stood in the passengers'
        // way), standing on it.
        var boxed = builder(tracks: [0, -4.5], platforms: [3.2])
        boxed.addOverheadLine()
        let onPlatform = mastTops(boxed.closeMeshes).filter { $0.z > 0 }
        XCTAssertFalse(onPlatform.isEmpty)
        XCTAssertTrue(onPlatform.allSatisfy { abs($0.z - (3.2 + 1.6 - Builder.mastFenceInset)) < 0.01 })
        // The footings' tops (their sides are shaded), a quarter of a metre
        // above the platform.
        let footings = boxed.closeMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.concrete && $0.z > 2 && $0.y < 3 }
        XCTAssertFalse(footings.isEmpty)
        XCTAssertTrue(footings.allSatisfy { abs($0.y - (Map3DScene.railLift + Builder.platformHeight + 0.25)) < 0.01 })
    }

    /// Decision 741: an island's two tracks (11 m apart, other track
    /// outside both) share one mast on its middle line, not one each in
    /// its halves.
    func testAnIslandsTwoTracksShareOneMastOnItsMiddle() {
        var island = builder(tracks: [-4.5, 0, 11, 15.5])
        let half: Float = 5.5 - 1.6
        island.state.platforms.laidPlatforms = [
            Builder.LaidPlatform(station: StationID(rawValue: 1), line: line(0), offset: 1.6 + half / 2, width: half, structure: .surface, island: true),
            Builder.LaidPlatform(station: StationID(rawValue: 1), line: line(11), offset: -(1.6 + half / 2), width: half, structure: .surface, island: true),
        ]
        island.addOverheadLine()
        let onIsland = mastTops(island.closeMeshes).filter { $0.z > 1 && $0.z < 10 }
        XCTAssertFalse(onIsland.isEmpty)
        XCTAssertTrue(onIsland.allSatisfy { abs($0.z - 5.5) < 0.01 }, "on the island's middle line")
        XCTAssertEqual(onIsland.count, Builder.wireSupports(Map3DStreetLife.Path(line(0))!, spacing: Map3DOverheadLook.spacing(.railway)).count, "one mast for both tracks")
    }

    /// Decision 395: in a tunnel, no mast; the wires hang from brackets
    /// under the bore's roof, drawn with the ground and track (so the cab
    /// deep in the tunnel, decision 394, still sees them).
    func testInATunnelTheWiresHangFromTheRoof() {
        var b = builder(kind: .tunnel)
        b.addOverheadLine()
        XCTAssertTrue(b.closeMeshes.isEmpty, "nothing in the closest detail")
        XCTAssertTrue(mastTops(b.meshes).isEmpty, "no mast")
        let wire = wires(b.meshes)
        XCTAssertFalse(wire.isEmpty)
        let rails = Map3DScene.railLift
        XCTAssertTrue(wire.allSatisfy { $0.y > rails + Builder.contactHeight - 0.5 && $0.y < rails + Builder.boreCrown }, "under the roof")
        // A bracket at every support, 40 m apart at most, just under the
        // roof and inside the bore's flat; at the ends, 3 m in (out of a
        // portal's opening).
        let brackets = b.meshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.mastSteel && $0.y > rails + Builder.boreCrown - 0.1 }
        XCTAssertTrue(brackets.allSatisfy { $0.y <= rails + Builder.boreCrown + 0.01 && abs($0.z) < Builder.boreHalfWidth - Builder.boreSlope })
        let xs = Set(brackets.map { Int($0.x.rounded()) }).sorted()
        XCTAssertEqual(xs.first, -197)
        XCTAssertEqual(xs.last, 197)
        XCTAssertGreaterThanOrEqual(Set(brackets.map { Int(($0.x / 10).rounded()) }).count, 11, "a bracket every 40 m")
    }

    /// Decision 395: the contact wire runs on through the portal: the
    /// tunnel's starts where the open line's ends.
    func testTheWireRunsOnThroughThePortal() {
        var b = builder()
        // 200 m in the open (supports at 0, 50, … 200 m), then 200 m in the tunnel.
        b.state.track.trackLines = [(stride(from: Float(-200), through: 0, by: 16).map { Map3DPoint($0, Map3DScene.railLift, 0) } + [Map3DPoint(0, Map3DScene.railLift, 0)], .surface),
                        (stride(from: Float(0), through: 200, by: 16).map { Map3DPoint($0, Map3DScene.railLift, 0) }, .tunnel)]
        b.addOverheadLine()
        let height = Map3DScene.railLift + Builder.contactHeight
        func contactEnd(_ meshes: [Map3DScene.ChunkKey: Map3DMesh]) -> Float? {
            let ends = wires(meshes).filter { abs($0.x) < 0.1 && abs($0.y - height) < 0.1 }
            return ends.isEmpty ? nil : ends.reduce(0) { $0 + $1.z } / Float(ends.count)
        }
        let outside = contactEnd(b.closeMeshes), inside = contactEnd(b.meshes)
        XCTAssertNotNil(outside)
        XCTAssertNotNil(inside)
        if let outside, let inside { XCTAssertEqual(outside, inside, accuracy: 0.01, "the contact wire breaks at the portal") }
    }

    /// Decision 395 rule 7: the portal's point is held by the mast
    /// outside, whichever way the track runs through it (review H5: out of
    /// a tunnel, the open line's first mast was left out, taking the
    /// tunnel's end for another line's mast).
    func testAMastStandsAtThePortalEitherWay() {
        let open = stride(from: Float(0), through: 200, by: 16).map { Map3DPoint($0, Map3DScene.railLift, 0) }
        let bore = stride(from: Float(-200), through: 0, by: 16).map { Map3DPoint($0, Map3DScene.railLift, 0) } + [Map3DPoint(0, Map3DScene.railLift, 0)]
        for (name, lines) in [("into the tunnel", [(open.reversed() as [Map3DPoint], TrackSectionKind.surface), (bore.reversed() as [Map3DPoint], .tunnel)]),
                              ("out of the tunnel", [(bore, .tunnel), (open, .surface)])] {
            var b = builder()
            b.state.track.trackLines = lines
            b.addOverheadLine()
            let nearest = mastTops(b.closeMeshes).map { abs($0.x) }.min()
            XCTAssertNotNil(nearest, name)
            XCTAssertLessThan(nearest ?? .infinity, 2, "\(name): no mast at the portal")
        }
    }

    func testNoOverheadLineWhereTheGroundCoversTheTrack() {
        var buried = builder()
        buried.state.track.trackLines = [(line(0).map { $0 - Map3DPoint(0, 6, 0) }, .surface)]
        buried.addOverheadLine()
        XCTAssertTrue(wires(buried.closeMeshes).isEmpty)
        XCTAssertFalse(buried.closeMeshes.values.contains { $0.vertices.contains { $0.color == Map3DPalette.mastSteel } })
    }

    func testNoOverheadLineAlongARealLineRunWithoutOne() {
        var diesel = builder()
        diesel.state.overhead.realLines = [(line(1), false)]
        diesel.addOverheadLine()
        XCTAssertTrue(mastTops(diesel.closeMeshes).isEmpty && wires(diesel.closeMeshes).isEmpty)
        // A wired line nearer than the diesel one wins; a real line 100 m
        // off says nothing of this track.
        var wired = builder()
        wired.state.overhead.realLines = [(line(1), true), (line(8), false)]
        wired.addOverheadLine()
        XCTAssertEqual(mastTops(wired.closeMeshes).count, 9)
        var away = builder()
        away.state.overhead.realLines = [(line(100), false)]
        away.addOverheadLine()
        XCTAssertEqual(mastTops(away.closeMeshes).count, 9)
    }

    func testTheRealLinesWithoutAnOverheadLine() throws {
        func file(_ name: String) throws -> Data {
            let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            return try Data(contentsOf: root.appendingPathComponent("RailwayGameApp/Resources/RealRailways/\(name)"))
        }
        let railways = try RealRailways(lines: file("track_lines.geojson"), stations: file("track_stations.geojson"), names: file("station_names.json"))
        let frame = RealWorldFrame(anchor: RealWorldDemo.anchor, bounds: GameWorld.newGameBounds)
        let everywhere = 1e13
        var b = Builder(originX: 0, originY: 0, region: WorldRegion(minX: -everywhere, minY: -everywhere, maxX: everywhere, maxY: everywhere),
                        world: GameWorld.newGame())
        b.addRealLines(railways, frame: frame)
        /// Whether the real line nearest `name`'s station runs under wires.
        func wired(_ name: String, _ system: String = "tra_sched") throws -> Bool {
            let station = try XCTUnwrap(railways.stations(named: name, near: nil).first { $0.system.id == system }, name)
            let at = frame.worldPosition(latitude: station.coordinate.latitude, longitude: station.coordinate.longitude)
            let p = b.point(x: at.x, y: at.y, height: 0)
            var nearest: (distance: Float, wired: Bool) = (.infinity, true)
            for line in b.state.overhead.realLines {
                for point in line.points where (point - p).length < nearest.distance { nearest = ((point - p).length, line.wired) }
            }
            return nearest.wired
        }
        for name in ["瑞芳", "猴硐", "豐原", "苗栗", "六家", "北新竹"] { XCTAssertTrue(try wired(name), name) }
        // The diesel branches (the Neiwan Line past Zhuzhong), the forest
        // railway, a metro.
        for name in ["十分", "菁桐", "海科館", "集集", "車埕", "竹東", "內灣"] { XCTAssertFalse(try wired(name), name) }
        XCTAssertFalse(try wired("奮起湖", "afr_sched"))
        XCTAssertFalse(try wired("市政府", "mrt"))
    }

    /// KYUSHU-OVERHEAD-LINE: every line of the maps outside Taiwan runs
    /// under an overhead line (a bought Kyushu Shinkansen had none, as
    /// every real line of a system not named was taken for one without).
    /// But Osaka Metro's (decision 1262): the Midosuji Line takes its
    /// power from a third rail. Nor the Kitakyushu Monorail's (decision
    /// 1272): a straddle monorail takes its power from its beam.
    func testTheMapsOutsideTaiwanAreWired() {
        let unwired: Set<String> = ["osakametro", "kitakyushumonorail"]
        for map in OverseasMap.allCases {
            for system in map.systems where !unwired.contains(system) {
                XCTAssertTrue(Map3DScene.wiredSystems.contains(system), "\(map) \(system)")
            }
        }
        for system in unwired { XCTAssertFalse(Map3DScene.wiredSystems.contains(system), system) }
    }

    // MARK: - OHL-MAST-ON-DECK

    /// What a mast is made of, close up: its steel and its footing's top
    /// (a box's sides are shaded, so not of the palette's colour).
    private func mastParts(_ b: Builder) -> [Map3DVertex] {
        b.closeMeshes.values.flatMap(\.vertices).filter { $0.color == Map3DPalette.mastSteel || $0.color == Map3DPalette.concrete }
    }

    /// The placement audit of 2026-11-29 (O4): a mast stood 2.45 m from
    /// the rails' middle on any deck, its footing out to 2.75 m: 0.55 m
    /// past the edge of a metro's or a light rail's viaduct (4.4 m wide)
    /// and 0.25 m past a railway's (5 m). It stands in the parapet's line.
    func testOnANarrowViaductAMastStandsInTheParapetsLineNotOffTheDeck() {
        for (viaduct, offset) in [(Map3DViaduct.metro, Float(2.025)), (.railway, 2.325)] {
            var b = builder(kind: .viaduct)
            b.state.overhead.viaducts[0] = viaduct
            b.addOverheadLine()
            let half = viaduct.look().deckWidth / 2
            let masts = mastTops(b.closeMeshes)
            XCTAssertEqual(masts.count, 9, "\(viaduct): as many masts as on the ground")
            XCTAssertTrue(masts.allSatisfy { abs(abs($0.z) - offset) < 0.001 }, "\(viaduct): \(masts.map(\.z))")
            let parts = mastParts(b)
            XCTAssertFalse(parts.isEmpty)
            XCTAssertLessThanOrEqual(parts.map { abs($0.z) }.max() ?? .infinity, half + 0.001, "\(viaduct): nothing of a mast past the deck's edge")
            // Its plinth within the parapet, its top just over the
            // parapet's.
            let plinth = parts.filter { $0.color == Map3DPalette.concrete && $0.y < Map3DScene.railLift + 2 }
            let deck = Map3DScene.railLift - Builder.bedDrop
            XCTAssertEqual(plinth.count, 9 * 4, "each plinth's top")
            XCTAssertTrue(plinth.allSatisfy { abs($0.y - (deck + Map3DViaduct.parapetHeight + Builder.mastPlinthCap)) < 0.001 })
            XCTAssertGreaterThanOrEqual(plinth.map { abs($0.z) }.min() ?? 0, half - Map3DViaduct.parapetWidth - 0.001, "inside the parapet")
            // What the audit reads says the same.
            XCTAssertEqual(b.state.overhead.masts.count, 9)
            XCTAssertTrue(b.state.overhead.masts.allSatisfy { $0.deck == half && $0.reach <= half && abs($0.foot.y - deck) < 0.001 })
            // The wires where they were.
            XCTAssertTrue(wires(b.closeMeshes).allSatisfy { abs($0.z) < Builder.wireStagger + 0.1 })
        }
    }

    /// Where the deck is wide enough for its footing a mast stands where it
    /// did: the high-speed line's viaduct (8.5 m) and a railway's truss
    /// bridge (its sides out to 2.775 m).
    func testOnAWideDeckAndOnATrussAMastStandsWhereItDid() {
        for (viaduct, kind) in [(Map3DViaduct.highSpeed, TrackSectionKind.viaduct), (.railway, .bridge)] {
            var b = builder(kind: kind)
            b.state.overhead.viaducts[0] = viaduct
            b.addOverheadLine()
            let masts = mastTops(b.closeMeshes)
            XCTAssertEqual(masts.count, 9)
            XCTAssertTrue(masts.allSatisfy { abs(abs($0.z) - Builder.mastOffset) < 0.001 }, "\(viaduct) over \(kind): \(masts.map(\.z))")
            let reach = Builder.deckReach(viaduct, over: kind)
            XCTAssertLessThanOrEqual(mastParts(b).map { abs($0.z) }.max() ?? .infinity, reach + 0.001)
            XCTAssertTrue(b.state.overhead.masts.allSatisfy { $0.deck == reach && $0.reach <= reach })
        }
        XCTAssertEqual(Builder.mastOffset(onDeck: 4.25), Builder.mastOffset)
        XCTAssertEqual(Builder.mastOffset(onDeck: 2.2), 2.025, accuracy: 0.0001)
    }

    /// On the ground the audit reads no deck, and the mast is where
    /// decision 326 stood it.
    func testOnTheGroundAMastIsOnNoDeck() {
        var b = builder()
        b.addOverheadLine()
        XCTAssertEqual(b.state.overhead.masts.count, 9)
        XCTAssertTrue(b.state.overhead.masts.allSatisfy { $0.deck == nil && abs($0.reach - (Builder.mastOffset + 0.3)) < 0.001 })
        XCTAssertEqual(b.state.overhead.wires.count, 24, "eight spans: a contact wire and the messenger's two halves each")
    }

    /// The supports under a road bridge (the placement audit's O5): one
    /// under each edge, the wires as low as its girder needs and coming
    /// down to it from 12 m out; under one too low for a wire, none.
    func testTheWiresSupportsUnderARoadBridge() {
        typealias Support = Builder.WireSupport
        let regular: [Float] = [0, 40, 80, 120]
        XCTAssertEqual(Builder.wireSupports(regular, under: []), regular.map { Support(distance: $0) })
        // 4.8 m under its girder: the contact wire 0.3 m under it, the
        // messenger 0.1 m.
        let bridge = Builder.LowBridge(from: 50, to: 62, room: 4.8)
        XCTAssertTrue(bridge.passes)
        let under = Builder.wireSupports(regular, under: [bridge])
        XCTAssertEqual(under.map(\.distance), [0, 40, 50, 62, 80, 120])
        XCTAssertEqual(under.map(\.hold), [.mast, .mast, .hanger, .hanger, .mast, .mast])
        XCTAssertEqual(under[2].contact, 4.5, accuracy: 0.001)
        XCTAssertEqual(under[2].messenger, 4.7, accuracy: 0.001)
        XCTAssertEqual(under[3].contact, 4.5, accuracy: 0.001)
        // 10 m out, most of the way back up; 18 m out, as in the open.
        XCTAssertEqual(under[1].contact, 4.5 + 0.7 * 10 / 12, accuracy: 0.001)
        XCTAssertEqual(under[1].messenger, 4.7 + 1.2 * 10 / 12, accuracy: 0.001)
        XCTAssertFalse(under[4].lowered)
        XCTAssertFalse(under[0].lowered)
        // A regular support within 2 m of an edge gives way to it, and one
        // under the bridge hangs from it.
        let wide = Builder.wireSupports(regular, under: [Builder.LowBridge(from: 39, to: 85, room: 6.5)])
        XCTAssertEqual(wide.map(\.distance), [0, 39, 80, 85, 120])
        XCTAssertEqual(wide.map(\.hold), [.mast, .hanger, .hanger, .hanger, .mast])
        XCTAssertFalse(wide[1].lowered, "6.5 m under the girder: no mast, the wires as high as in the open")
        // 3.9 m under its girder: lower than a pantograph runs. The wire
        // ends a metre short of its faces.
        let low = Builder.LowBridge(from: 30, to: 62, room: 3.9)
        XCTAssertFalse(low.passes)
        let cut = Builder.wireSupports(regular, under: [low])
        XCTAssertEqual(cut.count, 7)
        for (support, distance) in zip(cut, [Float(0), 30 - Builder.bridgeFace, 40, 46, 62 + Builder.bridgeFace, 80, 120]) { XCTAssertEqual(support.distance, distance, accuracy: 0.001) }
        XCTAssertEqual(cut.map(\.hold), [.mast, .anchor, .cut, .cut, .anchor, .mast, .mast])
        // A narrow one too: no wire spans it from face to face.
        XCTAssertEqual(Builder.wireSupports(regular, under: [Builder.LowBridge(from: 50, to: 53, room: 3.9)]).map(\.hold),
                       [.mast, .mast, .anchor, .cut, .anchor, .mast, .mast])
        XCTAssertEqual(cut[1].contact, Builder.lowestContact + (Builder.contactHeight - Builder.lowestContact) * Builder.bridgeFace / Builder.bridgeApproach,
                       accuracy: 0.001)
    }

    /// The placement audit's O5: a road bridge holds its deck 6.5 m over
    /// the rails' bed and its girder is 1.6 m deep, so the wires (5.2 and
    /// 5.9 m over the rails) ran through the girder, and a mast under it
    /// (6.4 m) through the road. Under it the wires hang from the girder
    /// and no mast stands.
    func testUnderARoadBridgeTheWiresHangFromItsGirderAndNoMastStands() throws {
        // `Map3DRoadBridgeTests`' world: flat ground 20 m over the sea, a
        // track along z 512 m from x 64 m to 960 m, here 3 m over the
        // ground (over track on the ground a bridge's 9 m clears a mast),
        // a road across it at x 512 m whose middle 84 m is a bridge.
        var world = try GameWorld(bounds: WorldBounds(width: 65_536, height: 65_536),
                                  economy: GameEconomy(balance: 100_000_000, costs: testCosts), clock: GameClock(speed: .normal))
        let side = GroundBlock.side
        try world.setGround([try XCTUnwrap(GroundBlock(block: LandBlock(row: 0, column: 0), heights: [Int16](repeating: 20, count: side * side)))])
        let nodes = try [64, 960].map { x in try world.buildTrackNode(at: WorldCoordinate(x: Int64(x) * 64, y: 32_768, z: 23 * 64)) }
        try world.buildTrackEdge(from: nodes[0], to: nodes[1], structure: .automatic)
        let bounds = Map3DBaseMap.Bounds(minX: 0, minZ: 0, maxX: 1_024, maxZ: 1_024)
        func road(_ points: [(Double, Double)], level: Int = 0) -> Map3DBaseMap.Road {
            Map3DBaseMap.Road(kind: .secondary, isRamp: false, points: points.map { Map3DBaseMap.Point(x: $0.0, z: $0.1) }, bounds: bounds, bridgeLevel: level)
        }
        let roads = [road([(512, 300), (512, 470)]), road([(512, 470), (512, 554)], level: 1), road([(512, 554), (512, 724)])]
        func built(_ roads: [Map3DBaseMap.Road]) -> Builder {
            let snapshot = world.railwaySnapshot()
            var b = Builder(originX: 0, originY: 0, region: WorldRegion(bounds: world.bounds), world: world)
            b.trackCover = Map3DTrackCover(snapshot, builder: &b)
            b.addGround()
            _ = b.addBaseMap(Map3DBaseMap(roads: roads))
            _ = b.addTrack(snapshot)
            b.addOverheadLine()
            return b
        }
        var b = built(roads)
        let rails = 23 + Map3DScene.railLift
        let soffit = try XCTUnwrap(b.roadSoffit(over: Map3DPoint(512, rails, 512)), "a road bridge over the track")
        // Decision 375 (後來, ROAD-OVER-TRACK-CLEARANCE): its girder is
        // over the wires (it was under the contact wire, and they hung
        // lower under it), and still under a mast's top.
        XCTAssertGreaterThan(soffit, rails + Builder.messengerHeight + Builder.wireThickness / 2, "its girder is over the wires")
        XCTAssertLessThan(soffit, rails + Builder.mastTop + Builder.bridgeClear, "and lower than a mast's top")
        let bridges = b.lowBridges(over: try XCTUnwrap(Map3DStreetLife.Path(b.state.track.trackLines[0].points)))
        XCTAssertEqual(bridges.count, 1)
        let half = Map3DRoadBridges.half(.secondary)
        XCTAssertEqual(bridges[0].to - bridges[0].from, 2 * half, accuracy: 0.6, "from its one edge to its other")
        // Nothing of the line in or over the girder.
        let line = b.closeMeshes.values.flatMap(\.vertices).filter { [Map3DPalette.overheadWire, Map3DPalette.mastSteel].contains($0.color) }
        var under = 0
        for vertex in line {
            guard let over = b.roadSoffit(over: Map3DPoint(vertex.x, rails, vertex.z)) else { continue }
            under += 1
            XCTAssertLessThanOrEqual(vertex.y, over + 0.001, "at x \(vertex.x): under the girder")
        }
        XCTAssertGreaterThan(under, 0, "the wires run on under the bridge")
        XCTAssertTrue(b.state.overhead.masts.allSatisfy { abs($0.rails.x - 512) > half }, "no mast under the bridge")
        XCTAssertGreaterThan(b.state.overhead.masts.count, 16)
        // A bracket under the girder at each edge (the deck comes down
        // along its road from over the track's middle, so a little under
        // its height there), the contact wire 0.3 m under the girder.
        let brackets = line.filter { $0.color == Map3DPalette.mastSteel && abs($0.x - 512) <= half + 0.3 && $0.y > soffit - 0.2 }
        XCTAssertFalse(brackets.isEmpty)
        let contacts = b.state.overhead.wires.flatMap { [$0.from, $0.to] }.filter { abs($0.x - 512) <= half + 0.3 }.map(\.y)
        // The wires at their own heights under it: no lower than they run.
        XCTAssertEqual(contacts.min() ?? 0, rails + Builder.contactHeight, accuracy: 0.01)
        XCTAssertEqual(contacts.max() ?? 0, rails + Builder.messengerHeight, accuracy: 0.01)
        // What the audit reads agrees: no wire's end in the girder.
        XCTAssertFalse(b.state.overhead.wires.isEmpty)
        for wire in b.state.overhead.wires {
            for end in [wire.from, wire.to] {
                if let over = b.roadSoffit(over: end) { XCTAssertLessThanOrEqual(end.y + Builder.wireThickness / 2, over + 0.001) }
            }
        }
        // And with no bridge, the line as it was.
        var open = built([road([(512, 300), (512, 470)]), road([(512, 554), (512, 724)])])
        XCTAssertNil(open.roadSoffit(over: Map3DPoint(512, rails, 512)))
        XCTAssertEqual(wires(open.closeMeshes).map(\.y).max() ?? 0, rails + Builder.messengerHeight + Builder.wireThickness / 2, accuracy: 0.05)
        XCTAssertTrue(open.state.overhead.wires.allSatisfy { $0.from.y >= rails + Builder.contactHeight - 0.5 })
    }

    // MARK: - Decision 1937: each region's masts and wires

    private func world(at latitude: Double, _ longitude: Double) throws -> GameWorld {
        GameWorld.newGame(anchor: try XCTUnwrap(GeoAnchor(latitudeDegrees: latitude, longitudeDegrees: longitude)))
    }

    /// Taiwan's poles are round and of concrete, their arms of steel; the
    /// wires where they were.
    func testTaiwansPolesAreRoundConcrete() throws {
        for taiwan in [GameWorld.newGame(), try world(at: 25.0478, 121.5170)] {
            var b = builder(world: taiwan)
            b.addOverheadLine()
            XCTAssertEqual(mastTops(b.closeMeshes, colors: [Map3DPalette.concrete]).count, 9)
            XCTAssertTrue(mastTops(b.closeMeshes, colors: [Map3DPalette.mastSteel]).isEmpty, "no steel mast")
            let vertices = b.closeMeshes.values.flatMap(\.vertices)
            XCTAssertTrue(vertices.contains { $0.color == Map3DPalette.mastSteel }, "the arm is steel")
            XCTAssertEqual(wires(b.closeMeshes).map(\.y).max() ?? 0, Map3DScene.railLift + Builder.messengerHeight, accuracy: 0.05)
            // Round: its top's corners all as far from its middle.
            let mast = try XCTUnwrap(b.state.overhead.masts.first)
            let rim = vertices.filter { $0.ny > 0.9 && abs($0.y - mast.top) < 0.01 && abs($0.x - mast.rails.x) < 1 }
            XCTAssertEqual(rim.count, Map3DOverheadLook.poleSides)
            let middle = rim.reduce(Map3DPoint(0, 0, 0)) { $0 + Map3DPoint($1.x, $1.y, $1.z) } * (1 / Float(rim.count))
            for corner in rim { XCTAssertEqual((Map3DPoint(corner.x, corner.y, corner.z) - middle).length, Map3DOverheadLook.poleRadius, accuracy: 0.002) }
        }
        // Within the plinth that holds it in a parapet.
        XCTAssertLessThan(Map3DOverheadLook.poleRadius * 2, Builder.mastPlinthWidth)
    }

    /// On a railway's steel truss, and along a tram's line, steel ones in
    /// Taiwan too; the tram's as far apart as before.
    func testTaiwansTrussesAndTramsKeepSteelMasts() {
        var truss = builder(kind: .bridge)
        truss.state.overhead.viaducts[0] = .railway
        truss.addOverheadLine()
        XCTAssertEqual(mastTops(truss.closeMeshes, colors: [Map3DPalette.mastSteel]).count, 9)
        XCTAssertTrue(mastTops(truss.closeMeshes, colors: [Map3DPalette.concrete]).isEmpty)
        var tram = builder()
        tram.state.track.lightRailTrackLines = [0]
        tram.addOverheadLine()
        XCTAssertEqual(mastTops(tram.closeMeshes, colors: [Map3DPalette.mastSteel]).count, 11, "every 40 m")
        XCTAssertTrue(mastTops(tram.closeMeshes, colors: [Map3DPalette.concrete]).isEmpty)
    }

    /// Japan's three maps and Hong Kong keep their steel masts and heights.
    func testJapanAndHongKongKeepSteelMasts() throws {
        for (latitude, longitude) in [(33.5902, 130.4017), (34.6937, 135.5023), (35.6812, 139.7671), (22.3027, 114.1772)] {
            var b = builder(world: try world(at: latitude, longitude))
            b.addOverheadLine()
            XCTAssertEqual(mastTops(b.closeMeshes, colors: [Map3DPalette.mastSteel]).count, 9)
            XCTAssertTrue(mastTops(b.closeMeshes, colors: [Map3DPalette.concrete]).isEmpty)
            let contacts = b.state.overhead.wires.flatMap { [$0.from.y, $0.to.y] }.min() ?? 0
            XCTAssertEqual(contacts, Map3DScene.railLift + 5.2, accuracy: 0.001)
        }
    }

    /// Finland's contact wire hangs 6.1 m over the rails, the arm and the
    /// mast as far over it as elsewhere; into a tunnel it comes down to the
    /// wire under the bore's roof.
    func testFinlandsContactWireIsSixPointOneMetresUp() throws {
        let finland = try world(at: 66.5039, 25.7294)
        var b = builder(world: finland)
        b.addOverheadLine()
        let look = Map3DOverheadLook.finland
        XCTAssertEqual(look.contact, 6.1)
        XCTAssertEqual(look.top - look.contact, Map3DOverheadLook.steel.top - Map3DOverheadLook.steel.contact, accuracy: 0.001)
        XCTAssertEqual(look.messenger - look.contact, Map3DOverheadLook.steel.messenger - Map3DOverheadLook.steel.contact, accuracy: 0.001)
        XCTAssertEqual(mastTops(b.closeMeshes, top: look.top, colors: [Map3DPalette.mastSteel]).count, 9)
        XCTAssertTrue(mastTops(b.closeMeshes).isEmpty, "none at the other maps' height")
        let heights = b.state.overhead.wires.flatMap { [$0.from.y, $0.to.y] }
        XCTAssertEqual(heights.min() ?? 0, Map3DScene.railLift + 6.1, accuracy: 0.001)
        XCTAssertEqual(heights.max() ?? 0, Map3DScene.railLift + 6.8, accuracy: 0.001)

        var portal = builder(world: finland)
        portal.state.track.trackLines = [
            (stride(from: Float(-200), through: 0, by: 20).map { Map3DPoint($0, Map3DScene.railLift, 0) }, .surface),
            (stride(from: Float(0), through: 200, by: 20).map { Map3DPoint($0, Map3DScene.railLift, 0) }, .tunnel),
        ]
        portal.addOverheadLine()
        let atPortal = portal.state.overhead.wires.flatMap { [$0.from, $0.to] }.filter { abs($0.x) < 0.1 }.map(\.y)
        XCTAssertEqual(atPortal.min() ?? 0, Map3DScene.railLift + Builder.contactHeight, accuracy: 0.001)
        XCTAssertEqual(atPortal.max() ?? 0, Map3DScene.railLift + Builder.messengerHeight, accuracy: 0.001)
        XCTAssertEqual(portal.state.overhead.wires.map(\.from.y).max() ?? 0, Map3DScene.railLift + 6.8, accuracy: 0.001, "up again in the open")
    }

    /// The masts' spans are decision 1530's by the kind of line, and the
    /// wire strays no farther from the track than its limit.
    func testTheSpansAreDecision1530s() {
        XCTAssertEqual(Map3DOverheadLook.spacing(.railway), 50)
        XCTAssertEqual(Map3DOverheadLook.spacing(.highSpeed), 55)
        XCTAssertEqual(Map3DOverheadLook.spacing(.metro), 50)
        XCTAssertEqual(Builder.wireStray, Float(Map3DViaductBarrierCatenaryRegistry.constant("maxStaggerDevCm")) / 100)
        for (viaduct, count) in [(Map3DViaduct.railway, 9), (.metro, 9), (.highSpeed, 9)] {
            var b = builder(kind: .viaduct)
            b.state.overhead.viaducts[0] = viaduct
            b.addOverheadLine()
            let masts = b.state.overhead.masts.map(\.rails.x).sorted()
            XCTAssertEqual(masts.count, count)
            XCTAssertEqual(masts[1] - masts[0], Map3DOverheadLook.spacing(viaduct), accuracy: 0.01)
        }
    }
}
